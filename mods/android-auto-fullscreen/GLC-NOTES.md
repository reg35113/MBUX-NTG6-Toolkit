# Android Auto fullscreen on 2020 GLC (X253) NTG6/HU6 — notes

Date: 2027-01-01. Car: 2020 Mercedes GLC 300 4MATIC, MBUX NTG6/HU6 High (`549`), 10.25" touchscreen (`859`), `apilevel/ntg6/081`. Panel: `1920×720`, `DisplayType` enum `1`. Phone: Pixel (wired Android Auto).

`RemoteUI` binary: stock md5 `efd5f66e5bafeb7ea4584ec49bf74769`, BuildID `54eb50bdcd49c540acad2bd6c82ed3408bfbd548`. All offsets below are file offsets (= virtual addresses) in that binary. ARM64 `MOVZ` imm16 patches.

## Result: native 1920×720 fullscreen, square pixels, full-width 1:1 touch, persisted, power-cycle verified

Android Auto negotiates **native `1920×1080` (`VideoCodecResolutionType = 3`) cropped vertically via `verticalMargin=360`** (`1080 - 360 = 720`, `pixelAspectRatio=1.0`) instead of stretching an anamorphic `1280×720` frame. Both `libconn_aap.so` and `libconn_aap_video_ntg6.so` already implement `[ScreenInfo1080]` cropping and Cinemo EGLStream sizing natively; only `RemoteUI` and `aap39.ini` (`aap36.ini`) need changes.

### 1. `RemoteUI` binary patches (4 × 4-byte patches)

| Hex offset | Decimal offset | Original (`asm`) | Patched (`asm`) | Purpose |
| --- | --- | --- | --- | --- |
| `0x47a3a8` | `4694952` | `03 a0 80 52` (`mov w3, #1280`) | `03 f0 80 52` (`mov w3, #1920`) | `VideoResolution720P::generateStreamConfigurationImpl` enum-1 width → `1920` (height at `0x47a3ac` already `720`) |
| `0x455e78` | `4546168` | `40 00 80 52` (`mov w0, #2`) | `20 00 80 52` (`mov w0, #1`) | `CVideoResolutionManager` (`0x455e40`): map `1920×1080` (enum `2`, unregistered) → `CVideoResolution720P` (enum `1`) |
| `0x474518` | `4670744` | `01 a0 80 52` (`mov w1, #1280`) | `01 f0 80 52` (`mov w1, #1920`) | `android::CConfigModifier::setDisplayConfiguration` enum-1 `DisplayInfo.displayWidth` → `1920` |
| `0x474528` | `4670760` | `01 a0 80 52` (`mov w1, #1280`) | `01 f0 80 52` (`mov w1, #1920`) | `android::CConfigModifier::setDisplayConfiguration` enum-1 `TouchScreenInfo.tsWidth` → `1920` |

*(Do **not** patch `0x474574` / `4670836` `[ScreenInfo720]` width — leave `ScreenInfo720` at `1280×720` as a clean 720p fallback.)*

### 2. `/var/opt/remoteui/configuration/AndroidAuto/aap39.ini` (and `aap36.ini`)

Ensure `[TouchScreenInfo]` has `tsWidth=1920` (`tsHeight=720`), `[DisplayInfo]` has `displayWidth=1920` (`displayHeight=720`), and append `[ScreenInfo1080]`:

```ini
[ScreenInfo1080]
screenWidth=1920
screenHeight=720
stopClipping=false
fpsMax=60
density=240
actualDensity=200
decoderAdditionalDepth=0
pixelAspectRatio=1.0
horizontalMargin=0
verticalMargin=360
```

*(On the phone, ensure Android Auto → Developer settings → Video resolution allows negotiation / up to 1080p rather than forcing 720p.)*

### 3. Persisted binary checksums

- Stock `RemoteUI`: `efd5f66e5bafeb7ea4584ec49bf74769` (backed up at `/var/opt/swmp/mbtk/fs/RemoteUI.orig` on HU and `~/mbtk_artifacts/backup/RemoteUI` on Pi)
- CarPlay fullscreen only (`0x461b94`): `95ef4a4d58ec520259fc29b82fc08f46`
- CarPlay + Android Auto fullscreen (`0x461b94` + 4 AA offsets above): `ab494ae7439dd601b4bccc04bc29bb89`

### 4. Verified behavior

- Native `1920×720` square-pixel video (no anamorphic stretch, no top/bottom clipping).
- Accurate 1:1 full-width touch across left, center, and far-right 1/3 (Coolwalk app drawer opens on the left side, standard on widescreen AA).
- MBUX Home / 360° camera round-trip and Pixel unplug/replug reconnect cleanly (`CConfigModifier` preserves `[ScreenInfo1080]`).
- Persisted atomically to `/opt/remoteui/bin/RemoteUI`, rootfs cleanly remounted `ro`, `remoteui.service` active.
- **Cold power-cycle verified:** both Android Auto (native `1920×720` + full-width touch, `[ScreenInfo1080]` preserved in `aap39.ini`/`aap36.ini`) and CarPlay fullscreen survive a full car/HU power cycle.

