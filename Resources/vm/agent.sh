touch /job/ready
while true; do
  for d in /job/*/; do
    d=${d%/}
    [ -f "$d/go" ] && [ ! -f "$d/done" ] || continue
    if [ -f "$d/archive" ]; then script=/vm/archive.sh; else script=/vm/job.sh; fi
    JOB_DIR=$d sh "$script" > "$d/log" 2>&1
    : > "$d/done"
  done
  sleep 0.1
done
