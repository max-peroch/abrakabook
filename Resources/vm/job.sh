export HOME=/tmp/home CALIBRE_CONFIG_DIRECTORY=/config CALIBRE_TEMP_DIR=/tmp/ct
export PATH=/opt:$PATH
export QT_QPA_PLATFORM=offscreen JOB_DIR
rm -rf "$CALIBRE_TEMP_DIR"; mkdir -p "$HOME" "$CALIBRE_TEMP_DIR" /config/.abrakabook
for m in $(awk '$2 ~ /^\/config\/plugins\/[^\/]*\.zip$/ {print $2}' /proc/mounts); do umount "$m"; done
for stamp in /config/.abrakabook/*.cksum; do
  [ -f "$stamp" ] || continue
  [ -f "/plugins/$(basename "$stamp" .cksum)" ] && continue
  sum=$(sed 's/^v2 //' "$stamp")
  for z in /config/plugins/*.zip; do
    [ -f "$z" ] || continue
    if [ "$(cksum < "$z")" = "$sum" ]; then
      calibre-customize -r "$(basename "$z" .zip)" >/tmp/remove.log 2>&1 || echo "[vm] couldn't uninstall $(basename "$z" .zip): $(tail -2 /tmp/remove.log)"
    fi
  done
  rm -f "$stamp"
done
for zip in /plugins/*.zip; do
  [ -f "$zip" ] || continue
  stamp=/config/.abrakabook/$(basename "$zip").cksum
  sum="v2 $(cksum < "$zip")"
  [ "$(cat "$stamp" 2>/dev/null)" = "$sum" ] && continue
  if calibre-customize -a "$zip" >/tmp/customize.log 2>&1; then
    echo "$sum" > "$stamp"
  else
    echo "[vm] couldn't install $(basename "$zip"):"
    tail -12 /tmp/customize.log | sed 's/^/[vm]   /'
  fi
done
for z in /config/plugins/*.zip; do
  [ -f "$z" ] || continue
  mount --bind "$z" "$z" && mount -o remount,ro,bind "$z" || echo "[vm] couldn't lock $(basename "$z")"
done
chown -R 65534:65534 "$HOME" "$CALIBRE_TEMP_DIR" "$JOB_DIR" 2>/dev/null
exec setpriv --reuid=65534 --regid=65534 --clear-groups calibre-debug -e /vm/run.py
