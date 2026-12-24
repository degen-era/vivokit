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

Result of a local `-Apply` run:

- Removed (not copied to `work/build`): **1,053 files, 579.8 MiB (37.8%)**
- Staged output: **1,179 files, 953.6 MiB** (before ASAR/JS/NSIS work)

## Pending decisions (not applied yet)

| Rule | Target | Files | Size | Question / risk |
|---|---|---:|---:|---|
| `pending-vivoCamera` | `vivoCamera/` | 29 | 36.4 MiB | Phone-as-webcam sidecar (`vCamera.exe`, `VivoCastSDK`). Remove unless you use camera sharing. |
| `pending-vivorelay` | `vivorelay/` | 2 | 4.5 MiB | Relay/clipboard helper; confirm no retained feature launches it. |
| `pending-SyncService` | `SyncService/` | 625 | 38.4 MiB | Sync/backup/RecordSync service. Likely unused by retained scope, but must verify startup/file transfer. |
| `pending-updateApk-rest` | `updateApk/` | 3 | 58.4 MiB | `pcsuite.apk` and `connbase.apk` may be pushed to phones for connection; keep or remove? |
| `pending-libs` | `libs/` | 107 | 81.3 MiB | Qt5/ffmpeg/Poco runtime used by removed Qt sidecars; verify `vivoesService`/`vdfs`/remaining helpers do not load it. |
| `pending-drivers-x86` | `drivers/x86` | 15 | 17.8 MiB | Only needed for 32-bit Windows hosts. |
| `pending-vbs` | `vbs/` | 13 | <0.1 MiB | Registry scripts used by vendor installer/uninstaller; revisit with NSIS script. |
| `pending-update-exe` | `update.exe` | 1 | 3.5 MiB | Vendor auto-updater; replaced by rebuilt installer. |
| `pending-pcsuite-underscore` | `pcsuite_.exe` | 1 | 4.4 MiB | Vendor helper; confirm role. |
| `pending-uninst-exe` | `uninst.exe` | 1 | 2.9 MiB | Vendor uninstaller; rebuilt installer provides its own. |

Pending removal total: **796 files, 220.2 MiB**.

## ASAR candidates (pending, require repack phase)

| Path | Size | Reason |
|---|---:|---|
| `dist/electron/static/tinymce` | 38.9 MiB | Notes rich-text editor, out of scope |
| `dist/electron/media/ai-thinking--mp4.mp4` | 9.8 MiB | AI thinking animation |
| `dist/electron/media/*-ex-*`, `extended-screen-*`, `coordination-*` | ~2–3 MiB | Overseas / extended-screen / multi-screen guides |
| `dist/electron/ai-talk` | 0.36 MiB | AI talk assets |
| `dist/electron/app-modules-note.js`, `note-toolbar.js` | 2.3 MiB | Notes chunks |
| `dist/electron/locales` (non zh/en) | ~2.5 MiB | Unused renderer locales |
| packed `node_modules` (`pinyin`, `pdf-lib`, `jspdf`, `vconsole`, …) | up to ~40 MiB | Requires dependency audit and renderer rebuild validation |

Note: many header entries are marked `unpacked: true` in the ASAR index but are not
present on disk (e.g. `electron-dragfile/3rd`, `media-player/3rd`, `vcam/ShareLib`).
They are build leftovers in the index and should be dropped when repacking.

## Next steps

1. Decide the pending items above.
2. Repack `resources/app.asar` with ASAR candidates pruned, update
   `ELECTRONASARINTEGRITY` in `pcsuite.exe`, and smoke test on a clean VM/Sandbox.
3. Rebuild the installer with NSIS (see [`installer-rebuild.md`](installer-rebuild.md)).
