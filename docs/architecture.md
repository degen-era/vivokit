# Architecture notes: vivo Office Kit PC Suite 7.2.1.0-cn

Observed from the locally unpacked CN installer (no vendor binaries in this repo).

## Outer installer

- PE executable built with **NSIS** (`NullsoftInst`, `NSIS_Error`, `verifying installer` strings).
- Contains an embedded 7z (LZMA2) archive at overlay offset `0x18E00` (101,888).
- After the 7z payload is a ~440 KB high-entropy NSIS data block (likely encrypted/compressed installer script), followed by the Authenticode certificate table.
- Validly signed by vivo; any rebuilt installer must be considered a new, unsigned (or locally self-signed) product.

## Installed layout

| Component | Approx. size | Role | Retained? |
|---|---:|---|---|
| `pcsuite.exe` + root Electron runtime | ~200 MiB | Main Electron UI (webpack bundles in `resources/app.asar`) | yes |
| `resources/app.asar` | 401 MiB | Main renderer/main process, assets, bundled node modules | yes (slim inside) |
| `resources/app.asar.unpacked` | 160 MiB | Native addons + runtime DLLs + 80 MiB PDB symbols | yes (drop PDBs) |
| `vivoesService` | 30 MiB | Connection/MTP service (`VivoMtpUtil`, Poco, OpenSSL) | yes (interconnect core) |
| `vdfs` | 3 MiB | Dokan-based virtual file system for device files | yes (file management) |
| `adb`, `adb_41` | 8 MiB | ADB binaries for device connection | yes (pending duplicate audit) |
| `drivers` | 55 MiB | Windows drivers for device connection (x64/x86/usb/plugins/arm/arm64) | trim ARM; x86 pending |
| `libs` | 81 MiB | Qt5/ffmpeg/Poco runtime used by native sidecars | pending dependency check |
| `locales` | 26 MiB | Chromium UI locales (55 files) | keep zh-CN/zh-TW/en-US/en-GB |
| `vivoControl` | 355 MiB | Remote control (own Electron app + remote service/watch) | **removed** |
| `vivoExtScreen` | 56 MiB | Extended screen / multi-screen collaboration | **removed** |
| `vivoScreen` | 32 MiB | Screen casting / mirroring | **removed** |
| `vivoCamera` | 36 MiB | Phone camera sharing / virtual camera sidecar | pending confirmation |
| `phonecall` | 3 MiB | Phone call module | **removed** |
| `skills` | <1 MiB | AI notes skill | **removed** |
| `SyncService` | 38 MiB | Data sync/backup/RecordSync service (+ `vivoBackup.exe`) | pending confirmation |
| `vivorelay` | 4.5 MiB | Relay/clipboard helper | pending confirmation |
| `updateApk` | 58 MiB | Phone companion APKs (`pcsuite.apk`, `connbase.apk`, `pcsuite-oversea.apk`) | overseas APK removed; rest pending |
| `vbs` | <1 MiB | Registry helper scripts for vendor installer/uninstaller | pending (NSIS rewrite) |
| `update.exe`, `pcsuite_.exe`, `uninst.exe` | 11 MiB | Vendor updater/helper/uninstaller | pending (NSIS rewrite) |

## Main app (`resources/app.asar`)

- Webpack production bundles under `dist/electron/`:
  - `main.js` (4.7 MiB) — Electron main process, process manager, config
  - `renderer.js`, `child-window.js`, `module-share-preview.js`, `camera-preview~notice-prompt.js`, `app-modules.js`, `app-connection.js`, etc. — feature chunks
  - `static/tinymce` (39 MiB) — rich-text editor for notes (out of scope)
  - `media` (15 MiB) — guide videos including AI-thinking, extended-screen, coordination, `-ex` variants
- Build switch: `resources/build-config.json` and `dist/electron/build-config.json` (`IS_EXPORT`, `CHANNEL_CODE`).
- Packed ASAR is 401 MiB; integrity metadata is SHA-256 whole-file + 4 MiB block hashes (optional in `vivoControl` asar, present for all files in root asar).
- `pcsuite.exe` embeds `ELECTRONASARINTEGRITY` for `resources\app.asar`; the
  value is the SHA-256 of the raw ASAR JSON header. After repacking the asar
  this value must be updated (and the exe re-signed or left unsigned) before
  the app will accept the archive.

## CN vs EX 7.2.2.0 (context for slimming)

- EX build removes `vivoBackup.exe` and RecordSync/AI summary code from `SyncService`.
- EX `vivoControl` switches to `v_remote_service`/`v_remote_watch`, `-ex` guide assets, `pc.vivoglobal.com`, and adds global domain bootstrap.
- All of `vivoControl` is removed by this project's scope, so those differences are irrelevant to the trimmed build.
