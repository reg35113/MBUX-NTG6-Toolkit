# MBUX NTG6 Toolkit

Toolkit to enable root access to the Mercedes NTG6/HU6 head unit. It enables tweaking head-unit
behaviors, such as fullscreen CarPlay. It also includes utilities to transfer files and run detached
scripts for further reverse engineering — e.g. toward wireless CarPlay/Android Auto and turn-by-turn
navigation on the instrument cluster.

The toolkit runs **on a Raspberry Pi** 4B that acts as a USB (NCM) gadget to the head unit. Clone it into
your home directory on the Pi (`~/mbtk`) and run everything from there. Any Linux single-board computer
with USB device/OTG support and NCM gadget mode works too — e.g. Raspberry Pi 5, CM5, or Zero 2 W. A
microcontroller like the Pico 2W won't work: it has no Linux.

**Why open source.** Head-unit mods are usually sold as opaque black boxes: you pay, you plug in, and
you have no idea what got written to your car or how to undo it. This toolkit is the opposite — every
change is **auditable and verifiable**. You can read exactly what each script does, see the precise
bytes it patches (and the backups it keeps), confirm the result on your own unit, and revert it.
Nothing is hidden and nothing phones home — you own the car, so you should be able to see and trust
every change made to it.

Once you have a root shell, you can read and patch **any** component on the head unit — which
is precisely what puts features like wireless CarPlay/Android Auto and turn-by-turn navigation on the
instrument cluster within reach. With root solved, fullscreen CarPlay is just the first mod built on top. If you reverse-engineer something
new, feel free to open a PR with your mod.

