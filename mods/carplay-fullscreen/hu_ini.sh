#!/bin/sh
# hu_ini.sh — lever A: carplay25.ini PhysicalWidth + Width=1920 / Height=720 (touch HID logical max).
# Auto-detects the panel from [Screen] PhysicalHeight (kept unchanged — height-keyed regen sentinel).
# Inode-safe write, with strict stock validation on both existing and newly-created backups.
ini_val() {
  awk -v key="$2" '
    /^\[/ { in_s = ($0 == "[Screen]"); next }
    in_s && index($0, key "=") == 1 { val = substr($0, length(key) + 2); n++ }
    END { if (n == 1) print val; else exit 1 }
  ' "$1" 2>/dev/null
}

[ -f "$CP_INI" ] || { echo "INI_FAIL ($CP_INI not found) — not written"; exit 0; }

cur_ph=$(ini_val "$CP_INI" PhysicalHeight) || { echo "INI_FAIL (cannot read [Screen] PhysicalHeight in $CP_INI) — not written"; exit 0; }
case "$cur_ph" in
  "$CP_E1_PHYSH")
    PANEL="enum1 (10.25\")"
    CP_PHYSW_STOCK="$CP_E1_PHYSW_STOCK"; CP_PHYSW_FULL="$CP_E1_PHYSW_FULL"
    CP_WIDTH_STOCK="$CP_E1_W_STOCK"; CP_HEIGHT_STOCK="$CP_E1_H_STOCK"
    ;;
  "$CP_E2_PHYSH")
    PANEL="enum2 (12.3\")"
    CP_PHYSW_STOCK="$CP_E2_PHYSW_STOCK"; CP_PHYSW_FULL="$CP_E2_PHYSW_FULL"
    CP_WIDTH_STOCK="$CP_E2_W_STOCK"; CP_HEIGHT_STOCK="$CP_E2_H_STOCK"
    ;;
  *)
    echo "INI_FAIL (unsupported [Screen] PhysicalHeight=$cur_ph; supported: $CP_E1_PHYSH [enum1 10.25\"], $CP_E2_PHYSH [enum2 12.3\"]) — not written"
    exit 0
    ;;
esac

is_stock_ini() {
  [ -f "$1" ] && [ ! -L "$1" ] &&
    [ "$(ini_val "$1" PhysicalHeight)" = "$cur_ph" ] &&
    [ "$(ini_val "$1" PhysicalWidth)" = "$CP_PHYSW_STOCK" ] &&
    [ "$(ini_val "$1" Width)" = "$CP_WIDTH_STOCK" ] &&
    [ "$(ini_val "$1" Height)" = "$CP_HEIGHT_STOCK" ]
}

backup_ini() {
  if [ -e "$CP_INI_BAK" ] || [ -L "$CP_INI_BAK" ]; then
    is_stock_ini "$CP_INI_BAK" || {
      echo "invalid backup $CP_INI_BAK (expected regular file with PhysicalHeight=$cur_ph PhysicalWidth=$CP_PHYSW_STOCK Width=$CP_WIDTH_STOCK Height=$CP_HEIGHT_STOCK) — refusing to overwrite"
      return 1
    }
    echo "keeping existing ini backup -> $CP_INI_BAK (md5 $(md5sum "$CP_INI_BAK" | cut -d' ' -f1))"; return 0
  fi
  # Never save a partially-modified live INI as the stock backup
  if ! is_stock_ini "$CP_INI"; then
    echo "refusing to create stock backup from non-stock $CP_INI (need PhysicalWidth=$CP_PHYSW_STOCK Width=$CP_WIDTH_STOCK Height=$CP_HEIGHT_STOCK; restore stock ini or provide a verified $CP_INI_BAK first)"
    return 1
  fi
  mkdir -p "$FS_BK_DIR" || return 1
  tmp_bak="$CP_INI_BAK.tmp.$$"; rm -f "$tmp_bak" || return 1
  src_md5=$(md5sum "$CP_INI" | cut -d' ' -f1)
  if [ -n "$src_md5" ] && cp -p "$CP_INI" "$tmp_bak" &&
     [ "$(md5sum "$tmp_bak" | cut -d' ' -f1)" = "$src_md5" ] &&
     mv -f "$tmp_bak" "$CP_INI_BAK"; then
    echo "backed up ini -> $CP_INI_BAK (md5 $src_md5)"; return 0
  fi
  rm -f "$tmp_bak"; return 1
}

