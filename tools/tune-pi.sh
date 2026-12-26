#!/bin/zsh
# Reversible macOS performance tuning for Raspberry Pi 5 running Pectin.
# Uses only standard macOS defaults, user-domain launchctl overrides, and mdutil.
#
# Usage:
#   ./tools/tune-pi.sh                 # Disable Apple Intelligence / Siri / media analysis + reduce UI effects
#   ./tools/tune-pi.sh --no-spotlight  # Same + disable Spotlight indexing (recommended for USB/microSD; needs sudo)
#   ./tools/tune-pi.sh --revert        # Restore defaults and re-enable agents (add --spotlight to re-enable mdutil)

set -euo pipefail

MODE="apply"
TOGGLE_SPOTLIGHT=0

for arg in "$@"; do
    case "$arg" in
        --no-spotlight|--usb|--spotlight) TOGGLE_SPOTLIGHT=1 ;;
        --revert) MODE="revert" ;;
        -h|--help)
            sed -n '2,9p' "$0"
            exit 0
            ;;
        *)
            echo "Unknown option: $arg" >&2
            exit 1
            ;;
    esac
done

UID_NUM="$(id -u)"

# User-domain Apple Intelligence, Siri, and ML media analysis agents (no Neural Engine on Pi 5).
AI_AGENTS=(
    com.apple.campo
    com.apple.generativeexperiencesd
    com.apple.GenerativeFunctions.agentstored
    com.apple.intelligencecontextd
    com.apple.intelligenceflowd
    com.apple.intelligenceplatformd
    com.apple.intelligencetasksd
    com.apple.intelligentroutingd
    com.apple.visualintelligenced
    com.apple.siriactionsd
    com.apple.siriinferenced
    com.apple.siriknowledged
    com.apple.sirittsd
    com.apple.siri.context.service
    com.apple.SiriTTSTrainingAgent
    com.apple.siriappintentsd
    com.apple.duetexpertd
    com.apple.mediaanalysisd
    com.apple.photoanalysisd
)

SPOTLIGHT_AGENTS=(
    com.apple.spotlightknowledged
    com.apple.spotlightknowledged.importer
    com.apple.spotlightknowledged.updater
)

if [[ "$MODE" == "revert" ]]; then
    echo "Reverting Pectin Pi 5 tuning..."
    defaults write com.apple.universalaccess reduceTransparency -bool false
    defaults write com.apple.universalaccess reduceMotion -bool false
    defaults delete com.apple.CloudSubscriptionFeatures.optIn 545129924 2>/dev/null || true
    defaults write com.apple.Siri UserHasDeclinedEnable -bool false

    for label in "${AI_AGENTS[@]}" "${SPOTLIGHT_AGENTS[@]}"; do
        launchctl enable "gui/$UID_NUM/$label" 2>/dev/null || true
    done

    if [[ "$TOGGLE_SPOTLIGHT" -eq 1 ]]; then
        sudo mdutil -a -i on
    fi
    echo "Done. Log out and back in (or reboot) for all services to restart."
    exit 0
fi

echo "Applying Pectin Pi 5 tuning (UID $UID_NUM)..."

# 1. Lighter UI rendering for VideoCore VII
defaults write com.apple.universalaccess reduceTransparency -bool true
defaults write com.apple.universalaccess reduceMotion -bool true

# 2. Disable Apple Intelligence & Siri preferences
defaults write com.apple.assistant.support "Assistant Enabled" -bool false
defaults write com.apple.Siri StatusMenuVisible -bool false
defaults write com.apple.Siri UserHasDeclinedEnable -bool true
defaults write com.apple.Siri VoiceTriggerUserEnabled -bool false
defaults write com.apple.CloudSubscriptionFeatures.optIn 545129924 -bool false

# 3. Disable user-domain Apple Intelligence / Siri / ML analysis agents
disabled_count=0
for label in "${AI_AGENTS[@]}"; do
    if launchctl disable "gui/$UID_NUM/$label" 2>/dev/null; then
        disabled_count=$((disabled_count + 1))
    fi
    launchctl kill SIGTERM "gui/$UID_NUM/$label" 2>/dev/null || true
done
echo "Disabled $disabled_count Apple Intelligence / Siri / media analysis user agents."

# 4. Optional Spotlight disable (useful for USB sticks / microSD; usually unnecessary on NVMe)
if [[ "$TOGGLE_SPOTLIGHT" -eq 1 ]]; then
    for label in "${SPOTLIGHT_AGENTS[@]}"; do
        launchctl disable "gui/$UID_NUM/$label" 2>/dev/null || true
        launchctl kill SIGTERM "gui/$UID_NUM/$label" 2>/dev/null || true
    done
    echo "Disabling Spotlight indexing across volumes (requires sudo)..."
    sudo mdutil -a -i off
fi

echo "Done! (Revert anytime with: $0 --revert)"
