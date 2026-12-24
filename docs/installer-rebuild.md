# Installer rebuild notes (3B)

Status: **not implemented yet** — this file records findings and the intended
approach. No vendor binaries are stored in the repository.

## Findings

- The vendor setup is an **NSIS** executable (strings: `NullsoftInst`,
  `NSIS_Error`, `verifying installer`, `verifying installer: %d%%`).
- Layout: PE/NSIS stub (~101 KB) → embedded 7z LZMA2 archive → ~440 KB
  high-entropy NSIS data block → Authenticode table (10,560 bytes).
- `7z l` lists the payload as a 7z archive with 2,527 entries; the tail block
  is not plain 7z and appears encrypted/compressed.
- The extracted payload has no NSIS script source. Installation behaviour
  (registry keys, services, drivers, shortcuts, scheduled tasks) must be
  recovered by a combination of static inspection and a traced install.

## Local test environment

Available on this machine: **Windows Sandbox** and **Sandboxie-Plus**.
Use them (or a disposable VM) to run the vendor installer and observe:

- files created/modified outside the install directory
- registry keys (HKCU/HKLM), services, drivers, firewall rules, scheduled tasks
- shortcuts, startup entries, uninstall registration
- which services/processes the retained features actually start (to resolve the
  pending `SyncService`, `vivorelay`, `libs`, `vivoCamera` questions)

Do not run the vendor installer directly on the development host.

## Intended rebuild

1. Recover the install action list; record it as text in `installer/`.
2. Write a new NSIS 3.x script that:
   - installs only the slimmed file set produced by `scripts/apply-slim.ps1`
     (plus ASAR repack phase)
   - registers only the services/drivers needed by retained features
     (`vivoesService`, `vdfs`/Dokan, ADB/device drivers as required)
   - does not register `vivoControl` services, updater, telemetry or vendor
     uninstall remnants
   - creates its own uninstaller
3. `scripts/build-installer.ps1` takes the user-supplied CN installer, verifies
   its hash, extracts into `work/`, applies the slim manifest, repacks the ASAR,
   patches the ASAR integrity hash in `pcsuite.exe`, and compiles the new NSIS
   installer from `installer/`.
4. Signing: output is unsigned by default; a local self-signed certificate may
   be used for testing only. Never reuse the vendor signature.

## ASAR integrity

`pcsuite.exe` contains an `ELECTRONASARINTEGRITY` resource for
`resources\app.asar`. The stored value is the SHA-256 of the **raw ASAR JSON
header buffer** (`jsonLength` bytes starting at file offset 16), not the SHA-256
of the whole archive. Verified against the original CN build:
`sha256(header JSON) = 8f1e87f5d61887562396368d05952933baaa236fd9e1d45842de38a02f67f194`.

`scripts/repack-app.mjs` recomputes the header hash after repacking, replaces
the 64-hex-character value in `pcsuite.exe` (same length, 1 occurrence; hash
became `0eb42cf0…`), and copies the result to `work/repacked/` / `work/slim-final/`.
The modified exe reports `HashMismatch` for its Authenticode signature.

`vivoControl` is removed entirely, so its ASAR/integrity no longer matters.

## Rebuilt installer (implemented)

`installer/vivokit.nsi` + `scripts/build-installer.ps1` build a per-user NSIS 3.13
installer from `work/slim-final`:

- Installs to `%LOCALAPPDATA%\Programs\vivokit` (`RequestExecutionLevel user`)
- Copies the slimmed tree, writes `uninstall-vivokit.exe`, Start Menu folder,
  desktop shortcut and HKCU uninstall registration
- Uninstaller removes installed files/shortcuts/registry keys and preserves
  `%APPDATA%\pcsuite` user data
- Built artifact (ignored): `work/dist/vivokit-setup-7.2.1.0-slim.exe`
  — 201.0 MiB, SHA-256 `c692532b6f3c2ffaa0c95fcb89b07b145d31d944bf17eea88dc5712d3b314635`

### Verification evidence (Sandboxie-Plus `DefaultBox`, unattended)

1. Silent install: `Start.exe /box:DefaultBox /wait ...vivokit-setup-7.2.1.0-slim.exe /S`
   (`Start.exe /wait` returns early; polled until installer exited)
   - Installed `451 files, 724.3 MiB` (450 payload + `uninstall-vivokit.exe`)
   - Desktop `vivokit.lnk`, Start Menu `vivokit` folder and uninstaller present
2. Launch installed app: `Start.exe /box:DefaultBox C:\Users\admin\AppData\Local\Programs\vivokit\pcsuite.exe`
   - After 15s: 4 `pcsuite` processes, all `Responding=True`
   - Sandboxed `AppData\Roaming\pcsuite\config.json` and `Crashpad` created
3. Silent uninstall: `Start.exe /box:DefaultBox C:\Users\admin\AppData\Local\Programs\vivokit\uninstall-vivokit.exe /S`
   - Installed directory removed; desktop/Start Menu shortcuts removed
   - No leftover uninstaller/app processes
   - `AppData\Roaming\pcsuite\config.json` preserved as designed

## Remaining manual / decision items

- **Drivers & services**: the rebuilt installer only copies files. It does not
  register `vivoesService`, `vdfs`/Dokan, USB drivers or shell extensions.
  Decision needed: recover original NSIS driver actions, or let users run
  `drivers\x64\install.exe` / installer-time optional step manually. Device
  connection/file transfer could not be validated without these.
- **Functional device test**: need a real phone (USB/Wi-Fi) to verify device
  connection, file transfer, album/file management UI flows; sandbox launch only
  proves the app starts with the repacked ASAR.
- **Packed `node_modules` pruning**: intentionally untouched until runtime
  dependency audit is done (`pinyin`, `pdf-lib`, `jspdf`, `vconsole`, etc.).
- **Authenticode signing**: rebuilt `pcsuite.exe`/installer are unsigned or
  local-self-signed only; SmartScreen warnings are expected.
