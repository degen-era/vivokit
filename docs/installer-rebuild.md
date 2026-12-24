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

## Smoke test status

- **Launch check passed under Sandboxie-Plus 5.74.1 (`DefaultBox`)**:

  ```powershell
  & 'C:\Program Files\Sandboxie-Plus\Start.exe' /box:DefaultBox 'C:\dev\vivokit\work\slim-final\pcsuite.exe'
  ```

  - After 15 seconds, 4 `pcsuite` processes were running and `Responding=True`
    (Electron main + helpers); no missing-file or ASAR integrity failure.
  - Sandboxed app state was created under
    `C:\Sandbox\admin\DefaultBox\user\current\AppData\Roaming\pcsuite`
    (`config.json`, `log\...`); process was then terminated.
  - The earlier launch failure was only an invalid parameter: the non-existent
    box name `/box:VivoKitTest`; use an existing box such as `DefaultBox`.
- Not yet verified: device connection / file transfer / album functional flow,
  and actual driver or service installation (those belong to the NSIS rebuild
  phase).
