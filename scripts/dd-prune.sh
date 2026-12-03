#!/usr/bin/env bash
set -euo pipefail

# Prune orphaned Xcode DerivedData: folders whose WorkspacePath (from their
# info.plist) no longer exists, e.g. after removing a git worktree.
# Folders without an info.plist are removed too, unless touched in the last day
# (could be a build that is still being set up).
#
# Usage: dd-prune.sh [--force]
#   default  dry run: lists what would be deleted and the space it frees
#   --force  actually delete

DD="$HOME/Library/Developer/Xcode/DerivedData"
FORCE=0

case "${1:-}" in
	"") ;;
	--force) FORCE=1 ;;
	*)
		echo "Usage: dd-prune.sh [--force]" >&2
		exit 2
		;;
esac

[[ -d "$DD" ]] || exit 0

count=0
for dir in "$DD"/*/; do
	dir="${dir%/}"
	name="$(basename "$dir")"
	# Only per-project folders (<Name>-<28 letter hash>); skip the shared *.noindex caches
	[[ "$name" =~ ^.+-[a-z]{28}$ ]] || continue

	plist="$dir/info.plist"
	if [[ -f "$plist" ]]; then
		path="$(/usr/libexec/PlistBuddy -c 'Print :WorkspacePath' "$plist" 2>/dev/null || true)"
		[[ -n "$path" && -e "$path" ]] && continue
		reason="${path:-no WorkspacePath}"
	else
		# No info.plist: skip if modified within the last day
		[[ -n "$(find "$dir" -maxdepth 0 -mtime -1 2>/dev/null)" ]] && continue
		reason="no info.plist"
	fi

	size="$(du -sh "$dir" 2>/dev/null | cut -f1)"
	count=$((count + 1))
	if ((FORCE)); then
		rm -rf "$dir"
		echo "removed $name ($size) — $reason"
	else
		echo "would remove $name ($size) — $reason"
	fi
done

if ((count == 0)); then
	echo "No orphaned DerivedData."
elif ((!FORCE)); then
	echo "Dry run. Re-run with --force to delete."
fi
