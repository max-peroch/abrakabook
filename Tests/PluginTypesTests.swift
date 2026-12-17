import XCTest
@testable import Abrakabook

/// Same call shape as the old script helper, backed by XCTest.
private func expect<T: Equatable>(_ actual: @autoclosure () -> T, _ expected: @autoclosure () -> T, _ what: String,
                                  file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(actual(), expected(), what, file: file, line: line)
}

func plugin(_ name: String, takes: [String] = [], makes: [String] = [], enabled: Bool = true) -> Plugin {
    Plugin(url: URL(fileURLWithPath: "/plugins/\(name).zip"), enabled: enabled, accepts: takes, produces: makes)
}

func lines(_ plugins: [Plugin]) -> [String: String] { PluginTypes.lines(for: plugins) }
func warned(_ plugins: [Plugin]) -> Set<String> { Set(PluginTypes.warnings(for: plugins).keys) }

final class PluginTypesTests: XCTestCase {
    func test_declaredTypes() {
        let acsm = PluginTypes.declared(ArchiveTool.Declaration(accepts: ["acsm"], acsm: true))
        expect(acsm.accepts, ["acsm"], "an ACSM plugin takes acsm")
        expect(acsm.produces, ["epub", "pdf"], "an ACSM plugin makes epub or pdf")
        let other = PluginTypes.declared(ArchiveTool.Declaration(accepts: ["epub"], acsm: false))
        expect(other.produces, [], "other plugins declare no output")
        let unknown = PluginTypes.declared(ArchiveTool.Declaration())
        expect(unknown.accepts, [], "an unread zip takes anything")
    }

    func test_acceptsByExtension() {
        let p = plugin("reader", takes: ["epub", "pdf"])
        expect(PluginTypes.accepts(p, URL(fileURLWithPath: "/x/book.epub")), true, "a declared type")
        expect(PluginTypes.accepts(p, URL(fileURLWithPath: "/x/BOOK.EPUB")), true, "the extension's case doesn't matter")
        expect(PluginTypes.accepts(p, URL(fileURLWithPath: "/x/book.mobi")), false, "another type")
        expect(PluginTypes.accepts(p, URL(fileURLWithPath: "/x/book")), false, "no extension")
        expect(PluginTypes.accepts(plugin("any"), URL(fileURLWithPath: "/x/anything.zzz")), true, "no declaration takes anything")
        expect(PluginTypes.accepts(p, FileManager.default.temporaryDirectory), true, "folders always run")
    }

    func test_acsmThenReader() {
        let list = [plugin("acsm", takes: ["acsm"], makes: ["epub", "pdf"]),
                    plugin("reader", takes: ["epub", "pdf", "mobi"])]
        let l = lines(list)
        expect(l["acsm.zip"], ".acsm → epub, pdf", "first plugin")
        expect(l["reader.zip"], ".epub, .pdf → epub, pdf", "the next plugin takes only what it is given, and makes what it takes")
        expect(warned(list), [], "ACSM then a plugin that takes its output is a good chain")
    }

    func test_lineFormats() {
        let l = lines([plugin("reader", takes: ["epub", "pdf"])])
        expect(l["reader.zip"], ".epub, .pdf → epub, pdf", "a plugin that makes what it takes")
        expect(lines([plugin("x")])["x.zip"], nil, "no declaration, no line")
        expect(lines([plugin("m", makes: ["epub"])])["m.zip"], "→ epub", "makes only")
        expect(lines([plugin("t", takes: ["epub"], makes: [])])["t.zip"], ".epub → epub", "takes only: it makes what it takes")
    }

    func test_onlyTheBreakingPluginIsFlagged() {
        let list = [plugin("A", takes: ["a"], makes: ["b", "c"]),
                    plugin("B", takes: ["b", "c"]),
                    plugin("D", takes: ["d"], makes: ["e"])]
        expect(warned(list), ["D.zip"], "only the plugin that breaks the chain is flagged")
        let text = PluginTypes.warnings(for: list)["D.zip"] ?? ""
        expect(text.contains("Takes d"), true, "the warning says what it takes")
        expect(text.contains("B makes b, c"), true, "and what the plugin before it makes")
    }

    func test_unusedOutputIsFlagged() {
        let list = [plugin("acsm", takes: ["acsm"], makes: ["epub", "pdf"]), plugin("kepub", takes: ["kepub"])]
        expect(warned(list), ["kepub.zip"], "a plugin that takes nothing of the output is flagged")
    }

    func test_afterABrokenPlugin() {
        let list = [plugin("A", takes: ["a"], makes: ["b"]),
                    plugin("broken", takes: ["z"]),
                    plugin("C", takes: ["b"])]
        expect(warned(list), ["broken.zip"], "the plugin after a broken one is judged against the one before it")
        expect(lines(list)["C.zip"], ".b → b", "and shows what it will really get")
    }

    func test_undeclaredPluginNeverBreaksChain() {
        let list = [plugin("A", takes: ["a"], makes: ["b"]), plugin("any")]
        expect(warned(list), [], "a plugin with no declaration never breaks the chain")
        expect(lines(list)["any.zip"], ".b → b", "and takes what it is given")
    }

    func test_unknownOutputCantBreakChain() {
        let list = [plugin("unknown"), plugin("B", takes: ["b"])]
        expect(warned(list), [], "an unknown output can't break a chain")
    }

    func test_disabledPlugins() {
        let list = [plugin("A", takes: ["a"], makes: ["b"]),
                    plugin("off", takes: ["z"], enabled: false),
                    plugin("B", takes: ["b"])]
        expect(warned(list), [], "a disabled plugin isn't flagged")
        let listB = [plugin("A", takes: ["a"], makes: ["b"]),
                     plugin("off", takes: ["b"], makes: ["q"], enabled: false),
                     plugin("B", takes: ["b"])]
        expect(warned(listB), [], "and doesn't change what the next one is given")
        expect(lines(listB)["B.zip"], ".b → b", "the next plugin is judged against the enabled one before it")
    }

    func test_noPlugins() {
        expect(warned([]), [], "no plugins, no warnings")
        expect(lines([]).isEmpty, true, "no plugins, no lines")
    }
}
