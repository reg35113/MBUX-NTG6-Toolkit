#!/bin/bash
# config.sh — constants for the CarPlay-fullscreen mod ONLY. Sourced by fullscreen.sh.
# Pulls in the shared toolkit config (network + artifact dir) from setup/config.sh, then adds the
# fullscreen-specific offsets/bytes/md5s/paths that are meaningful only to this mod.
MODDIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"            # mods/carplay-fullscreen/
TKIT="${TKIT:-$(cd "$MODDIR/../.." && pwd)}"                          # toolkit root
. "$TKIT/setup/config.sh"

# ====================== CarPlay FULLSCREEN (field-proven) ======================
# Two independent levers, BOTH required (window + stream aspect must match = 8:3):
RUI=/opt/remoteui/bin/RemoteUI                                   # the window-selector ELF (on RO /opt)
RUI_BUILDID=54eb50bdcd49c540acad2bd6c82ed3408bfbd548             # offsets valid ONLY for this build
RUI_MD5_STOCK=efd5f66e5bafeb7ea4584ec49bf74769                  # stock on-disk md5
RUI_MD5_PATCHED=534dee2294d59de5904203cda9c323cd                # md5 after the 2-literal window patch
# selector literals (FILE offsets; MOVZ int immediates):
FS_OFF1=4594612          # 0x461bb4  width  : 01a08052 (1280) -> 01f08052 (1920)   b64 new: AfCAUg==
FS_OFF2=4594620          # 0x461bbc  height : 81588052 (708)  -> 015a8052 (720)    b64 new: AVqAUg==
FS_OFF1_ORIG=01a08052; FS_OFF1_NEW=01f08052; FS_OFF1_B64=AfCAUg==
FS_OFF2_ORIG=81588052; FS_OFF2_NEW=015a8052; FS_OFF2_B64=AVqAUg==
# the ini (stream aspect) lever, on writable /var:
CP_INI=/var/opt/remoteui/configuration/CarPlay/carplay25.ini
# PhysicalWidth is panel-specific; these are the 12.3" panel's values. For another display, set
# CP_PHYSW_STOCK to its factory PhysicalWidth and recompute CP_PHYSW_FULL = PhysicalHeight x
# (panel_w / panel_h) from its pixel aspect (see RECIPE.md). Leave PhysicalHeight itself unchanged —
# editing it triggers an ini regen that wipes the change.
CP_PHYSW_STOCK=195; CP_PHYSW_FULL=288
# backups (on HU /var, survive reboot) — revert sources:
FS_BK_DIR=/var/opt/swmp/mbtk/fs
RUI_ORIG=$FS_BK_DIR/RemoteUI.orig
CP_INI_BAK=$FS_BK_DIR/carplay25.ini.bak
