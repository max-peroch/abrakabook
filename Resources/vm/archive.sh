export HOME=/tmp/home CALIBRE_CONFIG_DIRECTORY=/tmp/archive-config CALIBRE_TEMP_DIR=/tmp/ct
export PATH=/opt:$PATH QT_QPA_PLATFORM=offscreen JOB_DIR
rm -rf "$HOME" "$CALIBRE_CONFIG_DIRECTORY" "$CALIBRE_TEMP_DIR"
mkdir -p "$HOME" "$CALIBRE_CONFIG_DIRECTORY" "$CALIBRE_TEMP_DIR"
chown -R 65534:65534 "$HOME" "$CALIBRE_CONFIG_DIRECTORY" "$CALIBRE_TEMP_DIR" "$JOB_DIR" 2>/dev/null
exec setpriv --reuid=65534 --regid=65534 --clear-groups calibre-debug -e /vm/archive.py
