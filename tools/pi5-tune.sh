#!/bin/bash
# Post-install performance tuning for Pectin macOS on Raspberry Pi 5.
# Reduces WindowServer load and disables unused Siri / Apple Intelligence /
# media analysis and Apple-Account-only (iCloud/Apple Pay/Find My/HomeKit)
# user agents that cannot work without an Apple Secure Enclave or Neural Engine,
# while keeping Spotlight, the macOS 27 "Apps" launcher, and core services intact.
#
# Usage:
#   bash tools/pi5-tune.sh                     # Apply tuning (run on the Pi 5)
#   bash tools/pi5-tune.sh --disable-spotlight # Also disable Spotlight indexing (needs sudo)
#   bash tools/pi5-tune.sh --revert            # Undo all changes
set -euo pipefail

MODE="apply"
DISABLE_SPOTLIGHT=0
for arg in "$@"; do
    case "$arg" in
        --revert) MODE="revert" ;;
        --disable-spotlight) DISABLE_SPOTLIGHT=1 ;;
        -h|--help)
            sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *)
            echo "Unknown option: $arg" >&2
            exit 2
            ;;
    esac
done

UID_NUM="$(id -u)"
GUI_DOMAIN="gui/${UID_NUM}"

# User-domain background agents verified on macOS 27.2.1 (26B131) that consume
# RAM/CPU without a Neural Engine or are unnecessary on a Pi 5 desktop.
# Note: keep com.apple.campo (Siri AI.app) enabled because on macOS 27 it hosts
# the Spotlight UI and the Dock "Apps" launcher (replacing com.apple.Spotlight).
AGENTS=(
    com.apple.assistantd
    com.apple.assistant_service
    com.apple.assistant_cdmd
    com.apple.siriinferenced
    com.apple.siriactionsd
    com.apple.siriknowledged
    com.apple.sirittsd
    com.apple.siri.context.service
    com.apple.siriappintentsd
    com.apple.SiriTTSTrainingAgent
    com.apple.intelligencecontextd
    com.apple.intelligenceplatformd
    com.apple.intelligenceflowd
    com.apple.intelligencetasksd
    com.apple.visualintelligenced
    com.apple.suggestd
    com.apple.mediaanalysisd
    com.apple.photoanalysisd
    com.apple.knowledge-agent
    com.apple.knowledgeconstructiond
    com.apple.parsecd
    com.apple.parsec-fbf
    com.apple.triald
    # Apple-Account / Secure-Enclave-only services (unsupported on BCM2712).
    # Keep accountsd, akd, apsd, sharingd, rapportd, cloudd, and
    # identityservicesd enabled: cloudd/identityservicesd stay idle without an
    # Apple Account, whereas disabling them causes StatusKitAgent, heard,
    # stickersd, transparencyd, voicebankingd, secd, and audioaccessoryd to
    # spam retry errors every 3 seconds.
    com.apple.homed
    com.apple.imagent
    com.apple.amsaccountsd
    com.apple.passd
    com.apple.itunescloudd
    com.apple.icloud.findmydeviced.findmydevice-user-agent
    com.apple.findmy.findmylocateagent
    com.apple.findmymacmessenger
    com.apple.familycircled
    com.apple.bird
    com.apple.askpermissiond
    com.apple.followupd
    com.apple.gamed
)

