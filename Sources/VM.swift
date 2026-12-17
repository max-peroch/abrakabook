import Foundation
import Virtualization

struct VMShare {
    let tag: String
    let url: URL
    var readOnly = false
}

struct VMSpec {
    var kernel: URL
    var initrd: URL?
    var commandLine: String
    var disks: [(url: URL, readOnly: Bool)] = []
    var shares: [VMShare] = []
    var cpus = 2
    var memoryMB = 3072
    var network = false
    var timeout: TimeInterval = 300
}

final class VMHandle {
    fileprivate let lock = NSLock()
    fileprivate var stopper: (() -> Void)?
    func stop() { lock.lock(); let stop = stopper; lock.unlock(); stop?() }
}

enum VMOutcome {
    case poweredOff
    case timedOut
    case failed(String)
}

enum VirtualMachineRunner {
    private static let queue = DispatchQueue(label: "Abrakabook.vm")
    private static let oneAtATime = NSLock()

    static func run(_ spec: VMSpec, console: ((String) -> Void)? = nil,
                    handle: VMHandle? = nil) -> (outcome: VMOutcome, console: String) {
        oneAtATime.lock()
        defer { oneAtATime.unlock() }

        let config = VZVirtualMachineConfiguration()
        let boot = VZLinuxBootLoader(kernelURL: spec.kernel)
        boot.initialRamdiskURL = spec.initrd
        boot.commandLine = spec.commandLine
        config.bootLoader = boot
        config.cpuCount = max(VZVirtualMachineConfiguration.minimumAllowedCPUCount,
                              min(spec.cpus, ProcessInfo.processInfo.activeProcessorCount,
                                  VZVirtualMachineConfiguration.maximumAllowedCPUCount))
        config.memorySize = max(VZVirtualMachineConfiguration.minimumAllowedMemorySize,
                                UInt64(spec.memoryMB) * 1024 * 1024)
        config.entropyDevices = [VZVirtioEntropyDeviceConfiguration()]

        let pipe = Pipe()
        let serial = VZVirtioConsoleDeviceSerialPortConfiguration()
        serial.attachment = VZFileHandleSerialPortAttachment(fileHandleForReading: nil,
                                                             fileHandleForWriting: pipe.fileHandleForWriting)
        config.serialPorts = [serial]

        do {
            config.storageDevices = try spec.disks.map {
                VZVirtioBlockDeviceConfiguration(attachment: try VZDiskImageStorageDeviceAttachment(
                    url: $0.url, readOnly: $0.readOnly))
            }
            config.directorySharingDevices = spec.shares.map { share in
                let device = VZVirtioFileSystemDeviceConfiguration(tag: share.tag)
                device.share = VZSingleDirectoryShare(directory: VZSharedDirectory(url: share.url,
                                                                                   readOnly: share.readOnly))
                return device
            }
            if spec.network {
                let nic = VZVirtioNetworkDeviceConfiguration()
                nic.attachment = VZNATNetworkDeviceAttachment()
                config.networkDevices = [nic]
            }
            try config.validate()
        } catch {
            return (.failed("The virtual machine can't start: \(error.localizedDescription)"), "")
        }

        let log = ConsoleBuffer(forward: console)
        pipe.fileHandleForReading.readabilityHandler = { handle in log.append(handle.availableData) }
        defer { pipe.fileHandleForReading.readabilityHandler = nil }

        let session = Session()
        let vm = VZVirtualMachine(configuration: config, queue: queue)
        vm.delegate = session
        if let handle = handle {
            handle.lock.lock()
            handle.stopper = { queue.async { if vm.canStop { vm.stop { _ in session.finish(.poweredOff) } } else { session.finish(.poweredOff) } } }
            handle.lock.unlock()
        }
        queue.async {
            vm.start { result in
                if case .failure(let error) = result { session.finish(.failed("Couldn't start the virtual machine: \(error.localizedDescription)")) }
            }
        }
        queue.asyncAfter(deadline: .now() + spec.timeout) {
            guard !session.isFinished else { return }
            if vm.canStop { vm.stop { _ in session.finish(.timedOut) } } else { session.finish(.timedOut) }
        }
        session.done.wait()
        handle?.lock.lock(); handle?.stopper = nil; handle?.lock.unlock()
        Thread.sleep(forTimeInterval: 0.1)
        return (session.outcome, log.text)
    }

    private final class Session: NSObject, VZVirtualMachineDelegate {
        let done = DispatchSemaphore(value: 0)
        private let lock = NSLock()
        private var result: VMOutcome?

        var isFinished: Bool { lock.lock(); defer { lock.unlock() }; return result != nil }
        var outcome: VMOutcome { lock.lock(); defer { lock.unlock() }; return result ?? .poweredOff }

        func finish(_ outcome: VMOutcome) {
            lock.lock(); defer { lock.unlock() }
            guard result == nil else { return }
            result = outcome
            done.signal()
        }

        func guestDidStop(_ virtualMachine: VZVirtualMachine) { finish(.poweredOff) }
        func virtualMachine(_ virtualMachine: VZVirtualMachine, didStopWithError error: Error) {
            finish(.failed("The virtual machine stopped: \(error.localizedDescription)"))
        }
    }

    private final class ConsoleBuffer {
        private let lock = NSLock()
        private var data = Data()
        private let forward: ((String) -> Void)?
        private static let limit = 64 * 1024

        init(forward: ((String) -> Void)?) { self.forward = forward }

        func append(_ chunk: Data) {
            guard !chunk.isEmpty else { return }
            lock.lock()
            data.append(chunk)
            if data.count > Self.limit { data = data.suffix(Self.limit) }
            lock.unlock()
            forward?(String(decoding: chunk, as: UTF8.self))
        }

        var text: String { lock.lock(); defer { lock.unlock() }; return String(decoding: data, as: UTF8.self) }
    }
}
