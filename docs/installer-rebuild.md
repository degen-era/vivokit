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

`installer/vivokit.nsi` + `scripts/build-installer.ps1` build a machine-wide NSIS
3.13 installer from `work/slim-final`:

- Installs to `%PROGRAMFILES64%\vivokit` (`RequestExecutionLevel admin`,
  `SetRegView 64`, all-users shortcuts and HKLM uninstall registration)
- Copies the slimmed tree, writes `uninstall-vivokit.exe`, Start Menu folder,
  desktop shortcut and uninstall registration
- **Restores the original vendor install flow** (recovered by decompressing the
  vendor NSIS header and inspecting `pcsuite_.exe`) and creates the runtime
  state expected by the main process:
  - `%APPDATA%\pcsuite\config.ini` (`[PCSuite]` PCSuiteVer, PcsuitePath, InstPath,
    WsUrl, LanguageTag `zh-CN`, LanguageID `2052`, UpgradeFlag, CoverFlag)
  - `%APPDATA%\pcsuite\database` directory
  - original registry layout in 32-bit view (`HKLM\SOFTWARE\WOW6432Node\pcsuite`):
    InstPath, AppData, AppId `com.vivo.pcsuite`, Version, UpdateCount,
    OsUserName, LanguageID, `StorageDir\path`; plus
    `WOW6432Node\...\Uninstall\pcsuite`
  - copies `vivoShellExtensionx64/x86.dll` to `%PROGRAMDATA%\pcsuite\shellextension` and registers them
  - `pcsuite_.exe preinstall`
  - `pcsuite_.exe installDrive` (Dokan, USB driver, Everything, VC redist as present)
  - firewall rules via `netsh` for `vdfsServer`, `pcsuite` (tcp 9199),
    `vivoesService_x64/x86`, `adb`, `adb41`, `vivorelay`
  - `pcsuite_.exe postinstall`
  - `pcsuite_.exe repairService` (registers/starts `vivoesService`)
- `pcsuite_.exe` and root `vbs/` are retained in the slim tree for this flow;
  removed-feature driver folders (`drivers/x64/vivoControl`,
  `drivers/plugins/*/camera`) are pruned so the helper skips
  remote-control/camera drivers
- Uninstaller kills `pcsuite.exe` and `adb.exe`, unregisters shell extensions,
  removes firewall rules, unregisters/stops/deletes `vivoesService`, stops and
  removes the local `Everything` service (only when its `sc qc` binPath points
  into `$INSTDIR\drivers\x64\Everything`), removes shortcuts/registry keys,
  removes `$INSTDIR`, and preserves `%APPDATA%\pcsuite`
- Built artifact (ignored): `work/dist/vivokit-setup-7.2.1.0-slim.exe`
  — 201.4 MiB, SHA-256 `91928ef86e530ad881df402d85c0c86f15527c457feb04bf3078cb7ca4baf860`
- Signing build log confirms three signatures with the local certificate:
  staged `pcsuite.exe`, embedded uninstaller (via `!uninstfinalize`), and the
  final installer executable. Note: `work/slim-final/pcsuite.exe` itself remains
  the unsigned repack output; the installer packages the signed copy from
  `work/nsis-stage/`.

### Self-signed code signing (implemented)

- `scripts/setup-signing-cert.ps1` creates/reuses a local self-signed code
  signing certificate in `Cert:\CurrentUser\My`:
  `CN=vivokit local self-signed`, RSA 3072 / SHA-256, 3 years
- Public cert exported to ignored `work/certs/vivokit-codesign.cer`; thumbprint
  saved to `work/certs/thumbprint.txt`
- `scripts/sign-file.ps1` signs with `Set-AuthenticodeSignature` (SHA-256),
  using .NET `X509Store` so it works from NSIS `!uninstfinalize` as well
- `build-installer.ps1` signs: staged `pcsuite.exe`, embedded uninstaller via
  NSIS `!uninstfinalize` (invoked with `pwsh`), and the final installer executable
- Verified after build:
  - installer signature: `UnknownError` with signer
    `CN=vivokit local self-signed`, thumbprint
    `1060397505C08F7EE805906F4D039C0929AE2AB4`
  - staged `pcsuite.exe`: same signer/thumbprint
  - build log: embedded uninstaller temp file also signed with the same signer
- Signature status is `UnknownError` (self-signed root not trusted). To make it
  `Valid` locally, manually import `work/certs/vivokit-codesign.cer` into
  CurrentUser `Trusted Root Certification Authorities` and `Trusted Publishers`.

### Verification evidence (Sandboxie-Plus `DefaultBox`, unattended)

1. Earlier per-user installer round trip (before admin/restore change):
   - Silent install: 451 files, 724.3 MiB; desktop/Start Menu shortcuts and
     uninstaller present
   - Installed app launch: 4 `pcsuite` processes, all `Responding=True`;
     `AppData\Roaming\pcsuite\config.json` + `Crashpad` created
   - Silent uninstall: installed dir and shortcuts removed, no leftover
     processes, `AppData\Roaming\pcsuite\config.json` preserved
2. Current installer — automated **Windows Sandbox** test (mapped folder +
   `LogonCommand`, real admin, real WMI/registry):
   - Silent install exit 0: 461 files under `C:\Program Files\vivokit`;
     `config.ini` updated with Hardware/OS, database dir created;
     `HKLM\SOFTWARE\WOW6432Node\pcsuite` populated; `vivoesService`,
     `Everything`, `dokan2` running; shell extensions under
     `C:\ProgramData\pcsuite\shellextension`; shortcuts present
   - App launch: 4-5 `pcsuite` processes, `Responding=True`, window title
     `vivo办公套件`; `PrintWindow` capture shows the welcome UI
     (`Office Kit / vivo办公套件 / 由此开启`), main log shows DB connections and
     module init success; no renderer/JS errors
   - Silent uninstall exit 0: `C:\Program Files\vivokit` removed (no leftover
     files after killing `adb.exe`), desktop/Start Menu shortcuts removed,
     `C:\ProgramData\pcsuite\shellextension` removed, `vivoesService` and
     `Everything` services removed/stopped as expected, `config.ini` preserved,
     `processes-after` empty. `dokan2` driver remains installed/running
     (installer does not uninstall the driver package).
   - Earlier white-screen root causes found & fixed: missing `config.ini`,
     missing `database` directory, missing `HKLM\SOFTWARE\WOW6432Node\pcsuite`
     layout, removed runtime `vbs/`, and pruning `app-modules-note.js` which
     `index.html` loads directly (now guarded by HTML asset check).

## Remaining manual / decision items

- **Functional device test**: need a real phone (USB/Wi-Fi) to verify device
  connection, file transfer, album/file management UI flows.
- **Driver uninstall on uninstall (decision)**: `dokan2` (and USB driver) remain
  installed after uninstall, matching a typical "leave drivers" behavior; decide
  whether the uninstaller should also remove Dokan/USB drivers.
- **Trust self-signed cert** (optional, manual): import
  `work/certs/vivokit-codesign.cer` into CurrentUser Root + Trusted Publishers
  to turn signature status from `UnknownError` to `Valid`.
- **Packed `node_modules` pruning**: intentionally untouched until runtime
  dependency audit is done (`pinyin`, `pdf-lib`, `jspdf`, `vconsole`, etc.).
- Known non-fatal log noise after slimming: main process attempts to launch
  removed `vivoScreen\vivoPreDetector.exe` and reconnect to removed
  SyncService WS port `9996`; app UI still loads.