## Root-cause findings (why anamorphic 1280×720 broke right-side touch)

Disassembly of `RemoteUI`, `libconn_aap.so` (`md5 19229dd0b6ad08a47967ac32f162af85`), `libconn_aap_video_ntg6.so` (`md5 e1d0ffeaac7368cf0d5fc4f5ff29e120`), and `libconn_carplay_video_cinemo_EGL.so` (`md5 cd81efc44b03b565e4070f3771f6ed81`) established:

1. **No touch clipping or scaling in `RemoteUI` or `libconn_aap.so`:**
   - `RemoteUI` (`CLoopbackService::processTouchScreenRawInputAction` `0x4974f4` → `android::CDeviceHandler::handleTouchScreenEvent` `0x44c474`) applies `CTouchScreenOffset` `(0, 0)` (`0x47a490`) and forwards raw `(posX, posY)` directly to `CAapManager::reportTouch`.
   - `libconn_aap.so` (`CAapManager::reportTouch` `0x16a7b4` → `InputSource::reportTouch` `0xbf104` → `InputSource::populateTouchEvent` `0xbe708`) copies raw `(x, y)` directly into the protobuf `TouchEvent` and sends `tsWidth`/`tsHeight` unmodified in `InputSource::addDiscoveryInfo` (`0xbe57c`). No HU-side `posX * 2/3` scaling hack is needed.
2. **Cinemo EGLStream surface width mismatch caused the right-1/3 dead zone:**
   - CarPlay (`libconn_carplay_video_cinemo_EGL.so` at `0x3b80`) passes `fetchUrl(..., 1920, 720)` to Cinemo.
   - Android Auto (`libconn_aap_video_ntg6.so`, `CGalVideoPlayerImpl::configVideoArea` at `0x6ef4..0x7090`) passes `fetchUrl(..., width - horizontalMargin, height - verticalMargin)` to Cinemo.
   - With anamorphic `[ScreenInfo720]` (`1280×720`, `pixelAspectRatio=1.5`), Cinemo's EGLStream buffer stayed `1280×720` even when `RemoteUI` sent `StreamConfiguration(1920×720)` and `aap39.ini` set `tsWidth=1920`. MBUX HMI consequently dropped `TOUCH_DOWN` (`action=0`) outside `0..1280` (DLT confirmed zero `action=0` events >`1124` when tapping the right 1/3, while grabbed `action=2` drags started `<1280` reached `1684`–`1798`).
3. **Why `[ScreenInfo1080]` fixes both video and touch cleanly:**
   - `CAapManagerCore::parseAppConfig` (`0x15e954..0x15ee5c`) natively parses `[ScreenInfo]`, `[ScreenInfo720]`, and `[ScreenInfo1080]`.
   - `CGalVideoSink::addSupportedConfigurations` (`0x1773d0..0x177710`) pushes `1920×1080` (`VideoCodecResolutionType=3`, validated by `VideoCodecResolutionType_IsValid` at `0xea4d8`) to the front of the list with `horizontalMargin=0`, `verticalMargin=360`, `pixelAspectRatio=1.0`.
   - `CGalVideoPlayerImpl::configVideoArea` (`0x6f7c..0x7090`) crops `top=180..bottom=900` (`720px`) and calls `fetchUrl(..., 1920, 720)` — producing the exact same `1920×720` EGLStream surface as CarPlay.
   - `CGalVideoSinkCallbacks::sourceVideoConfigCallback` (`0x176df8..0x176e0c`) notifies `RemoteUI` with `(1920, 1080)`; patching `0x455e78` (`mov w0, #2` → `mov w0, #1`) routes it to `CVideoResolution720P` instead of failing lookup.

## Corrections to earlier notes

- Earlier startup failures blamed on `0x474518` (`DisplayInfo`) and `0x474574` (`ScreenInfo720`) were caused by a `+0x2880` (`+10,368`-byte) hex-to-decimal typo (`4681112`/`4681128`/`4681204` hit unrelated code at `0x476d98`/`0x476da8`/`0x476df4` instead of `4670744`/`4670760`/`4670836`). With the corrected decimal offsets, `0x474518` and `0x474528` boot and write `displayWidth=1920` / `tsWidth=1920` cleanly.
- Earlier hypothesis of HU-side `posX * 2/3` scaling was disproved and is unnecessary once native `1920×720` (`[ScreenInfo1080]`) is used.
