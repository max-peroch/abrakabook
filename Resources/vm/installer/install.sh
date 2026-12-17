set -ex
A=https://dl-cdn.alpinelinux.org/alpine/latest-stable
apk add --initdb -X $A/main -X $A/community e2fsprogs debootstrap debian-archive-keyring gpgv \
    wget ca-certificates binutils xz zstd tar perl
case "$(uname -m)" in
  x86_64) DEB=amd64 ;;
  aarch64) DEB=arm64 ;;
  *) echo "unsupported architecture $(uname -m)"; exit 1 ;;
esac
modprobe ext4
mkfs.ext4 -q -F -L root /dev/vda
mkdir -p /mnt
mount /dev/vda /mnt

KEYRING=$(ls /usr/share/keyrings/debian-archive-keyring.gpg 2>/dev/null || ls /usr/share/keyrings/debian-archive-*.gpg | head -1)
debootstrap --arch=$DEB --variant=minbase --keyring="$KEYRING" \
  --include=initramfs-tools,ca-certificates,kmod,util-linux \
  trixie /mnt https://deb.debian.org/debian

mount -t proc proc /mnt/proc; mount -t sysfs sys /mnt/sys; mount --bind /dev /mnt/dev
cp /etc/resolv.conf /mnt/etc/resolv.conf
echo calibre-vm > /mnt/etc/hostname
echo 'MODULES=dep' > /mnt/etc/initramfs-tools/conf.d/vm
cp /vm/dependencies.txt /mnt/tmp/dependencies.txt
chroot /mnt /bin/sh -c "export DEBIAN_FRONTEND=noninteractive
  apt-get update
  apt-get install -y --no-install-recommends linux-image-$DEB \$(grep -v '^#' /tmp/dependencies.txt)
  apt-get clean"

cp /vm/installer/strip.sh /mnt/tmp/strip.sh
chroot /mnt /bin/sh /tmp/strip.sh
rm -f /mnt/tmp/strip.sh
sync
chroot /mnt fstrim -v / || echo "(fstrim isn't supported here: the disk file stays big)"

rm -f /mnt/etc/resolv.conf
ln -s /run/resolv.conf /mnt/etc/resolv.conf
mkdir -p /mnt/vm /mnt/job /mnt/config /mnt/plugins
cp /vm/vm-init /mnt/sbin/vm-init
chmod +x /mnt/sbin/vm-init
cp /mnt/boot/vmlinuz-* /out/vmlinuz
cp /mnt/boot/initrd.img-* /out/initrd.img
du -sh /mnt
sync
umount /mnt/proc /mnt/sys /mnt/dev || umount -l /mnt/proc /mnt/sys /mnt/dev
for p in /proc/[0-9]*; do
  if readlink "$p/root" "$p/cwd" 2>/dev/null | grep -q '^/mnt' || ls -l "$p/fd" 2>/dev/null | grep -q ' /mnt/'; then
    kill "${p#/proc/}" 2>/dev/null || true
  fi
done
sleep 2
for attempt in 1 2 3; do
  umount /mnt && break
  sleep 2
done
grep -q ' /mnt ' /proc/mounts && umount -l /mnt
if grep -q " /mnt " /proc/mounts; then echo "couldn't unmount the new disk"; exit 1; fi
echo INSTALL-OK > /out/INSTALL-OK
