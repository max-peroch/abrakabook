status() { echo "$1" > /job/status; }
fail() { echo "$1" > /job/failed; exit 1; }

WANT=$(cat /job/version-wanted 2>/dev/null)
case "$(uname -m)" in x86_64) ARCH=x86_64 ;; aarch64) ARCH=arm64 ;; *) fail "unsupported CPU: $(uname -m)" ;; esac
for tool in curl mkfs.ext4 xz sha512sum tar; do
  command -v $tool >/dev/null || fail "this image is out of date (no $tool): set it up again"
done

if [ -z "$WANT" ] || [ "$WANT" = latest ]; then
  status "Looking up the latest calibre…"
  WANT=$(curl -fsSL --max-time 30 https://api.github.com/repos/kovidgoyal/calibre/releases/latest \
         | sed -n 's/.*"tag_name": *"v\([0-9][0-9.]*\)".*/\1/p' | head -1)
  [ -n "$WANT" ] || fail "couldn't look up the latest calibre version (is the network up?)"
fi

NAME=calibre-$WANT-$ARCH.txz
status "Preparing calibre $WANT…"
mkfs.ext4 -q -F /dev/vdb && mount /dev/vdb /opt || fail "couldn't set up the scratch disk"
SUM=$(curl -fsSL --max-time 60 https://calibre-ebook.com/signatures/$NAME.sha512)
case "$SUM" in
  [0-9a-f]*) [ ${#SUM} -eq 128 ] || fail "there is no calibre $WANT for $ARCH (check the version number)" ;;
  *) fail "there is no calibre $WANT for $ARCH (check the version number)" ;;
esac
status "Downloading calibre $WANT…"
curl -fsSL --max-time 1800 -o /opt/$NAME https://download.calibre-ebook.com/$WANT/$NAME \
  || fail "couldn't download calibre $WANT (is the version right?)"
status "Checking calibre $WANT…"
[ "$SUM" = "$(sha512sum /opt/$NAME | cut -d' ' -f1)" ] || fail "calibre $WANT doesn't match calibre's checksum"
status "Unpacking calibre $WANT…"
tar -xJf /opt/$NAME -C /opt || fail "couldn't unpack calibre $WANT"
rm -f /opt/$NAME
[ -x /opt/calibre-debug ] || fail "calibre $WANT has no calibre-debug"
echo "$WANT" > /job/version
status ""
