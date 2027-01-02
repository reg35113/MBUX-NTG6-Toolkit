#!/bin/sh
# hu_persist.sh — lever B ON-DISK (PERMANENT). umount bind -> detect active ext4 root slot (p1/p2) ->
# verify backing binary -> stage & verify in /tmp -> remount-rw + GATE -> atomic swap + post-write
# caps/SMACK -> remount ro -> restart with auto-rollback if RemoteUI won't start.
TGT="$RUI"; WORK=/tmp/RemoteUI.fs_persist; NEW="$RUI.new"; ORIG="$RUI_ORIG"; MOUNTS="${PROC_MOUNTS:-/proc/mounts}"
# Detect actual ext4 root device (handles both A/B slots: /dev/mmcblk0p1 or /dev/mmcblk0p2)
_rdev=$(awk '$2=="/" && $3=="ext4"{print $1; exit}' "$MOUNTS" 2>/dev/null)
[ -n "$_rdev" ] && ROOT_DEV="$_rdev"

file_md5() {
  [ -f "$1" ] && [ ! -L "$1" ] && [ -s "$1" ] || return 1
  _sum=$(md5sum "$1") || return 1
  echo "${_sum%% *}"
}

# 1. drop any bind overlay so the real on-disk backing file is exposed/replaceable
if grep -q 'remoteui/bin/RemoteUI' "$MOUNTS"; then umount "$TGT" 2>/dev/null || umount -l "$TGT" 2>/dev/null; fi
sleep 1
# 2. verify the backing file BEFORE saving it as the stock backup
awk -v tgt="$TGT" '$2=="/" {root=1} $2==tgt {bound=1} END {exit (!root || bound)}' "$MOUNTS" || { echo "cannot confirm bind is gone — ABORT"; exit 0; }
_m=$(file_md5 "$TGT") || { echo "cannot verify $TGT — ABORT (nothing written)"; exit 0; }
[ -n "$RUI_MD5_STOCK" ] && [ "$_m" = "$RUI_MD5_STOCK" ] || { echo "BUILD/STATE MISMATCH md5=$_m want stock=$RUI_MD5_STOCK — wrong build or already-modified; ABORT (nothing written)"; exit 0; }
for spec in $FS_PATCHES; do
  off="${spec%%:*}"; rest="${spec#*:}"; orig="${rest%%:*}"
  cur=$(hu_rb "$TGT" "$off")
  if [ "$cur" != "$orig" ]; then
    echo "BACKING_NOT_STOCK (@$off=$cur want $orig) — ABORT (nothing written)"; exit 0
  fi
done
if [ -e "$ORIG" ] || [ -L "$ORIG" ]; then
  [ "$(file_md5 "$ORIG")" = "$_m" ] || { echo "invalid stock backup: $ORIG — ABORT"; exit 0; }
else
  _bak="$ORIG.tmp.$$"
  if ! mkdir -p "$FS_BK_DIR" || ! rm -f "$_bak" || ! cp -p "$TGT" "$_bak" ||
     [ "$(file_md5 "$_bak")" != "$_m" ] || ! mv -f "$_bak" "$ORIG"; then
    rm -f "$_bak" 2>/dev/null; echo "BACKUP_FAIL $ORIG — ABORT"; exit 0
  fi
fi
CAPV=$(getfattr -n security.capability -e base64 "$TGT" 2>/dev/null | sed -n 's/^security.capability=//p')   # file-caps, for .new + rollback

# 3. stage & verify patched binary in /tmp BEFORE remounting / rw
rm -f "$WORK"
cp -p "$TGT" "$WORK" || { echo "STAGE_COPY_FAIL — ABORT"; exit 0; }
for spec in $FS_PATCHES; do
  off="${spec%%:*}"; rest="${spec#*:}"; rest="${rest#*:}"; rest="${rest#*:}"; b64="$rest"
  if ! hu_patch4 "$WORK" "$off" "$b64"; then
    echo "PATCH_WRITE_FAIL @$off on stage — ABORT"; rm -f "$WORK"; exit 0
  fi