apply_tuning() {
    echo "==> Disabling transparency, motion, and UI animations..."
    defaults write com.apple.universalaccess reduceTransparency -bool true
    defaults write com.apple.universalaccess reduceMotion -bool true

    defaults write NSGlobalDomain NSAutomaticWindowAnimationsEnabled -bool false
    defaults write NSGlobalDomain NSWindowResizeTime -float 0.001
    defaults write NSGlobalDomain QLPanelAnimationDuration -float 0
    defaults write NSGlobalDomain NSScrollAnimationEnabled -bool false

    defaults write com.apple.dock launchanim -bool false
    defaults write com.apple.dock mineffect -string scale
    defaults write com.apple.dock expose-animation-duration -float 0.1
    defaults write com.apple.dock springboard-show-duration -float 0
    defaults write com.apple.dock springboard-hide-duration -float 0
    defaults write com.apple.dock autohide-delay -float 0
    defaults write com.apple.dock autohide-time-modifier -float 0

    defaults write com.apple.finder DisableAllAnimations -bool true

    echo "==> Disabling Siri and Apple Intelligence preferences..."
    defaults write com.apple.assistant.support "Assistant Enabled" -bool false
    defaults write com.apple.Siri StatusMenuVisible -bool false
    defaults write com.apple.Siri UserHasDeclinedEnable -bool true
    defaults write com.apple.Siri VoiceTriggerUserEnabled -bool false
    defaults write com.apple.CloudSubscriptionFeatures.optIn 545129924 -bool false

    echo "==> Disabling unused Siri / Intelligence / MediaAnalysis user agents..."
    local disabled=0
    for label in "${AGENTS[@]}"; do
        if launchctl disable "${GUI_DOMAIN}/${label}" 2>/dev/null; then
            disabled=$((disabled + 1))
        fi
        launchctl bootout "${GUI_DOMAIN}/${label}" 2>/dev/null || true
    done
    echo "    Disabled and unloaded ${disabled}/${#AGENTS[@]} user agents in ${GUI_DOMAIN}."

    if [[ "${DISABLE_SPOTLIGHT}" -eq 1 ]]; then
        if mdutil -s / 2>/dev/null | grep -qi "Indexing disabled"; then
            echo "==> Spotlight indexing is already disabled."
        else
            echo "==> Disabling Spotlight indexing (requires sudo)..."
            sudo mdutil -a -i off || true
        fi
    else
        echo "==> Keeping Spotlight indexing enabled (pass --disable-spotlight to turn it off)."
    fi

    echo "==> Restarting Dock and Finder to apply UI changes..."
    killall Dock Finder 2>/dev/null || true

    echo "Done. Log out/in or reboot once for all disabled agents to stay unloaded."
}

revert_tuning() {
    echo "==> Restoring UI animation and accessibility defaults..."
    defaults delete com.apple.universalaccess reduceTransparency 2>/dev/null || true
    defaults delete com.apple.universalaccess reduceMotion 2>/dev/null || true

    defaults delete NSGlobalDomain NSAutomaticWindowAnimationsEnabled 2>/dev/null || true
    defaults delete NSGlobalDomain NSWindowResizeTime 2>/dev/null || true
    defaults delete NSGlobalDomain QLPanelAnimationDuration 2>/dev/null || true
    defaults delete NSGlobalDomain NSScrollAnimationEnabled 2>/dev/null || true

    for key in launchanim mineffect expose-animation-duration \
               springboard-show-duration springboard-hide-duration \
               autohide-delay autohide-time-modifier; do
        defaults delete com.apple.dock "${key}" 2>/dev/null || true
    done
    defaults delete com.apple.finder DisableAllAnimations 2>/dev/null || true

    echo "==> Restoring Siri preferences and re-enabling user agents..."
    defaults delete com.apple.assistant.support "Assistant Enabled" 2>/dev/null || true
    defaults delete com.apple.Siri StatusMenuVisible 2>/dev/null || true
    defaults delete com.apple.Siri UserHasDeclinedEnable 2>/dev/null || true
    defaults delete com.apple.Siri VoiceTriggerUserEnabled 2>/dev/null || true
    defaults delete com.apple.CloudSubscriptionFeatures.optIn 545129924 2>/dev/null || true

    for label in "${AGENTS[@]}"; do
        launchctl enable "${GUI_DOMAIN}/${label}" 2>/dev/null || true
    done

    if mdutil -s / 2>/dev/null | grep -qi "Indexing disabled"; then
        echo "==> Re-enabling Spotlight indexing (requires sudo)..."
        sudo mdutil -a -i on || true
    fi

    killall Dock Finder 2>/dev/null || true
    echo "Reverted. Reboot to restore default background services."
}

if [[ "${MODE}" == "revert" ]]; then
    revert_tuning
else
    apply_tuning
fi
