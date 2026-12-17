mount -t virtiofs jobs /job; mount -t virtiofs config /config; mount -t virtiofs plugins /plugins
ip link set lo up; ip link set eth0 up
busybox udhcpc -i eth0 -q -n -t 5 -s /vm/udhcpc.script >/dev/null 2>&1 || echo "[vm] no network address"
if sh /vm/install-calibre.sh; then sh /vm/agent.sh; else sleep 3600; fi