cur_pw=$(ini_val "$CP_INI" PhysicalWidth) || { echo "INI_FAIL (cannot read [Screen] PhysicalWidth) — not written"; exit 0; }
cur_w=$(ini_val "$CP_INI" Width)          || { echo "INI_FAIL (cannot read [Screen] Width) — not written"; exit 0; }
cur_h=$(ini_val "$CP_INI" Height)         || { echo "INI_FAIL (cannot read [Screen] Height) — not written"; exit 0; }
echo "panel   : $PANEL (PhysicalHeight=$cur_ph)"
echo "current : PhysicalWidth=$cur_pw  Width=$cur_w  Height=$cur_h"

need_pw=0; need_w=0; need_h=0
if [ "$cur_pw" = "$CP_PHYSW_STOCK" ]; then need_pw=1
elif [ "$cur_pw" != "$CP_PHYSW_FULL" ]; then
  echo "INI_FAIL (unexpected PhysicalWidth=$cur_pw, want $CP_PHYSW_STOCK or $CP_PHYSW_FULL) — not written"; exit 0
fi
if [ "$cur_w" = "$CP_WIDTH_STOCK" ]; then need_w=1
elif [ "$cur_w" != "$CP_WIDTH_FULL" ]; then
  echo "INI_FAIL (unexpected Width=$cur_w, want $CP_WIDTH_STOCK or $CP_WIDTH_FULL) — not written"; exit 0
fi
if [ "$cur_h" = "$CP_HEIGHT_STOCK" ] && [ "$CP_HEIGHT_STOCK" != "$CP_HEIGHT_FULL" ]; then need_h=1
elif [ "$cur_h" != "$CP_HEIGHT_FULL" ]; then
  echo "INI_FAIL (unexpected Height=$cur_h, want $CP_HEIGHT_STOCK or $CP_HEIGHT_FULL) — not written"; exit 0
fi

changed=0
if [ "$need_pw" = 0 ] && [ "$need_w" = 0 ] && [ "$need_h" = 0 ]; then
  echo "INI_ALREADY_FULL (PhysicalWidth=$CP_PHYSW_FULL Width=$CP_WIDTH_FULL Height=$CP_HEIGHT_FULL)"
  is_stock_ini "$CP_INI_BAK" || echo "WARN: $CP_INI_BAK missing or invalid (expected PhysicalHeight=$cur_ph PhysicalWidth=$CP_PHYSW_STOCK Width=$CP_WIDTH_STOCK Height=$CP_HEIGHT_STOCK)"
elif ! backup_ini; then
  echo "INI_FAIL (backup) — not written"
else
  tmp_new="/tmp/cp_ini.$$.new"
  rm -f "$tmp_new"
  awk \
    -v pw_old="PhysicalWidth=$CP_PHYSW_STOCK" -v pw_new="PhysicalWidth=$CP_PHYSW_FULL" -v do_pw="$need_pw" \
    -v w_old="Width=$CP_WIDTH_STOCK"          -v w_new="Width=$CP_WIDTH_FULL"         -v do_w="$need_w" \
    -v h_old="Height=$CP_HEIGHT_STOCK"        -v h_new="Height=$CP_HEIGHT_FULL"       -v do_h="$need_h" \
    '
    /^\[/ { in_s = ($0 == "[Screen]"); print; next }
    in_s && do_pw == 1 && $0 == pw_old { print pw_new; next }
    in_s && do_w  == 1 && $0 == w_old  { print w_new;  next }
    in_s && do_h  == 1 && $0 == h_old  { print h_new;  next }
    { print }
    ' "$CP_INI" > "$tmp_new"
  ok=1
  [ "$(ini_val "$tmp_new" PhysicalHeight)" = "$cur_ph" ]         || ok=0
  [ "$(ini_val "$tmp_new" PhysicalWidth)"  = "$CP_PHYSW_FULL" ]  || ok=0
  [ "$(ini_val "$tmp_new" Width)"          = "$CP_WIDTH_FULL" ]  || ok=0
  [ "$(ini_val "$tmp_new" Height)"         = "$CP_HEIGHT_FULL" ] || ok=0
  [ "$(wc -l <"$CP_INI")" = "$(wc -l <"$tmp_new")" ]             || ok=0
  if [ "$ok" = 1 ]; then
    if cat "$tmp_new" > "$CP_INI"; then
      echo "INI_OK (inode-safe write, kept owner/mode)"; changed=1
    else
      echo "INI_FAIL (write) — check $CP_INI (backup at $CP_INI_BAK)"
    fi
  else
    echo "INI_FAIL (sanity) — not written"
  fi
  rm -f "$tmp_new"
fi
# only bounce the service if something actually changed
if [ "$changed" = 1 ]; then hu_svc_restart remoteui.service; else echo "skipped remoteui restart"; fi
echo "now     : PhysicalWidth=$(ini_val "$CP_INI" PhysicalWidth)  Width=$(ini_val "$CP_INI" Width)  Height=$(ini_val "$CP_INI" Height)  PhysicalHeight=$(ini_val "$CP_INI" PhysicalHeight)"
