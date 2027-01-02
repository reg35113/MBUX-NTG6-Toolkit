#!/bin/sh
# hu_test.sh — lever B via BIND-MOUNT overlay (non-persistent test). On-disk /opt stays pristine;
# reverts on umount/reboot. Patches both enum-1 and enum-2 sites on a /tmp copy (exec-capable tmpfs),
# verifies patched bytes + full md5, replicates file-caps/SMACK AFTER dd, then binds it.
TGT="$RUI"; CP=/tmp/RemoteUI.patched
file_md5() {
  [ -f "$1" ] && [ ! -L "$1" ] && [ -s "$1" ] || return 1
  _sum=$(md5sum "$1") || return 1
  echo "${_sum%% *}"
}
MOUNTS="${PROC_MOUNTS:-/proc/mounts}"
if grep -q 'remoteui/bin/RemoteUI' "$MOUNTS"; then echo "already bind-mounted — run status/revert first; ABORT"; exit 0; fi
_m=$(file_md5 "$TGT") || { echo "cannot verify $TGT — ABORT"; exit 0; }
[ "$_m" = "$RUI_MD5_STOCK" ] || { echo "BUILD/STATE MISMATCH md5=$_m want stock=$RUI_MD5_STOCK — wrong RemoteUI build or already-modified; NOT patching blind; ABORT"; exit 0; }
# guard: all selector sites must be stock (don't double-patch)
for spec in $FS_PATCHES; do
  off="${spec%%:*}"; rest="${spec#*:}"; orig="${rest%%:*}"
  cur=$(hu_rb "$TGT" "$off")
  if [ "$cur" != "$orig" ]; then
    echo "on-disk NOT stock (@$off=$cur want $orig) — ABORT"; exit 0
  fi
done
rm -f "$CP"
cp -p "$TGT" "$CP" || { echo "COPY_FAIL; ABORT"; exit 0; }
for spec in $FS_PATCHES; do
  off="${spec%%:*}"; rest="${spec#*:}"; rest="${rest#*:}"; rest="${rest#*:}"; b64="$rest"
  if ! hu_patch4 "$CP" "$off" "$b64"; then
    echo "PATCH_WRITE_FAIL @$off on copy; ABORT"; rm -f "$CP"; exit 0
  fi
done
for spec in $FS_PATCHES; do
  off="${spec%%:*}"; rest="${spec#*:}"; rest="${rest#*:}"; new="${rest%%:*}"
  cur=$(hu_rb "$CP" "$off")
  if [ "$cur" != "$new" ]; then
    echo "PATCH_FAIL @$off got=$cur want=$new on copy; ABORT"; rm -f "$CP"; exit 0
  fi
done
_pm=$(file_md5 "$CP") || _pm="invalid"
if [ "$_pm" != "$RUI_MD5_PATCHED" ]; then
  echo "PATCH_MD5_FAIL on copy (got=$_pm want=$RUI_MD5_PATCHED); ABORT"; rm -f "$CP"; exit 0
fi
# replicate caps/SMACK AFTER dd writes so Linux cap_inode_killpriv() does not strip them
hu_replicate_caps "$TGT" "$CP"; hu_replicate_smack "$TGT" "$CP"
echo "patched /tmp copy OK md5=$RUI_MD5_PATCHED (on-disk $TGT untouched md5=$_m)"
if mount --bind "$CP" "$TGT" 2>&1; then echo BIND_OK; else echo "BIND_FAIL (SMACK mount policy?) — ABORT"; rm -f "$CP"; exit 0; fi
hu_svc_restart remoteui.service
_b=""
for spec in $FS_PATCHES; do off="${spec%%:*}"; _b="$_b @$off=$(hu_rb "$TGT" "$off")"; done
echo "exe=$(readlink /proc/$(pidof RemoteUI 2>/dev/null)/exe 2>/dev/null) via-bind:$_b"
echo ">>> now UNPLUG the Pi, connect the phone/CarLinkit, and check CarPlay fills the screen."
