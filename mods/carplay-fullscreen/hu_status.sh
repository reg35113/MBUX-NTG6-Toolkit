#!/bin/sh
# hu_status.sh — READ-ONLY fullscreen state. (prepended with hu-lib.sh + constants header)
ini_val() {
  awk -v key="$2" '
    /^\[/ { in_s = ($0 == "[Screen]"); next }
    in_s && index($0, key "=") == 1 { val = substr($0, length(key) + 2); n++ }
    END { if (n == 1) print val; else exit 1 }
  ' "$1" 2>/dev/null
}

_ph=$(ini_val "$CP_INI" PhysicalHeight)
case "$_ph" in
  "$CP_E1_PHYSH") _panel="enum1 (10.25\")"; _pws="$CP_E1_PHYSW_STOCK"; _pwf="$CP_E1_PHYSW_FULL"; _ws="$CP_E1_W_STOCK"; _hs="$CP_E1_H_STOCK" ;;
  "$CP_E2_PHYSH") _panel="enum2 (12.3\")";  _pws="$CP_E2_PHYSW_STOCK"; _pwf="$CP_E2_PHYSW_FULL"; _ws="$CP_E2_W_STOCK"; _hs="$CP_E2_H_STOCK" ;;
  *)              _panel="unknown (PhysicalHeight=${_ph:-missing})"; _pws="?"; _pwf="?"; _ws="?"; _hs="?" ;;
esac
_m=$(md5sum "$RUI" 2>/dev/null | cut -d' ' -f1)
case "$_m" in
  "$RUI_MD5_STOCK")         _ms="stock" ;;
  "$RUI_MD5_PATCHED")       _ms="patched (enum1+enum2)" ;;
  "$RUI_MD5_PATCHED_ENUM1") _ms="patched (legacy enum1-only)" ;;
  "$RUI_MD5_PATCHED_ENUM2") _ms="patched (legacy enum2-only)" ;;
  *)                        _ms="other" ;;
esac
_sel=""
for spec in $FS_PATCHES; do
  off="${spec%%:*}"; rest="${spec#*:}"; orig="${rest%%:*}"; rest="${rest#*:}"; new="${rest%%:*}"
  _sel="$_sel @$off=$(hu_rb "$RUI" "$off")(stock=$orig,new=$new)"
done

echo "panel (detected)  : $_panel"
echo "ini PhysicalWidth : $(ini_val "$CP_INI" PhysicalWidth)   (stock=$_pws full=$_pwf; PhysicalHeight=${_ph:-missing})"
echo "ini Width/Height  : $(ini_val "$CP_INI" Width)x$(ini_val "$CP_INI" Height)   (stock=${_ws}x${_hs} full=${CP_WIDTH_FULL}x${CP_HEIGHT_FULL})"
echo "on-disk RemoteUI  : md5=$_m [$_ms]  (stock=$RUI_MD5_STOCK patched=$RUI_MD5_PATCHED)"
echo "selector bytes    :$_sel"
MOUNTS="${PROC_MOUNTS:-/proc/mounts}"
echo "bind overlay      : $(grep -i 'remoteui/bin/RemoteUI' "$MOUNTS" 2>/dev/null || echo none)"
echo "RemoteUI service  : is-active=$(systemctl is-active remoteui.service 2>&1) exe=$(readlink /proc/$(pidof RemoteUI 2>/dev/null)/exe 2>/dev/null)"
echo "root mount        : $(grep -E ' / ext4' "$MOUNTS")"
echo "backups           : $(ls -la "$RUI_ORIG" "$CP_INI_BAK" 2>&1 | tr '\n' ';')"
