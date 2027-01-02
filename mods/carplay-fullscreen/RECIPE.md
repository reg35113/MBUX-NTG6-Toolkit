# RECIPE — porting the fullscreen CarPlay patch to a DIFFERENT RemoteUI build

The scripts in this folder are **BuildID-gated**: the offsets and bytes in `mods/carplay-fullscreen/config.sh` are
valid *only* for our RemoteUI (`BuildID 54eb50bd…`, stock md5 `efd5f66e…`). On any other build, the
`hu_*` scripts abort on the md5/byte mismatch — **by design**, so no patch is applied blindly. If the HU
gets a firmware update (or a different market/VIN) the binary moves and you must
re-derive the two offsets and their replacement bytes. This document is how.

You only need this for **lever B (the RemoteUI window patch)**. Lever A (the `carplay25.ini`
`PhysicalWidth` edit) is build-independent — see "Lever A is portable" at the bottom.

---

## 0. The mechanism you're re-locating

RemoteUI has a **window-selector**: when a projection source (CarPlay) attaches, it loads the HU
window geometry as two hardcoded immediates and hands them to the compositor. On our panel the stock
values are **1280 × 708** (a pillarboxed sub-window of the real 1920×720 panel). The patch rewrites
those two immediates to **1920 × 720** so the window fills the physical panel. The stream side (lever A)
is made to match aspect 8:3 so the HU's stretch-to-fill scales uniformly — no squeeze, no box.

On AArch64 each value is a single **`MOVZ W<d>, #imm, LSL #0`** instruction = **4 bytes**. Patching is
just rewriting the imm16 field of two instructions. No length change, no relocation, no re-sign
(RemoteUI is not signature-checked on this HU — only its `security.capability` xattr matters, which the
scripts replicate on the copy).

---

## 1. Get the new binary onto the Pi

With `setup/` READY (live root-channel):
```sh
cd ~/mbtk
bash utils/pull.sh /opt/remoteui/bin/RemoteUI          # -> ~/mbtk_artifacts/RemoteUI  (md5-verified)
# record its identity so you never confuse builds later:
echo 'md5sum /opt/remoteui/bin/RemoteUI; readelf -n /opt/remoteui/bin/RemoteUI 2>/dev/null | grep -i build' \
  | bash utils/hu-run.sh
```
Note the **md5** and the **GNU BuildID** — these become the new `RUI_MD5_STOCK` / `RUI_BUILDID`.

---

## 2. Find the two instructions (pick ONE method)

