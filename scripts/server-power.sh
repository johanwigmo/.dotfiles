#!/usr/bin/env zsh
# Keeps server machines reachable: never sleep, reboot after power loss.
# pmset is a root system setting, not a stowable file, so it must be applied
# per machine — the SERVER_POWER gate in install-launchagents.sh runs this.
# Idempotent: exits silently when values are correct, asks for sudo only
# when something drifted. The outage classes a "server" must survive:
#   sleep 0, disksleep 0   launchd doesn't run while asleep (offline
#                          Tailscale, no cron, no nightly vault sync)
#   autorestart 1          boot again after a power cut
#   womp 1                 wake on network traffic ("Wake for network access")
set -u

g="$(pmset -g)"
val() { awk -v k="$1" '$1 == k {print $2}' <<<"$g"; }

fix=""
[[ "$(val sleep)" == "0" ]] || fix="sleep 0 $fix"
[[ "$(val disksleep)" == "0" ]] || fix="disksleep 0 $fix"
[[ "$(val autorestart)" == "1" ]] || fix="autorestart 1 $fix"
w="$(val womp)"
[[ "$w" == "" || "$w" == "1" ]] || fix="womp 1 $fix"

if [[ -z "${fix// }" ]]; then
	echo "server-power: ok (no drift)"
	exit 0
fi

echo "server-power: applying -> ${fix% }"
sudo pmset -a sleep 0 disksleep 0 autorestart 1 womp 1
