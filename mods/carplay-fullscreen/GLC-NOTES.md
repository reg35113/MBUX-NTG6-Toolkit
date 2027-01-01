# CarPlay fullscreen on 2020 GLC (X253) NTG6/HU6 — notes

Date: 2027-01-01. Car: 2020 Mercedes GLC 300 4MATIC, MBUX NTG6/HU6 High, 10.25" touchscreen, apilevel/ntg6/081. Panel 1920x720, DisplayType enum 1 (GLE 12.3" author car is enum 2).

RemoteUI stock md5 `efd5f66e5bafeb7ea4584ec49bf74769` (same as GLE). File offsets = virtual addresses.

## Result: fullscreen, correct aspect, touch full width, persisted, power-cycle verified

1. Binary patch: CarPlay stream/window switch at 0x461b5c, enum-1 width at `0x461b94` (decimal 4594580), `mov w1,#1280` (`01a08052`) -> `mov w1,#1920` (`01f08052`). Height at `0x461b9c` already 720 (`015a8052`, unchanged). Patched md5 `95ef4a4d58ec520259fc29b82fc08f46`.
2. Ini `/var/opt/remoteui/configuration/CarPlay/carplay25.ini`:
   - `PhysicalWidth=162.53` -> `243.73` (PhysicalHeight 91.4 unchanged; 91.4 * 1920/720 = 243.73)
   - `Width=1280` -> `1920` (Height 720 unchanged) — this fixes touch mapping to full width.
3. Persisted on-disk, survived car power cycle, CarPlay works 100%.

## Lessons

- Enum-2 (GLE) patch alone on GLC: no effect. Enum-2 + ini PhysicalWidth: squeezed image in same window.
- Enum-1 patch alone: fills panel, stretched, touch left only.
- + PhysicalWidth: fullscreen proper aspect, touch still left.
- + Width=1920: touch full width. Done.
- Stock panel ini values differ per model: GLC 162.53x91.4, GLE 195x108. Formula PhysicalWidth = PhysicalHeight * panel_width/panel_height.
