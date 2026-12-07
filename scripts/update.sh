#!/usr/bin/env bash
set -euo pipefail

echo "Updating dotfiles"
cd "$HOME/.dotfiles"
git pull

echo "Re-stowing configurations"

if ! command -v stow &>/dev/null; then
	echo "Error: stow is not installed"
	echo "This script assumes bootstrap.sh has been run"
	echo "To install manually: brew install stow"
	exit 1
fi

for pkg in zsh starship herdr git nvim zed ghostty opencode; do
	if ! stow -R "$pkg"; then
		echo ""
		echo "Fix: a tool likely overwrote a stowed symlink with a regular file"
		echo "(e.g. codegraph init replaces stowed opencode config files)."
		echo "Keep the new content:"
		echo "    cd ~/.dotfiles && stow --adopt $pkg && git diff $pkg/"
		echo "    # then commit the diff (or git checkout -- $pkg/ to discard it)"
		echo "Discard the new content instead:"
		echo "    rm <target file from the stow error above> && stow -R $pkg"
		echo "Then re-run ./scripts/update.sh"
		exit 1
	fi
done

echo "Refreshing LaunchAgents..."
"$HOME/.dotfiles/scripts/install-launchagents.sh" || echo "Warning: LaunchAgent refresh had issues (see above)"

echo "Updating Homebrew and packages from Brewfile..."
brew update

# opencode: brew cannot switch an installed formula between taps, so a copy
# from another tap (e.g. homebrew/core) makes every brew bundle run fail on it
if brew list --formula opencode &>/dev/null && ! brew list --formula --full-name | grep -qx "anomalyco/tap/opencode"; then
	echo "opencode installed from another tap - switching to anomalyco/tap"
	brew tap anomalyco/tap
	brew uninstall opencode && brew install anomalyco/tap/opencode \
		|| echo "Warning: opencode tap switch failed - run manually: brew uninstall opencode && brew install anomalyco/tap/opencode"
fi

# Re-assert Brewfile-declared tap trust if it was lost (bootstrap.sh does the
# same at install time): without it `brew bundle` aborts while loading the
# formulae on the untrusted tap. The trusted: option on the Brewfile tap
# entry keeps trust alive once established.
brew trust anomalyco/tap >/dev/null 2>&1 || true

if ! brew bundle --file="$HOME/.dotfiles/Brewfile"; then
	echo "Warning: some Brewfile items failed - retrying once"
	if ! brew bundle --file="$HOME/.dotfiles/Brewfile"; then
		echo "Warning: some Brewfile items still failed after re-run"
		echo "mas apps may need an App Store sign-in - re-run this script later"
	fi
fi
# --- Package removals --------------------------------------------------------
# `brew bundle` only installs missing entries, so packages deliberately
# removed from the Brewfile would stay installed forever - chatgpt/maestral
# survived their 2026-09 removal that way. Removals are declared: the
# tracked Brewfile.removed lists exactly what to uninstall, one name per
# line (rationale lives in its header).
#
# Superseded here: a forced `brew bundle cleanup` (b64fd19 - non-interactive
# replacement for the earlier interactive pass that stalled the unattended
# script) which made the tracked Brewfile authoritative on every update but
# silently deleted anything else brew-managed - hand-installed apps kept
# vanishing (Figma, 2026-12) until a keep-list heredoc in this file fought
# the sweep back. Undeclared installs are now reported below, never removed.
if [[ -s "$HOME/.dotfiles/Brewfile.removed" ]]; then
	while read -r pkg; do
		[[ -z "$pkg" || "$pkg" == \#* ]] && continue
		if brew list --formula "$pkg" &>/dev/null || brew list --cask "$pkg" &>/dev/null; then
			echo "Removing $pkg (declared in Brewfile.removed)..."
			brew uninstall "$pkg" || echo "Warning: removing $pkg failed - uninstall it manually"
		fi
	done <"$HOME/.dotfiles/Brewfile.removed"
fi

# --- Drift report ------------------------------------------------------------
# What the old forced cleanup would have deleted, reported instead: leaves
# and casks installed but absent from the Brewfile. Names are compared by
# their last path token so Brewfile "anomalyco/tap/opencode-v2" matches how
# `brew leaves` prints the installed formula. mas apps are out of scope -
# `mas list` output isn't machine-friendly enough to match against Brewfile
# labels. Cruft surfaces here every run; nothing is deleted unless a line in
# Brewfile.removed says so.
declared="$(
	{
		grep -E '^brew "' "$HOME/.dotfiles/Brewfile" | sed -E 's/^brew "([^"]+)".*/\1/'
		grep -E '^cask "' "$HOME/.dotfiles/Brewfile" | sed -E 's/^cask "([^"]+)".*/\1/'
	} | sed 's|^.*/||' | sort -u
)"
installed="$(
	{
		brew leaves --installed-on-request 2>/dev/null
		brew list --cask 2>/dev/null
	} | sed 's|^.*/||' | sort -u
)"
drift="$(comm -23 <(printf '%s\n' "$installed") <(printf '%s\n' "$declared") | sed '/^$/d')"
if [[ -n "$drift" ]]; then
	echo "Drift: installed but not in the Brewfile (reported, not removed):"
	while IFS= read -r pkg; do
		[[ -n "$pkg" ]] && printf '  %s\n' "$pkg"
	done <<<"$drift"
	echo "Add these to the Brewfile (regular tools) or to Brewfile.removed (intended"
	echo "removals); uninstall anything neither applies to by hand."
