#!/usr/bin/env bash
set -euo pipefail

# One iOS simulator per git worktree, written to the worktree's .ios-build.env.local.
#
# Usage: wt-sim.sh create [dir]      create (or reuse) the simulator for a worktree
#        wt-sim.sh remove [dir]      delete it
#        wt-sim.sh prune [--force]   delete simulators of removed worktrees (dry run without --force)
#        wt-sim.sh list
#
# Only simulators recorded in $STATE (one file per UDID, holding the worktree path)
# are ever deleted. New simulators are slimmed if simslim is installed, keeping push
# and universal links. WT_SIM_SLIM=0 leaves them stock.

STATE="${WT_SIM_STATE:-$HOME/.local/state/wt-sim}"
KEEP="com.apple.apsd,com.apple.swcd"
MARKER="# wt-sim: simulator dedicated to this worktree"

die() { echo "wt-sim: $*" >&2; exit 1; }

# git exports these inside hooks, which would override the directory lookup
unset GIT_DIR GIT_WORK_TREE

worktree_root() {
	git -C "${1:-$PWD}" rev-parse --show-toplevel 2>/dev/null || die "not a git worktree: ${1:-$PWD}"
}

exists() { xcrun simctl list devices | grep -qF "($1)"; }

udid_for() { # $1 = worktree root
	local f
	for f in "$STATE"/*; do
		[[ -f "$f" && "$(cat "$f")" == "$1" ]] && { basename "$f"; return 0; }
	done
	return 1
}

sim_name() { # wt-<project>-<path below the project>, e.g. wt-ios-bugfix-RP-3271
	local root="$1" base rel
	base="$(dirname "$(git -C "$root" rev-parse --path-format=absolute --git-common-dir)")"
	rel="${root#"$base"/}"
	[[ "$rel" == "$root" ]] && rel="$(basename "$root")"
	printf 'wt-%s-%s' "$(basename "$base")" "$rel" | tr '/ ' '--'
}

newest_runtime() {
	xcrun simctl list runtimes -j | python3 -c '
import json, sys
ios = [r for r in json.load(sys.stdin)["runtimes"] if r.get("isAvailable") and r.get("platform") == "iOS"]
if ios:
    print(max(ios, key=lambda r: [int(p) for p in r["version"].split(".")])["identifier"])'
}

create() {
	local root env_local udid runtime type name
	root="$(worktree_root "${1:-}")"
	env_local="$root/.ios-build.env.local"

	# A destination set by hand wins: don't create a simulator nothing would use
	if [[ -f "$env_local" ]] && grep -q '^IOS_DESTINATION=' "$env_local" && ! grep -qF "$MARKER" "$env_local"; then
		echo "wt-sim: $env_local already sets IOS_DESTINATION, nothing created"
		return 0
	fi

	if udid="$(udid_for "$root")" && exists "$udid"; then
		echo "wt-sim: reusing $udid"
	else
		runtime="$(newest_runtime)"
		[[ -n "$runtime" ]] || die "no iOS simulator runtime"
		# device type follows the project's committed destination
		type="$(sed -n "s/^IOS_DESTINATION=.*name=\([^,'\"]*\).*/\1/p" "$root/.ios-build.env" 2>/dev/null | head -1)"
		name="$(sim_name "$root")"
		udid="$(xcrun simctl create "$name" "${type:-iPhone 18 Pro}" "$runtime")"
		mkdir -p "$STATE"
		printf '%s\n' "$root" >"$STATE/$udid"
		echo "wt-sim: created $name ($udid)"

		if [[ "${WT_SIM_SLIM:-1}" == 1 ]] && command -v simslim >/dev/null 2>&1; then
			simslim on "$udid" --keep "$KEEP" --preserve-boot-state ||
				echo "wt-sim: slimming failed, simulator is stock" >&2
		fi
	fi

	# Replace our own earlier entry, keep everything else in the file
	if [[ -f "$env_local" ]] && grep -qF "$MARKER" "$env_local"; then
		sed -i '' "/^$MARKER/,+1d" "$env_local"
	fi
	printf "%s\nIOS_DESTINATION='platform=iOS Simulator,id=%s'\n" "$MARKER" "$udid" >>"$env_local"
}

delete_sim() { # $1 = udid
	if exists "$1"; then
		xcrun simctl shutdown "$1" 2>/dev/null || true
		xcrun simctl delete "$1"
	fi
	rm -f "$STATE/$1"
}

remove() {
	local root udid env_local
	root="$(worktree_root "${1:-}")"
	udid="$(udid_for "$root")" || die "no simulator recorded for $root"
	delete_sim "$udid"
	env_local="$root/.ios-build.env.local"
	if [[ -f "$env_local" ]] && grep -qF "$MARKER" "$env_local"; then
		sed -i '' "/^$MARKER/,+1d" "$env_local"
	fi
	echo "wt-sim: removed $udid"
}

prune() {
	local force=0 f path count=0
	case "${1:-}" in
	"") ;;
	--force) force=1 ;;
	*) die "usage: wt-sim.sh prune [--force]" ;;
	esac
	for f in "$STATE"/*; do
		[[ -f "$f" ]] || continue
		path="$(cat "$f")"
		# .git is a file in a linked worktree; build output can leave the directory behind
		[[ -e "$path/.git" ]] && continue
		count=$((count + 1))
		if ((force)); then
			delete_sim "$(basename "$f")"
			echo "removed $(basename "$f"): $path"
		else
			echo "would remove $(basename "$f"): $path"
		fi
	done
	if ((count == 0)); then
		echo "No orphaned simulators."
	elif ((!force)); then
		echo "Dry run. Re-run with --force to delete."
	fi
}

list() {
	local f
	for f in "$STATE"/*; do
		[[ -f "$f" ]] && echo "$(basename "$f")  $(cat "$f")"
	done
	return 0
}

case "${1:-}" in
create) create "${2:-}" ;;
remove) remove "${2:-}" ;;
prune) prune "${2:-}" ;;
list) list ;;
*) sed -n '/^# One iOS/,/^# and universal/p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