Disclaimer: modifying head-unit software could risk bricking the head unit, which may or may not be
recoverable by a dealer. Proceed only if you understand what each step does and accept the risk — read
the scripts first — being able to is the whole point of this being open — and don't run anything you can't explain.
There are no guarantees and no warranty (see [License & contributing](#license--contributing)); it's your vehicle and your responsibility,
and no contributor is liable for any damage, data loss, or dealer visit that results.

**Back up first.** Before applying any change, pull a copy of every file you're about to touch to
somewhere safe *off* the head unit — the Pi or your computer, via `utils/pull.sh`. The scripts keep
on-HU backups for `revert`, but those live on the head unit; if it won't boot, an off-device copy is
your only way back.

## Part 1: Root
Root is acquired by chaining two public exploits — **CVE-2021-4034** (PwnKit) and **CVE-2023-34404**
(the GCF `:2021` injection) — into a standing **full-caps root shell** (uid 0) that the HU
dials back to the Pi on `:4004` (the **root-channel**). It is deliberately **ephemeral** — a transient
`systemd-run` unit that is gone on power-off, so there is no permanent backdoor on your HU. `setup/`
makes **no** HU edits (link + shell only). Go through this before any modification.

### Privilege tiers
Two tiers are reachable with the scripts:

| Tier | What it can do | How to get there |
|---|---|---|
| **Non-root shell** — uid 1013 (the GCF service user) | read what uid 1013 can read; stage files to `/tmp` | `gcf/open-dialback.sh` fires `reverse-shell.nonl` and catches the shell the HU dials to Pi `:4004` |
| **Full-caps root** — uid 0, `CapEff=0x3fffffffff` | read/patch **anything** — all caps bypass DAC **and** SMACK, including the read-only, SMACK-guarded `/opt/remoteui` | `setup.sh` → READY, which leaves this shell dialing `:4004` |

### One-time (fresh Pi)
```sh
git clone <repo-url> ~/mbtk
bash ~/mbtk/setup/provision-pi.sh   # deps (python3, nc, base64, ip, attr/getfattr…), dwc2 gadget, artifact check
# if it says so: add 'dtoverlay=dwc2' to /boot/firmware/config.txt and reboot
```

#### Build the pwnkit binaries
The two PwnKit artifacts (`pwnkit-gconv.so` — the evil gconv module; `pwnkit-launcher` — re-execs
`pkexec` with `argc==0`) are built from source (`setup/pwnkit/src/`, both halves come from the single
`pwnkit_gconv.c`). Build them **on the Pi** (the HU has no compiler); output lands in `setup/pwnkit/bin/`:
```sh
bash ~/mbtk/setup/pwnkit/src/build_pwnkit.sh   # aarch64-linux-gnu-gcc, falls back to cc on a native-aarch64 Pi
```
The build verifies the module and refuses to emit a bad one; the how and why are in
[src/README](setup/pwnkit/src/README.md).

**Portability:** the exploit keys on *firmware*, not vehicle identity. The same firmware level transfers
directly; a different FUP/firmware must be re-checked — see [src/README](setup/pwnkit/src/README.md).
Use only on an NTG6 you are authorized to test.

### At the car
Engine running — see [Network / safety](#network--safety). Plug the Pi into the head unit's data USB
port — **the same port you connect a phone to for wired
CarPlay/Android Auto** — marked with the device/media icon, *not* a charge-only port. On most NTG6 cars
it's in the center console / front armrest:

![MBUX NTG6 center-console USB ports — use the data/media port (device icon on the left), the same one a phone uses for CarPlay](docs/usb-port.jpg)

```sh
DETACH=1 bash ~/mbtk/setup/setup.sh   # forks, self-drives to STATE=READY, never blocks; logs to ~/mbtk_setup.log
bash ~/mbtk/setup/status.sh           # STATE (STARTING…READY|FAILED:<step>) + recent log
```
Once **READY**, a live full-caps root shell is dialing `:4004` — the `utils/` and `mods/` ride it.
`setup.sh` self-drives to READY, hard-timeout-bounded at every step so it never hangs, and minimises the
scarce `:2021` fires automatically (see [Best Practices](#best-practices-read-before-a-live-session)).

Outputs land under `~` on the Pi: artifacts in `~/mbtk_artifacts`, the audit log in `~/mbtk_changelog`,
setup progress in `~/mbtk_setup.log` / `~/mbtk_state`.

### The chain (`setup/`)
`setup.sh` drives the whole chain: USB link (`ncm/`) → `:2021` injection (`gcf/`) → PwnKit escalation
(`pwnkit/`). You don't call these by hand — read [Best Practices](#best-practices-read-before-a-live-session)
before a live session.

## Part 2: Fullscreen CarPlay
This part assumes you already have CarPlay enabled. It does **not** update variant coding (often called
"coding" by sellers — which actually cannot enable fullscreen CarPlay); with root access, changing
variant coding is feasible but out of scope here.

Makes wired CarPlay **fill the 1920×720 panel** instead of the 1280×708 pillarboxed window.
**BuildID-gated** — offsets are valid only for RemoteUI BuildID `54eb50bd…`. On any
other build, the scripts abort on a byte mismatch, so no patch is applied blindly.

Check [RECIPE.md](mods/carplay-fullscreen/RECIPE.md) if the script bails out due to mismatch, which can happen if your HU build is other than FUP4 (`ntg6-fu4-v0.905.x`, "E905"), and adjust accordingly.

### Why two levers
CarPlay geometry has **two independent halves** that must agree on aspect (panel = **8:3**):

| lever | where | what it sets | alone |
|---|---|---|---|
| **A — ini** | `carplay25.ini [Screen] PhysicalWidth 195→288` (keep `PhysicalHeight=108`) | the **stream** iOS renders: 1920×720, aspect **8:3** | **squeezed and boxed** (wide stream crammed into the narrow window) |
| **B — binary** | RemoteUI ELF selector `1280×708 → 1920×720` (2 MOVZ literals) | the **window** on the panel | **window fills the panel** (stream may already be fine — untested without A) |

A+B put window and stream both at **8:3**, so it fills the panel with no squeeze or box. Keep
`PhysicalHeight=108` — changing only the width avoids an ini regen that would wipe the edit.

**Which levers you actually need:** lever **B (the binary patch) is mandatory** — without it the window
stays 1280×708. Lever **A (the ini)** was applied alongside B on the test vehicle and the pair is
confirmed working; whether B *alone* is enough — the stream filling correctly without the ini edit — is
**untested**. If you try B-only, a PR confirming the result is welcome.

The same concept should carry into Android (the patch site differs), but I don't have an Android phone to test — feel free to open a PR if you figure it out.

### Usage (needs `setup.sh` == READY)
```sh
bash ~/mbtk/mods/carplay-fullscreen/fullscreen.sh backup    # pull stock ini + RemoteUI off-device to the Pi (md5-verified) — do this FIRST
bash ~/mbtk/mods/carplay-fullscreen/fullscreen.sh status    # read current state (READ-ONLY)
bash ~/mbtk/mods/carplay-fullscreen/fullscreen.sh ini       # lever A: PhysicalWidth=288 (+ backup, + restart)
bash ~/mbtk/mods/carplay-fullscreen/fullscreen.sh test      # lever B via bind-mount overlay (non-persistent)
#   -> UNPLUG Pi, connect phone/CarLinkit, confirm it fills the screen
#   -> re-plug Pi, setup.sh READY again
bash ~/mbtk/mods/carplay-fullscreen/fullscreen.sh persist   # lever B ON-DISK (permanent across reboot)
#   -> power-cycle + reconnect CarPlay to confirm it survives
bash ~/mbtk/mods/carplay-fullscreen/fullscreen.sh revert    # undo everything (bind + on-disk + ini) -> stock
```

### What each mode does
- **`ini`** — apply lever A: edit `carplay25.ini` on writable `/var` (backed up first), restart RemoteUI. Persistent on its own.
- **`test`** — apply lever B non-persistently via a bind-mount; on-disk `/opt` stays pristine and it reverts on reboot. The safe "prove it first" step.
- **`persist`** — apply lever B on-disk permanently, with auto-rollback if RemoteUI won't start.
- **`revert`** — undo everything (bind + on-disk + ini) back to stock.

### Files
- `fullscreen.sh` — orchestrator; `hu_*.sh` — the HU-side logic per mode.
- `config.sh` — the BuildID-specific constants (offsets, bytes, md5s, paths); sources the shared `setup/config.sh`.

### Safety
- BuildID + original-byte verified before any write; aborts on mismatch, so no patch is applied blindly.
- `test` touches nothing on-disk; `persist` keeps the rw window to a single atomic `mv` and auto-rolls
  back. `RemoteUI.orig` + `carplay25.ini.bak` on HU `/var` are the revert sources (survive reboot).
  No firmware restore exists — `revert` is the recovery path.

## Best Practices (read before a live session)
- **:2021 is a single rate-limited slot, ~4 fires/boot.** `setup.sh` auto-detects and minimises:
  reuse a live channel = **0 fires** (PROBE), WARM ≈ 1, COLD ≈ 3-5. Never fire `:2021` by hand.
- **Never raw-`nc`-probe the root-channel to "check if it's alive."** Catching the redial then closing
  it forces another fragile redial and **hangs** the channel — each recovery costs a `:2021` fire.
  An **idle** root-channel stays up. Use the robust tools (they wait 90s on accept); don't health-check.
- **Never UDC-bounce a freshly cold-booted HU** (hangs the USB-net ~8 min). Cold boot re-whitelists
  naturally. After any HU reset: `ip neigh del` the stale pin, let `arp-recover` relearn — don't bounce.
- **Never echo-push a big binary** over the shell (>~200-600 KB hangs it). `pull.sh`/`hu-run`/`push.sh`
  are safe for files/scripts; there's no large-binary transfer path yet, so don't move big binaries
  over the channel inline — split them, or stage them another way.
- **Any HU reset reboots the bus-powered Pi** (wipes /tmp + whitelist + gadget MAC) → full re-setup.
  Resets are the scarcest currency; treat the budget with respect.
- **HU filesystem:** `/` (ext4 `/dev/mmcblk0p2`) is **RO by mount-option only** (no block-WP, no
  dm-verity). To write `/opt`: `mount -o remount,rw /dev/mmcblk0p2 /` — **device-explicit** (plain `/`
  hits the initramfs rootfs overlay and silently fails). `/var` is writable+NOEXEC, `/tmp` is writable+EXEC.
- **Editing HU files:** backup + `cat NEW > TARGET` (keeps inode/owner/mode/SMACK); **never `sed -i`**.
- **Copying a system binary:** replicate its `security.capability` xattr (`cp` drops it) or it loses
  file-caps and the service is exec-denied — see `utils/hu-lib.sh:hu_replicate_caps`.
- **No firmware restore on this HU** → every change is logged (`utils/record.sh`) and reversible
  (backups on HU `/var`, kept as the revert source).

## Tested environment
Known-good setups. **Add yours via PR** — a row here (vehicle, HU firmware, RemoteUI build, result)
helps others gauge compatibility and tells porters whether the stock CarPlay offsets apply to their
build (if not, see [RECIPE.md](mods/carplay-fullscreen/RECIPE.md)). A handle is fine; no VIN/plate.

| Vehicle | HU / firmware | System version | RemoteUI build | Pi | CarPlay fullscreen |
|---|---|---|---|---|---|
| 2020 GLE | NTG6 / HU6, FUP4 `ntg6-fu4-v0.905.x` | `apilevel/ntg6/081` | `54eb50bd…` (md5 `efd5f66e`) | Pi 4B, Raspbian 11 | Enabled with both carplay25.ini edit and RemoteUI patch. Unclear if the ini change was necessary. |

## Network / safety
- HU `192.168.42.1`, Pi `192.168.42.50`, root-channel `:4004`, GCF inject `:2021`. (`:8081` is firewalled.)
- Power the HU with a battery maintainer, or with the **engine running, ECO start/stop OFF** (alternator
  13.5-14.4 V); never write <12.5 V. If you use a battery maintainer, make sure it provides sufficient
  power — vehicles like the GLE need a decent one (~$500 range), not a cheap 10 A one. If you keep the
  engine on, make sure your workspace is properly ventilated to avoid CO poisoning.
- This is the owner's own vehicle; nothing here modifies another ECU over the bus.

## License & contributing
Copyright (C) 2026 the MBUX-NTG6-Toolkit contributors. Licensed under **GPLv3** — you're free to use,
study, modify, and share it, as long as derivatives stay open under the same license. That copyleft is
deliberate: it keeps the whole chain auditable and verifiable for the next owner too, instead of being
folded back into another closed black box.

This project is meant to be **collectively owned**: there's no CLA and no copyright assignment, so every
contributor keeps copyright on their own work and the project belongs to everyone who builds it.

Contributions are welcome. If you port a mod to another build (see
[RECIPE.md](mods/carplay-fullscreen/RECIPE.md)), add a new mod (wireless CarPlay/Android Auto,
turn-by-turn nav on the cluster, …), or fix something, open a PR — new `mods/` are especially welcome.
