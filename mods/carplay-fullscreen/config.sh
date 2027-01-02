#!/bin/bash
# config.sh — constants for the CarPlay-fullscreen mod ONLY. Sourced by fullscreen.sh.
# Pulls in the shared toolkit config (network + artifact dir) from setup/config.sh, then adds the
# fullscreen-specific offsets/bytes/md5s/paths that are meaningful only to this mod.
#
# Generic across both 1920x720 NTG6 panel sizes — no PROFILE selection needed:
#   - Binary (RemoteUI): patches both DisplayType enum 1 (10.25", 1280x720 -> 1920x720) and
#     enum 2 (12.3", 1280x708 -> 1920x720) disjoint switch arms at 0x461b5c. Enum 0 (7", 960x540)
#     is left untouched until its target fullscreen width is verified.
#   - INI (carplay25.ini): auto-detects the panel on the HU from PhysicalHeight (unchanged regen
#     sentinel) and updates PhysicalWidth plus Width=1920 / Height=720 (touch HID logical max).
MODDIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"            # mods/carplay-fullscreen/
TKIT="${TKIT:-$(cd "$MODDIR/../.." && pwd)}"                          # toolkit root
. "$TKIT/setup/config.sh"

# ====================== CarPlay FULLSCREEN (field-proven) ======================
# Two independent levers, BOTH required (window + stream aspect/touch must match 1920x720 = 8:3):
RUI=/opt/remoteui/bin/RemoteUI                                   # the window-selector ELF (on RO /opt)
RUI_BUILDID=54eb50bdcd49c540acad2bd6c82ed3408bfbd548             # offsets valid ONLY for this build
RUI_MD5_STOCK=efd5f66e5bafeb7ea4584ec49bf74769                  # stock on-disk md5
RUI_MD5_PATCHED=2189a08ba78ec2dec89d0563e16534fd                # md5 after patching both enum-1 + enum-2 sites
# Legacy single-enum patched md5s (recognized by status/revert):
RUI_MD5_PATCHED_ENUM1=95ef4a4d58ec520259fc29b82fc08f46          # enum-1 (10.25") only
RUI_MD5_PATCHED_ENUM2=534dee2294d59de5904203cda9c323cd          # enum-2 (12.3") only

# Selector literals (FILE offsets; ARM64 MOVZ W1 immediates) — tuple: decimal_offset:orig_hex:new_hex:new_base64
#   4594580 (0x461b94): enum-1 (10.25") width  1280 -> 1920 (01a08052 -> 01f08052); height @0x461b9c already 720
#   4594612 (0x461bb4): enum-2 (12.3")  width  1280 -> 1920 (01a08052 -> 01f08052)
#   4594620 (0x461bbc): enum-2 (12.3")  height  708 ->  720 (81588052 -> 015a8052)
FS_PATCHES="4594580:01a08052:01f08052:AfCAUg== 4594612:01a08052:01f08052:AfCAUg== 4594620:81588052:015a8052:AVqAUg=="

# the ini (stream aspect + touch HID range) lever, on writable /var:
CP_INI=/var/opt/remoteui/configuration/CarPlay/carplay25.ini
CP_WIDTH_FULL=1920
CP_HEIGHT_FULL=720
# Per-panel stock -> full ini values, auto-detected on the HU from [Screen] PhysicalHeight:
#   enum 1 (10.25"): PhysicalHeight=91.4 -> PhysicalWidth 162.53->243.73, Width 1280->1920, Height 720->720
#   enum 2 (12.3") : PhysicalHeight=108  -> PhysicalWidth 195->288,       Width 1280->1920, Height 708->720
CP_E1_PHYSH=91.4; CP_E1_PHYSW_STOCK=162.53; CP_E1_PHYSW_FULL=243.73; CP_E1_W_STOCK=1280; CP_E1_H_STOCK=720
CP_E2_PHYSH=108;  CP_E2_PHYSW_STOCK=195;    CP_E2_PHYSW_FULL=288;    CP_E2_W_STOCK=1280; CP_E2_H_STOCK=708

# backups (on HU /var, survive reboot) — revert sources:
FS_BK_DIR=/var/opt/swmp/mbtk/fs
RUI_ORIG=$FS_BK_DIR/RemoteUI.orig
CP_INI_BAK=$FS_BK_DIR/carplay25.ini.bak
