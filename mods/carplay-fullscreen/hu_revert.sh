#!/bin/sh
# hu_revert.sh — undo fullscreen: drop bind overlay, restore verified on-disk RemoteUI.orig (if patched),
# and restore verified stock carplay25.ini.bak.
TGT="$RUI"; NEW="$RUI.restore"; MOUNTS="${PROC_MOUNTS:-/proc/mounts}"
_rdev=$(awk '$2=="/" && $3=="ext4"{print $1; exit}' "$MOUNTS" 2>/dev/null)
[ -n "$_rdev" ] && ROOT_DEV="$_rdev"

file_md5() {
  [ -f "$1" ] && [ ! -L "$1" ] && [ -s "$1" ] || return 1
  _sum=$(md5sum "$1") || return 1
  echo "${_sum%% *}"
}

ini_val() {
  awk -v key="$2" '
    /^\[/ { in_s = ($0 == "[Screen]"); next }
    in_s && index($0, key "=") == 1 { val = substr($0, length(key) + 2); n++ }
    END { if (n == 1) print val; else exit 1 }
  ' "$1" 2>/dev/null
}

restore_fail() {
  echo "RESTORE_FAIL ($1) — keeping existing $TGT"
  rm -f "$NEW"; sync; hu_remount_ro; exit 0
}

echo "-- bind overlay --"
if grep -q 'remoteui/bin/RemoteUI' "$MOUNTS"; then { umount "$TGT" 2>/dev/null || umount -l "$TGT" 2>/dev/null; } && echo "umounted bind"; else echo "no bind"; fi
echo "-- on-disk RemoteUI --"
_cur_md5=$(file_md5 "$TGT") || _cur_md5="invalid"
if [ "$_cur_md5" = "$RUI_MD5_STOCK" ]; then
  echo "already stock (md5=$_cur_md5)"
elif [ -e "$RUI_ORIG" ] || [ -L "$RUI_ORIG" ]; then
  _orig_md5=$(file_md5 "$RUI_ORIG") || _orig_md5="invalid"
  if [ "$_orig_md5" != "$RUI_MD5_STOCK" ]; then
    echo "RESTORE_FAIL ($RUI_ORIG: got=$_orig_md5 want=$RUI_MD5_STOCK) — ABORT"; exit 0
  fi
  CAPV=$(getfattr -n security.capability -e base64 "$TGT" 2>/dev/null | sed -n 's/^security.capability=//p')
  if [ "$(hu_remount_rw)" = "WRITABLE_OK" ]; then
    rm -f "$NEW" || { echo "RESTORE_FAIL (remove $NEW) — ABORT"; hu_remount_ro; exit 0; }
    if cp -p "$RUI_ORIG" "$NEW" && [ "$(file_md5 "$NEW")" = "$RUI_MD5_STOCK" ]; then
      if [ -n "$CAPV" ] && ! setfattr -n security.capability -v "$CAPV" "$NEW" 2>/dev/null; then
        restore_fail "setfattr"
      fi
      hu_replicate_smack "$TGT" "$NEW" >/dev/null
      mv -f "$NEW" "$TGT" || restore_fail "rename"
      echo "restored $RUI_ORIG (md5=$RUI_MD5_STOCK)"
    else
      restore_fail "copy or md5"
    fi
    sync; hu_remount_ro
  else
    echo "NOT_WRITABLE ($ROOT_DEV) — cannot restore on-disk"; hu_remount_ro; exit 0
  fi
else
  echo "patched (md5=$_cur_md5) but NO $RUI_ORIG backup — cannot restore on-disk!"; exit 0
fi

echo "-- ini --"
if [ -e "$CP_INI_BAK" ] || [ -L "$CP_INI_BAK" ]; then
  if [ ! -f "$CP_INI_BAK" ] || [ -L "$CP_INI_BAK" ] || [ ! -s "$CP_INI_BAK" ]; then
    echo "INI_RESTORE_SKIP ($CP_INI_BAK is not a non-empty regular file)"
  else
    _ph=$(ini_val "$CP_INI" PhysicalHeight)
    _bak_ok=1
    case "$_ph" in
      "$CP_E1_PHYSH")
        [ "$(ini_val "$CP_INI_BAK" PhysicalHeight)" = "$CP_E1_PHYSH" ] &&
        [ "$(ini_val "$CP_INI_BAK" PhysicalWidth)"  = "$CP_E1_PHYSW_STOCK" ] &&
        [ "$(ini_val "$CP_INI_BAK" Width)"          = "$CP_E1_W_STOCK" ] &&
        [ "$(ini_val "$CP_INI_BAK" Height)"         = "$CP_E1_H_STOCK" ] || _bak_ok=0
        ;;
      "$CP_E2_PHYSH")
        [ "$(ini_val "$CP_INI_BAK" PhysicalHeight)" = "$CP_E2_PHYSH" ] &&
        [ "$(ini_val "$CP_INI_BAK" PhysicalWidth)"  = "$CP_E2_PHYSW_STOCK" ] &&
        [ "$(ini_val "$CP_INI_BAK" Width)"          = "$CP_E2_W_STOCK" ] &&
        [ "$(ini_val "$CP_INI_BAK" Height)"         = "$CP_E2_H_STOCK" ] || _bak_ok=0
        ;;
      *)
        [ -n "$_ph" ] && [ "$(ini_val "$CP_INI_BAK" PhysicalHeight)" = "$_ph" ] || _bak_ok=0
        ;;
    esac
    if [ "$_bak_ok" = 1 ]; then
      cat "$CP_INI_BAK" > "$CP_INI" && echo "restored ini (PhysicalWidth=$(ini_val "$CP_INI" PhysicalWidth) Width=$(ini_val "$CP_INI" Width) Height=$(ini_val "$CP_INI" Height))"
    else
      echo "INI_RESTORE_SKIP ($CP_INI_BAK failed stock validation for PhysicalHeight=$_ph)"
    fi
  fi
else
  echo "no ini backup"
fi
hu_svc_restart remoteui.service
echo "final: md5=$(file_md5 "$TGT") ini=PhysicalWidth=$(ini_val "$CP_INI" PhysicalWidth) Width=$(ini_val "$CP_INI" Width) Height=$(ini_val "$CP_INI" Height)"
