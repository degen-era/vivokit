# Slimming decisions (CN 7.2.1.0)

Source baseline: `pcsuite_setup_v7.2.1.0-cn_1797241034510.exe` (476,573,080 bytes,
SHA-256 `cacf7c31…3432f62`). Unpacked tree: 2,232 files, 1,533.4 MiB.

The machine-readable source of truth is [`slim/manifest.json`](../slim/manifest.json).
`scripts/apply-slim.ps1` only applies rules with `status: "approved"`; `pending`
rules are shown in the preview and require an explicit decision.

## Retained scope

- Interconnect: device connection and file transfer only (no casting, multi-screen, remote control)
- Account service
- Album and file management

## Approved and applied by `apply-slim.ps1`

| Rule | Target | Files | Size | Reason |
|---|---|---:|---:|---|
| `remove-vivoControl` | `vivoControl/` | 919 | 354.7 MiB | Remote control component |
| `remove-vivoExtScreen` | `vivoExtScreen/` | 27 | 55.6 MiB | Extended screen / multi-screen |
| `remove-vivoScreen` | `vivoScreen/` | 34 | 32.2 MiB | Screen casting |
| `remove-phonecall` | `phonecall/` | 2 | 2.6 MiB | Phone call |
| `remove-skills` | `skills/` | 3 | <0.1 MiB | AI notes skill |
| `remove-overseas-apk` | `updateApk/pcsuite-oversea.apk` | 1 | 27.5 MiB | Overseas APK |
| `trim-driver-arch*` | `drivers/arm`, `drivers/arm64` | 10 | 2.0 MiB | Non-Windows-host drivers |
| `trim-pdb-symbols` | `resources/app.asar.unpacked/**/*.pdb` | 6 | 80.0 MiB | Debug symbols |
| `trim-root-locales` | `locales/` keep `zh-CN`, `zh-TW`, `en-US`, `en-GB` | 51 | 25.1 MiB | Unused Chromium locales |
| `remove-vivoCamera` | `vivoCamera/` | 29 | 36.4 MiB | Phone camera sharing / virtual camera sidecar |
| `remove-SyncService` | `SyncService/` | 625 | 38.4 MiB | Data sync / backup / RecordSync service |
| `trim-libs-runtime` | `libs/` keep 44 runtime DLLs needed by retained `vdfsPlugin`/`vivorelay`/`vivoesService` | 63 | 66.3 MiB | PE import closure: drop unused Qt5/ffmpeg/opengl/Poco DLLs; ~11.9 MiB kept |
| `remove-drivers-x86` | `drivers/x86` | 15 | 17.8 MiB | 32-bit host drivers |
| `remove-vbs` | `vbs/` | 13 | <0.1 MiB | Vendor registry helper scripts |
| `remove-driver-vivoControl` | `drivers/x64/vivoControl` | 3 | 0.2 MiB | Remote-control virtual display driver |
| `remove-driver-camera-x64` | `drivers/plugins/x64/camera` | 1 | 3.3 MiB | Virtual camera filter (removed vivoCamera) |
| `remove-driver-camera-x86` | `drivers/plugins/win32/camera` | 1 | 2.7 MiB | Virtual camera filter (removed vivoCamera) |

Result of the local `-Apply -Force` run:

- Removed (not copied to `work/build`): **1,786 files, 751.4 MiB (49.0%)**
- Staged output: **459 files, 782.0 MiB** (before ASAR pruning; 724.7 MiB after ASAR prune)
- Remaining top-level entries in `work/build`: `adb`, `adb_41`, `drivers` (x64/usb_driver/plugins), `libs` (44 runtime DLLs), `locales`, `resources`, `updateApk`, `vbs`, `vdfs`, `vivoesService`, `vivorelay` + root runtime files

## Explicitly retained by user decision

| Rule | Target | Files | Size | Reason |
|---|---|---:|---:|---|
| `keep-vivorelay` | `vivorelay/` | 2 | 4.5 MiB | Relay/clipboard helper kept |
| `keep-updateApk-rest` | `updateApk/` (after removing `pcsuite-oversea.apk`) | 2 | 30.9 MiB | Phone companion APKs (`pcsuite.apk`, `connbase.apk`) kept |
| `keep-pcsuite-helper` | `pcsuite_.exe` | 1 | 4.4 MiB | Needed by restored vendor install flow (`preinstall` / `installDrive` / `postinstall` / `repairService`) |
| `keep-vbs` | `vbs/` | 13 | <0.1 MiB | Needed at runtime (`setExternalVBSLocation(<exe>/../vbs)`, cscript registry helpers) |

No `pending` slimming decisions remain outside the ASAR candidates below.

## ASAR pruning (applied by `scripts/repack-app.mjs`)

`work/build/resources/app.asar` + its `.unpacked` directory were rebuilt into
`work/repacked/` (and materialized as `work/slim-final/`):

- Pruned: **453 files, 55.9 MiB**
  - `dist/electron/static/tinymce` (notes editor): 354 files, 38.9 MiB
  - `dist/electron/media/ai-thinking--mp4.mp4`: 9.8 MiB
  - `dist/electron/media/*-ex-*`: 4 files, 3.1 MiB
  - `dist/electron/media/*coordination*`: 11 files, 0.5 MiB
  - `dist/electron/media/extended-screen-*`: 4 files, 0.2 MiB
  - `dist/electron/ai-talk`: 3 files, 0.4 MiB
  - `dist/electron/locales`: dropped 76 locale dirs; kept `en_GB`, `en_US`, `zh_CN`, `zh_HK`, `zh_TW`
- **Kept `app-modules-note.js` and `note-toolbar.js`**: `index.html` directly
  loads `app-modules-note.js`; removing it caused the welcome page to hang white.
  `repack-app.mjs` now guards every HTML `src`/`href` asset before packing.
- Dropped stale index entries: declared unpacked entries 5,595 → only the 268
  actual unpacked files were kept; header entries 28,939 → 23,159.
- Repacked ASAR: 420,749,082 → 360,644,767 bytes; `asar.mjs verify` passes
  (22,891 packed + 268 unpacked, 0 failed).
- `pcsuite.exe` `ELECTRONASARINTEGRITY` patched: SHA-256 over the raw ASAR JSON
  header changed from `8f1e87f5…` to `563ee748…` (1 occurrence). The exe is
  naturally unsigned afterwards (`HashMismatch`).
- `work/slim-final/`: **459 files, 724.7 MiB** (from 1,533.4 MiB baseline;
  −52.7%). `node_modules` inside the ASAR is intentionally untouched pending
  a runtime dependency audit.

## Next steps

1. Smoke-test `work/slim-final/pcsuite.exe` in Windows Sandbox / a disposable VM
   (confirm Electron accepts the repacked ASAR and retained features start).
2. Rebuild the installer with NSIS (see [`installer-rebuild.md`](installer-rebuild.md)).