done
for spec in $FS_PATCHES; do
  off="${spec%%:*}"; rest="${spec#*:}"; rest="${rest#*:}"; new="${rest%%:*}"
  cur=$(hu_rb "$WORK" "$off")
  if [ "$cur" != "$new" ]; then
    echo "PATCH_FAIL @$off got=$cur want=$new — ABORT"; rm -f "$WORK"; exit 0
  fi
done
if [ "$(file_md5 "$WORK")" != "$RUI_MD5_PATCHED" ]; then
  echo "STAGE_MD5_FAIL (want $RUI_MD5_PATCHED) — ABORT"; rm -f "$WORK"; exit 0
fi

# 4. remount rw (device-explicit) + mandatory verify-writable gate
if [ "$(hu_remount_rw)" != "WRITABLE_OK" ]; then echo "NOT_WRITABLE despite remount ($ROOT_DEV) — ABORT (fallback: boot-rebind)"; rm -f "$WORK"; hu_remount_ro; exit 0; fi
echo "root writable; $(grep -E ' / ext4' "$MOUNTS")"

# 5. copy staged binary -> .new -> verify full md5 -> replicate caps/SMACK AFTER write -> atomic mv -> remount ro
rm -f "$NEW"
if ! cp -p "$WORK" "$NEW" || [ "$(file_md5 "$NEW")" != "$RUI_MD5_PATCHED" ]; then
  echo "WRITE_OR_MD5_FAIL on .new — ABORT"; rm -f "$NEW" "$WORK"; hu_remount_ro; exit 0
fi
if [ -n "$CAPV" ] && ! setfattr -n security.capability -v "$CAPV" "$NEW" 2>/dev/null; then
  echo "CAP_FAIL on .new — ABORT"; rm -f "$NEW" "$WORK"; hu_remount_ro; exit 0
fi
hu_replicate_smack "$TGT" "$NEW" >/dev/null
if ! mv -f "$NEW" "$TGT"; then
  echo "RENAME_FAIL on .new — ABORT"; rm -f "$NEW" "$WORK"; sync; hu_remount_ro; exit 0
fi
sync; hu_remount_ro
rm -f "$WORK" /tmp/RemoteUI.patched
DISK_MD5=$(file_md5 "$TGT")
_b=""
for spec in $FS_PATCHES; do off="${spec%%:*}"; _b="$_b @$off=$(hu_rb "$TGT" "$off")"; done
echo "on-disk md5=$DISK_MD5 (want $RUI_MD5_PATCHED) bytes:$_b"

# 6. restart + verify; auto-rollback to stock (cap-preserved) if it won't come up
hu_svc_restart remoteui.service
# poll is-active (slow-starting RemoteUI can still be "activating" at a fixed check -> spurious rollback)
_act=""; i=0; while [ "$i" -lt 30 ]; do _act=$(systemctl is-active remoteui.service 2>&1); [ "$_act" = active ] && break; sleep 2; i=$((i+1)); done
if [ "$_act" != active ] || [ "$DISK_MD5" != "$RUI_MD5_PATCHED" ]; then
  echo "!! RemoteUI NOT ACTIVE or md5 mismatch after patch -> AUTO-ROLLBACK to stock"
  [ "$(file_md5 "$ORIG")" = "$RUI_MD5_STOCK" ] || { echo "ROLLBACK_FAIL: invalid stock backup $ORIG"; exit 0; }
  if [ "$(hu_remount_rw)" = "WRITABLE_OK" ]; then
    rm -f "$NEW"
    if cp -p "$ORIG" "$NEW" && [ "$(file_md5 "$NEW")" = "$RUI_MD5_STOCK" ]; then
      [ -n "$CAPV" ] && setfattr -n security.capability -v "$CAPV" "$NEW" 2>/dev/null
      hu_replicate_smack "$TGT" "$NEW" >/dev/null
      mv -f "$NEW" "$TGT"
    else
      rm -f "$NEW"
    fi
    sync; hu_remount_ro
    hu_svc_restart remoteui.service; echo "post-rollback md5=$(file_md5 "$TGT")"
  else
    echo "ROLLBACK_FAIL: NOT_WRITABLE ($ROOT_DEV)"; hu_remount_ro
  fi
else echo "PERSIST_OK — power-cycle + reconnect CarPlay to confirm it survives the reboot."; fi
