#!/bin/sh
set -eu

work=$1
init_script=$2
base=https://dl-cdn.alpinelinux.org/alpine/latest-stable

say() { echo "== $1"; }
fetch() {
  say "Downloading ${1##*/}"
  curl -fsSL --max-time 300 -o "$2" "$1"
}

case $(uname -m) in
  x86_64) arch=x86_64 ;;
  arm64|aarch64) arch=aarch64 ;;
  *) echo "Unsupported architecture $(uname -m)" >&2; exit 1 ;;
esac

mkdir -p "$work"
tmp=$work/prepare
rm -rf "$tmp"
mkdir -p "$tmp/stage/usr/lib" "$tmp/apk"

fetch "$base/main/$arch/APKINDEX.tar.gz" "$tmp/index.tar.gz"
version=$(tar -xzOf "$tmp/index.tar.gz" APKINDEX | awk 'BEGIN { RS = ""; FS = "\n" }
  { p = ""; v = ""
    for (i = 1; i <= NF; i++) { if ($i ~ /^P:/) p = substr($i, 3); if ($i ~ /^V:/) v = substr($i, 3) }
    if (p == "linux-virt" && !done) { print v; done = 1 } }')
[ -n "$version" ] || { echo "linux-virt isn't in Alpine's package index" >&2; exit 1; }

fetch "$base/main/$arch/linux-virt-$version.apk" "$tmp/linux-virt.apk"
fetch "$base/releases/$arch/netboot/initramfs-virt" "$tmp/base-initrd"

say "Preparing the installer's kernel and modules"
tar -xzf "$tmp/linux-virt.apk" -C "$tmp/apk" boot/vmlinuz-virt lib/modules
[ -f "$tmp/apk/boot/vmlinuz-virt" ] || { echo "linux-virt has no kernel" >&2; exit 1; }
mv "$tmp/apk/lib/modules" "$tmp/stage/usr/lib/modules"
cp "$init_script" "$tmp/stage/init.install"
chmod 755 "$tmp/stage/init.install"

if [ "$(head -c 2 "$tmp/apk/boot/vmlinuz-virt" | od -An -tx1 | tr -d ' \n')" = "1f8b" ]; then
  gzip -dc < "$tmp/apk/boot/vmlinuz-virt" > "$work/installer-kernel"
else
  cp "$tmp/apk/boot/vmlinuz-virt" "$work/installer-kernel"
fi

(cd "$tmp/stage" && find . -mindepth 1 | cpio -o --format newc --owner 0:0 --quiet | gzip -c > "$tmp/extra.cpio.gz")
cat "$tmp/base-initrd" "$tmp/extra.cpio.gz" > "$work/installer-initrd"

rm -rf "$tmp"
say "Installer ready (kernel $version)"