### Method A — byte scan (fastest; works if the stock immediates are unchanged)
The stock instructions encode as these little-endian 4-byte words (what's in our build):

| value | `MOVZ W1,#…` | file bytes (LE) |
|---|---|---|
| width  1280 | `MOVZ W1,#1280` | `01 a0 80 52` |
| height  708 | `MOVZ W1,#708`  | `81 58 80 52` |

The 1280×708 stock figure was read off a CarPlay screenshot; Android likely uses the same selector.

Search the pulled binary for them:
```sh
cd ~/mbtk_artifacts
xxd RemoteUI | grep -n '01a0 8052'      # width literal
xxd RemoteUI | grep -n '8158 8052'      # height literal
# or exact byte offsets:
python3 - <<'PY'
d=open('RemoteUI','rb').read()
for tag,pat in [('W1280',b'\x01\xa0\x80\x52'),('H708',b'\x81\x58\x80\x52')]:
    i=-1; hits=[]
    while True:
        i=d.find(pat,i+1)
        if i<0: break
        hits.append(hex(i))
    print(tag, hits)
PY
```
If each pattern has **exactly one** hit and they sit a few bytes apart (ours: `0x461bb4` width,
`0x461bbc` height — 8 bytes apart, the two halves of the same selector), you've found them. If the
build uses **different stock dimensions** (not 1280×708) or there are **multiple** hits, use Method B.

### Method B — disassemble / Ghidra (authoritative; use when the scan is ambiguous)
```sh
# quick objdump sweep for MOVZ into the window regs near the projection-attach path:
aarch64-linux-gnu-objdump -d RemoteUI | grep -nE 'movz\s+w[0-9]+, #(1280|708|1920|720|…)'
```
Or in Ghidra: find the window-selector by xref from the CarPlay source-config path
(`carplay::video::CSourceConfigEventData` / `CConfigModifier::updateDisplayParameters` /
strings like `Screen`, `DisplayType`, the compositor `createWindow`/`setGeometry` call). The two
`MOVZ` feeding the width/height arguments of that call are your targets. Read their **file offset**
(Ghidra: address − image base + file-section delta; or just copy the 4 bytes and byte-scan them as in
Method A to get the offset). Confirm the pair are the *window* dims (panel sub-rect), **not** the
stream/advertisement dims and **not** some unrelated 1280 elsewhere in the binary.

> Sanity: the width offset should read back the width literal and the height offset the height
> literal. The `hu_status` byte-read (`hu_rb`) and the config `FS_OFF*_ORIG` are your cross-check.

---

## 3. Encode the replacement bytes

Target is always the **physical panel**: width **1920**, height **720** (unless a future panel differs —
then use that panel's real pixel dims). Encode each as `MOVZ W<d>, #N, LSL #0`:

```
instr_word = 0x52800000 | (N << 5) | d          # d = destination register (keep the stock Rd!)
file_bytes = instr_word little-endian (4 bytes)
```
`d` (the Rd field, low 5 bits) **must stay whatever the stock instruction used** — don't change the
register, only the immediate. Our build uses `W1` (d=1). One-shot encoder:

```sh
python3 - <<'PY'
import base64,struct
def movz(N,d):                       # MOVZ W<d>, #N, LSL #0
    w = 0x52800000 | (N<<5) | (d&0x1f)
    b = struct.pack('<I', w)
    return b.hex(), base64.b64encode(b).decode()
for name,N,d in [('width',1920,1),('height',720,1)]:
    hx,b64 = movz(N,d)
    print(f'{name:7} N={N:5} d={d}  bytes={hx}  b64={b64}')
PY
```
For our build this prints `width … bytes=01f08052 b64=AfCAUg==` and `height … bytes=015a8052
b64=AVqAUg==` — exactly the values in `config.sh`. (To *decode* an unknown stock word the other way:
`N = (word >> 5) & 0xffff`, `d = word & 0x1f`.)

---

## 4. Update `config.sh`, then run the scripts unchanged

Edit `mods/carplay-fullscreen/config.sh` — replace the fullscreen block's identity + `FS_PATCHES`
tuples (`decimal_offset:orig_hex:new_hex:new_base64`):
```sh
RUI_BUILDID=<new build-id>
RUI_MD5_STOCK=<md5 of the pulled stock binary>
RUI_MD5_PATCHED=<fill in AFTER a dry patch: md5 of the patched copy — see note>
FS_PATCHES="<e1_w_off>:<orig>:01f08052:AfCAUg== <e2_w_off>:<orig>:01f08052:AfCAUg== <e2_h_off>:<orig>:015a8052:AVqAUg=="
```
`RUI_MD5_PATCHED` is just the md5 after applying all tuples in `FS_PATCHES` — compute it on the Pi
so the status/verify gates have the right target:
```sh
cp ~/mbtk_artifacts/RemoteUI /tmp/r.new
python3 - <<'PY'
import base64
f=open('/tmp/r.new','r+b')
for off,b64 in [(<e1_w_off>, 'AfCAUg=='), (<e2_w_off>, 'AfCAUg=='), (<e2_h_off>, 'AVqAUg==')]:
    f.seek(off); f.write(base64.b64decode(b64))
f.close()
PY
md5sum /tmp/r.new          # -> this is RUI_MD5_PATCHED
```
Everything downstream is already generic: `fullscreen.sh` injects these constants as the HU-side
header, and `hu_test`/`hu_persist`/`hu_status` iterate over `FS_PATCHES`. **No HU-side script needs
editing** — the gates (`md5 == RUI_MD5_STOCK`, every `FS_PATCHES` site == `orig`) now match the new
build and the same `status → test → persist → revert` flow applies.

---

## 5. Validate (never skip on a new build)

```sh
bash mods/carplay-fullscreen/fullscreen.sh status   # md5 == new stock, bytes == new ORIG, service active
bash mods/carplay-fullscreen/fullscreen.sh ini      # lever A (build-independent)
bash mods/carplay-fullscreen/fullscreen.sh test     # bind-mount a /tmp patched copy (reverts on reboot)
#   -> UNPLUG Pi, connect CarPlay, confirm it fills the panel with NO squeeze/box
bash mods/carplay-fullscreen/fullscreen.sh persist  # only after test looks right
```
The `test` mode is the whole point of this being safe on an unknown build: it proves the offsets are
correct **without writing `/opt`**. If the window comes up wrong (shifted, cropped, wrong dims) you
found the wrong `MOVZ` pair — reboot (drops the bind), go back to step 2 Method B. Only `persist`
after `test` is visually confirmed.

---

## Pitfalls specific to re-porting

- **Wrong `MOVZ` pair.** The commonest error. 1280 and 708 (or 1920) appear many times in a media
  binary. Disambiguate by the *function* (the projection window-selector), not by the value alone. The
  width/height pair should be adjacent (same basic block) and feed the same compositor call.
- **Different stock window dims.** A build might clamp to something other than 1280×708. The *target*
  is still the physical panel (1920×720); only `FS_OFF*_ORIG` change. Decode the stock words with the
  `N=(word>>5)&0xffff` formula to confirm what they actually are before trusting the scan.
- **Changed register (Rd).** If the stock `MOVZ` targets `W2` not `W1`, keep d=2 in the encoder or you
  corrupt the following instruction's input. Always preserve the stock Rd.
- **Shifted immediate (`LSL #16`).** If a value is loaded as `MOVZ …, LSL #16` the `hw` field (bits
  22:21) is nonzero and this formula (shift 0) is wrong. 1920/720 fit in 16 bits so this won't happen
  for the new values, but a *stock* value could be shifted — decode, don't assume.
- **`security.capability` / SMACK.** Already handled by `hu_replicate_caps` + `hu_replicate_smack` in
  the scripts — don't `cp` the binary by hand without replicating them or the service is exec-denied.
- **No firmware restore.** As always: `RemoteUI.orig` + `carplay25.ini.bak` on HU `/var` are the only
  revert sources. `persist` captures `.orig` before the first write and auto-rolls-back if the patched
  binary won't start. Keep them.

---

## Lever A is portable (no re-derivation)

The `carplay25.ini` edit needs no build-specific work — it's a config value, not a binary offset. The
rule is geometric, derived from the panel, not the build:

```
PhysicalWidth = PhysicalHeight × (panel_width / panel_height)
             = 108 × (1920 / 720) = 288        # keep PhysicalHeight at its stock value
```
Keep `PhysicalHeight` **unchanged** (it's the height-keyed regen sentinel — changing only width avoids
an ini regen that would wipe the edit). If a future panel isn't 1920×720, recompute `PhysicalWidth`
from its real pixel aspect; the `hu_ini.sh` logic is otherwise unchanged.
Stock `PhysicalWidth`/`PhysicalHeight` values depend on the panel size (`DisplayType` enum), not
the vehicle model (both GLC and GLE ship in 10.25″ and 12.3″ configs):
- **`DisplayType` enum 1 (10.25″ `1920×720`):** `PhysicalHeight=91.4`, `PhysicalWidth=162.53 → 243.73`, `Width=1280 → 1920`, `Height=720` (already `720`).
- **`DisplayType` enum 2 (12.3″ `1920×720`):** `PhysicalHeight=108`, `PhysicalWidth=195 → 288`, `Width=1280 → 1920`, `Height=708 → 720`.

Updating **`Width=1920`** and **`Height=720`** in `carplay25.ini` alongside `PhysicalWidth` is
required on **both** panels so `libconn_carplay.so`'s touch HID descriptor reports the full
`1920×720` coordinate range (otherwise outer-edge taps are dead/misaligned).

---

## Supported panel variants (`DisplayType` enum 1 & enum 2, BuildID `54eb50bd…`)

The same stock `RemoteUI` binary (`BuildID 54eb50bdcd49c540acad2bd6c82ed3408bfbd548`, stock md5
`efd5f66e5bafeb7ea4584ec49bf74769`, `apilevel/ntg6/081`) handles all display types via the CarPlay
window-selector switch at `0x461b5c`:

| Field | Enum 1 (10.25″ `1920×720`, e.g. 2020 GLC X253) | Enum 2 (12.3″ `1920×720`, e.g. 2020 GLE / 2021 S213) |
|---|---|---|
| Width offset (`MOVZ W1`) | `0x461b94` (`4594580`): `1280 → 1920` (`01a08052` → `01f08052`) | `0x461bb4` (`4594612`): `1280 → 1920` (`01a08052` → `01f08052`) |
| Height offset (`MOVZ W1`) | `0x461b9c` (`4594588`): already `720` (`015a8052`, unchanged) | `0x461bbc` (`4594620`): `708 → 720` (`81588052` → `015a8052`) |
| `carplay25.ini` `PhysicalHeight` (sentinel) | `91.4` (unchanged) | `108` (unchanged) |
| `carplay25.ini` `PhysicalWidth` | `162.53 → 243.73` | `195 → 288` |
| `carplay25.ini` `Width × Height` | `1280×720 → 1920×720` | `1280×708 → 1920×720` |

Because the enum-1 and enum-2 switch arms are disjoint, `mods/carplay-fullscreen/` patches **all
three** sites in one generic pass (combined patched md5 `2189a08ba78ec2dec89d0563e16534fd`; legacy
single-enum md5s `95ef4a4d58ec520259fc29b82fc08f46` [enum 1] and `534dee2294d59de5904203cda9c323cd`
[enum 2]) and auto-detects the panel in `carplay25.ini` from `PhysicalHeight` — no profile flag is
needed. (`DisplayType` enum 0 is a `960×540` display, likely 7″, and is left untouched until its
target full width is verified.)

```sh
bash mods/carplay-fullscreen/fullscreen.sh status
bash mods/carplay-fullscreen/fullscreen.sh ini
bash mods/carplay-fullscreen/fullscreen.sh test
bash mods/carplay-fullscreen/fullscreen.sh persist
```
