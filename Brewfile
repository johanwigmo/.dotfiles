#########
# Taps  #
#########

# trusted: the authoritative trust record. bootstrap.sh and update.sh both
# re-assert it - `brew bundle` can only load the tap's formulae once the tap
# is trusted, and a fresh clone needs the trust restored.
tap "anomalyco/tap", trusted: true

##########################
# Core Development Tools #
##########################

brew "git"
brew "gh"
brew "stow"
brew "node"
brew "nvm"
brew "tree-sitter-cli"
brew "mas"
brew "xcodegen"

####################
# Terminal & Shell #
####################

brew "herdr"
brew "starship"
brew "zoxide"

#######################
# Search & Navigation #
#######################

brew "fzf"
brew "ripgrep"
brew "fd"
brew "tree"

###############################
# File Viewing & Manipulation #
###############################

brew "bat"
brew "eza"
brew "jq"

################
# Editor & IDE #
################

brew "neovim"

######################
# Network & Downlods #
######################

brew "wget"
brew "curl"

#################
# Documentation #
#################

brew "tealdeer"

##############
# Mobile Dev #
##############

brew "watchman"
cask "android-platform-tools"
brew "xcode-build-server"
brew "swiftformat"
brew "swiftlint"
brew "xcbeautify"
# Xcode intentionally not via mas - install manually (see README)

###########
# Web Dev #
###########

brew "hugo"
brew "go" # Hugo module downloads shell out to go

############
# GUI Apps #
############

# AI
brew "anomalyco/tap/opencode-v2"
cask "claude"

# Development
cask "ghostty"
cask "zed"
cask "android-studio"
cask "postman"

# Browsers
cask "google-chrome"

# Utilities
cask "tailscale-app"

# Productivity
mas "Toggl Track", id: 1291898086
mas "Vimlike", id: 1584519802
mas "Magnet", id: 441258766
cask "fastmail"

# Design
cask "figma"

# Social
cask "discord"
