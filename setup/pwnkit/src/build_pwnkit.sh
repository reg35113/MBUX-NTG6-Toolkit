#!/bin/sh
# build_pwnkit.sh — build the CVE-2021-4034 PoC for aarch64, ON THE PI (the HU has no compiler).
# Both halves come from the single pwnkit_gconv.c:
#   pwnkit-gconv.so  — evil gconv module (freestanding: -DSHARED, raw syscalls, no libc/CRT/notes)
#   pwnkit-launcher  — launcher (normal libc; re-execs pkexec with argc==0)
# Output goes to ../bin/ under the exact names config.sh / preflight.sh / run-*.sh expect.
set -eu
HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$HERE/pwnkit_gconv.c"
[ -f "$SRC" ] || { echo "cannot find pwnkit_gconv.c (expected next to this script)"; exit 1; }
BIN="$HERE/../bin"; mkdir -p "$BIN"
GCONV="$BIN/pwnkit-gconv.so"; LAUNCH="$BIN/pwnkit-launcher"

# Pick whatever aarch64 gcc the Pi has. On a native aarch64 Pi, cc works.
CC="${CC:-aarch64-linux-gnu-gcc}"
command -v "$CC" >/dev/null 2>&1 || CC=cc
echo "[build] using CC=$CC  src=$SRC  out=$BIN"

# evil gconv module: FREESTANDING (raw syscalls, no libc/CRT/notes) so glibc 2.21's converter
# dlopen accepts it. -DSHARED selects the module half. Flags strip the things that made the first
# attempt fail ("could not open converter"): GNU-property BTI/PAC notes, CRT, stack-protector; sysv hash.
"$CC" -shared -fPIC -DSHARED -nostdlib -ffreestanding -fno-stack-protector \
      -mbranch-protection=none -fno-builtin \
      -Wl,--hash-style=sysv -Wl,-z,noexecstack -Wl,-z,norelro \
      -o "$GCONV" "$SRC"
# belt-and-suspenders: strip any compiler-emitted GNU-property (BTI/PAC) note old glibc might choke on.
objcopy --remove-section .note.gnu.property "$GCONV" 2>/dev/null || true
strip --strip-unneeded "$GCONV" 2>/dev/null || true
# launcher: normal libc, but it must RUN on the HU's glibc 2.21. A plain "$CC -O2" build on a
# modern toolchain (e.g. Debian 13) emits a GLIBC_2.34 symbol-version requirement and the
# launcher dies on the HU with: /lib/libc.so.6: version `GLIBC_2.34' not found
# Build it with zig targeting an old glibc instead. No silent fallback: if zig is missing,
# fail here rather than staging a launcher that cannot run on the HU.
command -v zig >/dev/null 2>&1 || {
  echo "FAIL: zig is required to build pwnkit-launcher for the HU's glibc 2.21."
  echo "      Install zig (https://ziglang.org/download/) and re-run; a plain gcc build"
  echo "      on a modern toolchain produces a launcher the HU cannot execute."
  exit 4
}
zig cc -target aarch64-linux-gnu.2.17 -O2 -o "$LAUNCH" "$SRC"

echo "[build] done:"
ls -la "$GCONV" "$LAUNCH"
file "$GCONV" "$LAUNCH" 2>/dev/null || true

echo "[verify] module must export gconv + gconv_init:"
readelf -sW "$GCONV" 2>/dev/null | grep -E ' (gconv|gconv_init)$' || { echo "FAIL: missing gconv/gconv_init export"; exit 2; }

echo "[verify] module must have ZERO glibc dependency (the original failure cause):"
# grep -c exits 1 when the count is 0 — which is the GOOD case here — so `|| true` keeps the 0 and
# stops `set -e` from aborting the script on success.
NEEDED=$(readelf -dW "$GCONV" 2>/dev/null | grep -c 'NEEDED' || true)
GLIBCV=$(readelf -VW "$GCONV" 2>/dev/null | grep -c 'GLIBC_' || true)
PROP=$(readelf -nW "$GCONV" 2>/dev/null | grep -ci 'GNU_PROPERTY\|BTI\|PAC' || true)
echo "   DT_NEEDED=$NEEDED  GLIBC_version_refs=$GLIBCV  GNU_property_notes=$PROP  (all must be 0)"
if [ "$NEEDED" != 0 ] || [ "$GLIBCV" != 0 ] || [ "$PROP" != 0 ]; then
  echo "FAIL: module still carries a dependency/note that glibc 2.21's converter-dlopen may reject."
  echo "      Inspect readelf -d/-V/-n above; do NOT ship until all three are 0."
  exit 3
fi

echo "[verify] launcher must not require glibc newer than the HU's 2.21:"
LAUNCH_GLIBC=$(readelf -VW "$LAUNCH" 2>/dev/null | grep -o 'GLIBC_[0-9][0-9.]*' | sort -uV | tail -n 1 || true)
echo "   launcher max GLIBC requirement: ${LAUNCH_GLIBC:-none} (must be <= GLIBC_2.21)"
if [ -n "$LAUNCH_GLIBC" ] && [ "$(printf '%s\n%s\n' "$LAUNCH_GLIBC" "GLIBC_2.21" | sort -V | tail -n 1)" != "GLIBC_2.21" ]; then
  echo "FAIL: launcher requires $LAUNCH_GLIBC, newer than the HU's glibc 2.21; it would not run on the HU."
  exit 5
fi

echo "[build] OK — freestanding module, no deps; launcher targets old glibc; staged in $BIN/ as pwnkit-gconv.so + pwnkit-launcher."
echo "[build] setup.sh stages these to the HU over the channel; preflight checks they're present."