fi
brew autoremove || echo "Warning: brew autoremove failed"

# --- Cask upgrades -----------------------------------------------------------
# Homebrew cannot tell which casks need admin, so they are listed here.
# Some casks need sudo to upgrade, and brew quits a running app BEFORE
# asking for the password (2026-10: an unnoticed prompt aborted the
# Tailscale upgrade and left the app offline). The password is asked up
# front so it can't hide: grant sudo and everything upgrades; skip it and
# SUDO_CASKS wait for the next run WITH sudo while the rest still upgrades.
#
# Maintenance: if a cask ever prompts mid-pass, add it to SUDO_CASKS.
SUDO_CASKS=(tailscale-app)

# Casks to never greedy-upgrade. Auto-updating casks (tailscale-app, claude —
# both declare `auto_updates`): their in-app updater runs ahead of the cask
# version, so `--greedy` sees a mismatch every run and "upgrades" (actually
# downgrades) the app - quitting it in the process (2026-10-31: update.sh ran
# twice an hour apart and knocked Tailscale over both times). Their own
# updater owns the lifecycle; brew only installs them initially.
SKIP_CASKS=(tailscale-app claude)

# Installed casks minus the exclusion lists - safe to pass to brew upgrade.
# Extra args (e.g. "${SUDO_CASKS[@]}") are excluded in addition to SKIP_CASKS.
casks_to_upgrade() {
	local extra="$*"
	local installed
	installed="$(brew list --cask || true)"
	if [[ -z "$installed" ]]; then
		return
	fi
	local exclude="${SKIP_CASKS[*]}${extra:+ $extra}"
	printf '%s\n' "$installed" | grep -vxF -f <(printf '%s\n' $exclude) || true
}

# Tailscale keeps this machine reachable (VNC/SSH). Homebrew's cask
# upgrade quits running apps and doesn't relaunch them, so remember the
# pre-upgrade state and restore it afterwards (scripts/tailscale-watchdog.sh
# is the safety net if this is missed).
TS_WAS_RUNNING=0
if pgrep -xq Tailscale; then
	TS_WAS_RUNNING=1
fi

cask_failure_note() {
	echo "Warning: some casks failed to upgrade (errors above)"
	echo "Common cause: the app is running - quit it and re-run this script"
}

if sudo -v; then
	# SUDO_CASKS are upgraded here (sudo is available) - only SKIP_CASKS excluded.
	remaining="$(casks_to_upgrade)"
	if [[ -z "$remaining" ]]; then
		echo "No upgradeable casks (skipping: ${SKIP_CASKS[*]})"
	elif ! brew upgrade --cask --greedy $remaining; then
		cask_failure_note
	fi
else
	echo "No sudo - skipping admin-needing casks: ${SUDO_CASKS[*]}"
	# Cask tokens can't contain whitespace, so splitting $remaining is safe.
	remaining="$(casks_to_upgrade "${SUDO_CASKS[@]}")"
	if [[ -z "$remaining" ]]; then
		echo "No casks upgradeable this run - nothing upgraded"
	elif ! brew upgrade --cask --greedy $remaining; then
		cask_failure_note
	fi
fi
brew cleanup

if [[ "$TS_WAS_RUNNING" == "1" && ! "$(pgrep -x Tailscale)" ]]; then
	echo "Relaunching Tailscale (quit by cask upgrade)..."
	open -ga Tailscale
fi

echo "Update complete!"

echo ""
echo "Note: If dotfiles.env changed, update it with: "
echo "    cp ~/.dotfiles/config/dotfiles.env ~/.config/dotfiles.env"
