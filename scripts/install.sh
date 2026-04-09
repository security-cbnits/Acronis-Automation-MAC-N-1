#!/bin/bash

# Configuration
TOKEN="6FEA-E7EA-49E1"
# IMPORTANT: Change https://cloud.acronis.com to your specific Data Center URL if you get a 404 error 
# e.g., https://us5-cloud.acronis.com, https://eu2-cloud.acronis.com. This is the URL you see when logged into the console.
MANAGEMENT_SERVER="https://in01-cloud.acronis.com" 

# Validations
echo "Performing pre-installation validations..."

# 1. Check for macOS
if [[ "$(uname)" != "Darwin" ]]; then
    echo "Error: This script is designed only for macOS."
    exit 1
fi

# 2. Check for root privileges
if [[ $EUID -ne 0 ]]; then
    echo "Error: This script must be run as root. Please run with sudo."
    exit 1
fi

# 3. Check connectivity to Management Server
if ! curl -s -m 10 -I "$MANAGEMENT_SERVER" > /dev/null; then
    echo "Error: Could not reach Management Server ${MANAGEMENT_SERVER}. Check your network or the URL."
    exit 1
fi

echo "Validations passed."

# Resolve absolute paths
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" &>/dev/null && pwd)"
INSTALLER_DMG="$SCRIPT_DIR/../installer/CyberProtect_AgentForMac_web.dmg"
MOUNT_POINT="/tmp/acronis_installer_mount"

echo "Starting Acronis Cyber Protect installation..."

# Check if DMG exists
if [[ ! -f "$INSTALLER_DMG" ]]; then
    echo "Error: Installer not found at $INSTALLER_DMG"
    exit 1
fi

# Clean up any existing mount point
if mount | grep -q "$MOUNT_POINT"; then
    echo "Cleaning up existing mount point..."
    hdiutil detach "$MOUNT_POINT" -force -quiet
fi

# Attach DMG
echo "Mounting $INSTALLER_DMG..."
mkdir -p "$MOUNT_POINT"
hdiutil attach "$INSTALLER_DMG" -mountpoint "$MOUNT_POINT" -nobrowse -quiet

INSTALLER_BIN="$MOUNT_POINT/Install.app/Contents/MacOS/cyber_installer"

if [[ ! -x "$INSTALLER_BIN" ]]; then
    echo "Error: Installer executable not found inside the mounted DMG."
    hdiutil detach "$MOUNT_POINT" -force -quiet
    exit 1
fi

# Install the agent silently
echo "Installing Agent (this may take a few minutes)..."
sudo "$INSTALLER_BIN" --unattended

# Detach DMG
echo "Unmounting DMG..."
hdiutil detach "$MOUNT_POINT" -force -quiet
rmdir "$MOUNT_POINT" 2>/dev/null

# Register the Agent
REGISTER_TOOL="/Library/Application Support/BackupClient/Acronis/RegisterAgentTool/RegisterAgent"

if [[ -f "$REGISTER_TOOL" ]]; then
    echo "Registering agent using token..."
    sudo "$REGISTER_TOOL" -a "$MANAGEMENT_SERVER" -t cloud -o register --token "$TOKEN"
else
    echo "Error: RegisterAgent tool not found. Installation may have failed."
    exit 1
fi

echo "Installation and registration complete."

# Print Agent Version
echo "Retrieving installed agent version..."
PLIST_PATH="/Library/Application Support/BackupClient/Acronis/Cyber Protect Agent.app/Contents/Info.plist"

if [[ -f "$PLIST_PATH" ]]; then
    AGENT_VERSION=$(defaults read "${PLIST_PATH%.plist}" CFBundleShortVersionString 2>/dev/null)
    [[ -z "$AGENT_VERSION" ]] && AGENT_VERSION=$(defaults read "${PLIST_PATH%.plist}" CFBundleVersion 2>/dev/null)
    echo "Cyber Protect Agent Version: ${AGENT_VERSION:-Unknown}"
else
    # Fallback utilizing pkgutil to find the version
    PKG_ID=$(pkgutil --pkgs | grep -i acronis | grep -i agent | head -n 1)
    [[ -z "$PKG_ID" ]] && PKG_ID=$(pkgutil --pkgs | grep -i acronis | head -n 1)
    
    if [[ -n "$PKG_ID" ]]; then
        PKG_VERSION=$(pkgutil --pkg-info "$PKG_ID" 2>/dev/null | awk '/version:/ {print $2}')
        echo "Cyber Protect Agent Version: ${PKG_VERSION:-Unknown}"
    else
        echo "Could not parse agent version programmatically from standard location or packages."
    fi
fi
