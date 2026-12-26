#!/usr/bin/env bash
# prints key=value lines describing the default network connection
export LC_ALL=C
dev=$(ip -4 route show default 2>/dev/null | awk '{for(i=1;i<NF;i++) if($i=="dev"){print $(i+1); exit}}')
wl=$(for d in /sys/class/net/*/wireless; do [ -d "$d" ] && basename "$(dirname "$d")" && break; done)
case $dev in tun*|tap*|wg*) vpn=$dev; dev=$wl ;; *) vpn="" ;; esac
[ -n "$dev" ] || dev=$wl
echo "iface=$dev"
echo "vpn=$vpn"
[ -n "$dev" ] || exit 0
echo "ip=$(ip -4 -o addr show dev "$dev" 2>/dev/null | awk '{split($4,a,"/"); print a[1]; exit}')"
if [ -d "/sys/class/net/$dev/wireless" ]; then
  echo "kind=Wi-Fi"
  ssid=""; sig=""
  if command -v iw >/dev/null 2>&1 || [ -x /usr/sbin/iw ]; then
    link=$(PATH="$PATH:/usr/sbin" iw dev "$dev" link 2>/dev/null)
    ssid=$(printf '%s\n' "$link" | sed -n 's/^[[:space:]]*SSID: //p')
    dbm=$(printf '%s\n' "$link" | awk '/signal:/{print $2}')
    if [ -n "$dbm" ]; then sig=$((2*(dbm+100))); [ $sig -gt 100 ] && sig=100; [ $sig -lt 0 ] && sig=0; fi
  fi
  if command -v nmcli >/dev/null 2>&1; then
    row=$(nmcli -t -f IN-USE,SIGNAL,SSID device wifi list --rescan no 2>/dev/null | grep -m1 '^\*')
    if [ -n "$row" ]; then
      row=${row#\*:}; sig=${row%%:*}; ssid=${row#*:}; ssid=${ssid//\\:/:}
    fi
  fi
  echo "ssid=$ssid"
  echo "signal=$sig"
else
  echo "kind=Ethernet"
  echo "ssid=Wired"
  echo "signal=100"
fi
