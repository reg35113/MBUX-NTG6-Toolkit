#!/bin/bash
# fullscreen.sh — CarPlay WIRED FULLSCREEN for HU6/NTG6 FUP4 (generic: both 10.25" enum 1 & 12.3" enum 2).
#
# Mechanism (two independent levers, BOTH required — window + stream aspect/touch must match 1920x720 = 8:3):
#   (A) ini   : carplay25.ini PhysicalWidth + Width=1920 / Height=720 (auto-detected from PhysicalHeight:
#               91.4 -> 10.25" enum 1: 162.53->243.73, 1280x720->1920x720;
#               108  -> 12.3"  enum 2: 195->288,       1280x708->1920x720).
#   (B) binary: RemoteUI ELF window selector -> 1920x720 (patches both enum-1 & enum-2 MOVZ literals).
#   A-only = squeezed;  B-only = wrong aspect / misaligned touch;  A+B = full 1920x720 + 1:1 touch.
#
# MODES (need setup READY = root-channel live on :PORT):
#   bash fullscreen.sh status     # read current state (panel auto-detected) — READ-ONLY
#   bash fullscreen.sh ini        # apply lever A (ini PhysicalWidth + Width/Height, verified stock backup)
#   bash fullscreen.sh test       # apply lever B via BIND-MOUNT overlay (reverts on reboot)
#   bash fullscreen.sh persist    # apply lever B ON-DISK (auto-detects p1/p2 rootfs, remount-rw + atomic mv)
#   bash fullscreen.sh revert     # undo bind + on-disk patch + ini (restore verified stock backups)
#
# TYPICAL FLOW: `ini` -> `test` -> unplug Pi, connect phone, verify fullscreen -> re-plug Pi -> `persist`
#              -> power-cycle to confirm it survives.  BuildID-gated; aborts on any byte mismatch.
set -u
KIT="$(cd "$(dirname "$0")/../.." && pwd)"; . "$KIT/mods/carplay-fullscreen/config.sh" || exit $?
MODE="${1:-status}"
HU="$KIT/mods/carplay-fullscreen/hu_${MODE}.sh"
[ -f "$HU" ] || { echo "unknown mode '$MODE' (status|ini|test|persist|revert)"; exit 2; }

# constants header: Pi-side config.sh values -> HU-side shell vars the hu_*.sh use
HDR="RUI='$RUI'; RUI_MD5_STOCK='$RUI_MD5_STOCK'; RUI_MD5_PATCHED='$RUI_MD5_PATCHED'
RUI_MD5_PATCHED_ENUM1='$RUI_MD5_PATCHED_ENUM1'; RUI_MD5_PATCHED_ENUM2='$RUI_MD5_PATCHED_ENUM2'
FS_PATCHES='$FS_PATCHES'
CP_INI='$CP_INI'; CP_WIDTH_FULL='$CP_WIDTH_FULL'; CP_HEIGHT_FULL='$CP_HEIGHT_FULL'
CP_E1_PHYSH='$CP_E1_PHYSH'; CP_E1_PHYSW_STOCK='$CP_E1_PHYSW_STOCK'; CP_E1_PHYSW_FULL='$CP_E1_PHYSW_FULL'
CP_E1_W_STOCK='$CP_E1_W_STOCK'; CP_E1_H_STOCK='$CP_E1_H_STOCK'
CP_E2_PHYSH='$CP_E2_PHYSH'; CP_E2_PHYSW_STOCK='$CP_E2_PHYSW_STOCK'; CP_E2_PHYSW_FULL='$CP_E2_PHYSW_FULL'
CP_E2_W_STOCK='$CP_E2_W_STOCK'; CP_E2_H_STOCK='$CP_E2_H_STOCK'
FS_BK_DIR='$FS_BK_DIR'; RUI_ORIG='$RUI_ORIG'; CP_INI_BAK='$CP_INI_BAK'"

echo "=== fullscreen.sh mode=$MODE (target $RUI, BuildID ${RUI_BUILDID%%cd*}…) ==="
OUT=$( { cat "$KIT/utils/hu-lib.sh"; printf '%s\n' "$HDR"; cat "$HU"; } | TAG="fs_${MODE}" bash "$KIT/utils/hu-run.sh" ); rc=$?
echo "$OUT"
if [ "$rc" -ne 0 ]; then echo "fullscreen.sh: HU run FAILED (rc=$rc) — is the channel up (setup.sh READY)? Nothing changed." >&2; exit "$rc"; fi
# audit: log any state-changing mode
case "$MODE" in ini|test|persist|revert)
  "$KIT/utils/record.sh" PATCH "fullscreen.sh $MODE — $(printf '%s' "$OUT" | tr '\n' ' ' | tail -c 240)" >/dev/null 2>&1 || true ;;
esac
