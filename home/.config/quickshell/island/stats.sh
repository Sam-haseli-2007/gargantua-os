#!/usr/bin/env bash
# one line per second: cpu% memUsedKB memTotalKB rxBps txBps gpu%(-1 = unknown)
export LC_ALL=C
rc6=""
for f in /sys/class/drm/card*/gt/gt0/rc6_residency_ms /sys/class/drm/card*/power/rc6_residency_ms; do
  [ -r "$f" ] && { rc6=$f; break; }
done
pt=0; pi=0; prx=0; ptx=0; prc=0; pms=0; first=1
while :; do
  read -r _ u n s i w q sq st _ < /proc/stat
  t=$((u+n+s+i+w+q+sq+st)); idle=$((i+w))
  while read -r k v _; do
    case $k in MemTotal:) mt=$v ;; MemAvailable:) ma=$v ;; esac
  done < /proc/meminfo
  rx=0; tx=0
  while IFS=': ' read -r ifc r _ _ _ _ _ _ _ x _; do
    case $ifc in Inter-*|face|lo|tun*|tap*|wg*|docker*|veth*|br-*|virbr*) continue ;; esac
    rx=$((rx+r)); tx=$((tx+x))
  done < <(tail -n +3 /proc/net/dev)
  now=$(date +%s%3N); gpu=-1
  if [ -n "$rc6" ]; then
    read -r c < "$rc6"
    dt=$((now-pms))
    if [ "$first" = 0 ] && [ "$dt" -gt 0 ]; then
      gpu=$((100-(c-prc)*100/dt)); [ $gpu -lt 0 ] && gpu=0; [ $gpu -gt 100 ] && gpu=100
    fi
    prc=$c
  fi
  if [ "$first" = 0 ]; then
    d=$((t-pt)); cpu=0; [ $d -gt 0 ] && cpu=$((100*(d-(idle-pi))/d))
    ms=$((now-pms)); [ $ms -gt 0 ] || ms=1000
    echo "$cpu $((mt-ma)) $mt $(((rx-prx)*1000/ms)) $(((tx-ptx)*1000/ms)) $gpu" || exit 0
  fi
  pt=$t; pi=$idle; prx=$rx; ptx=$tx; pms=$now; first=0
  sleep 1
done
