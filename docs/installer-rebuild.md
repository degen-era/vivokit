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
  vendor NSIS header and inspecting `pcsuite_.exe`):
  - `pcsuite_.exe preinstall`
  - `regsvr32 /s drivers\plugins\vivoShellExtensionx64.dll` / `x86.dll`
  - `pcsuite_.exe installDrive` (Dokan, USB driver, Everything, VC redist as present)
  - firewall rules via `netsh` for `vdfsServer`, `pcsuite` (tcp 9199),
    `vivoesService_x64/x86`, `adb`, `adb41`, `vivorelay`
  - `pcsuite_.exe postinstall`
  - `pcsuite_.exe repairService` (registers/starts `vivoesService`)
- `pcsuite_.exe` is retained in the slim tree for this flow; removed-feature
  driver folders (`drivers/x64/vivoControl`, `drivers/plugins/*/camera`) are
  pruned so the helper skips remote-control/camera drivers
- Uninstaller stops/kills app processes, unregisters shell extensions, removes
  firewall rules, unregisters/stops/deletes `vivoesService`, removes shortcuts
  and registry keys, removes `$INSTDIR`, and preserves `%APPDATA%\pcsuite`
- Built artifact (ignored): `work/dist/vivokit-setup-7.2.1.0-slim.exe`
  — 201.1 MiB, SHA-256 `75861e2f7bbde729c94a9bb2f623a6202d0a2bece8ec68bddda30ad11eb132c1`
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
2. Current admin installer (restored flow):
   - Silent install under Sandboxie succeeded: 447 files, 722.4 MiB under
     sandboxed `C:\Program Files\vivokit`; all-users Desktop/Start Menu
     shortcuts and `uninstall-vivokit.exe` present
   - `pcsuite_.exe` was invoked by the script, but **Sandboxie's Chromium
     detection injected `--disable-features=PrintCompositorLPAC` into its
     command line**; `pcsuite_.exe` rejected the extra arg
     (`not support param :--disable-features=PrintCompositorLPAC`), so its
     driver/service sub-actions could not be validated inside Sandboxie
   - Admin NSIS uninstaller exited with code 2 under Sandboxie (self-copy to
     temp + elevation limitation in sandbox); uninstall behavior of this admin
     build is not yet verified in a real environment

## Remaining manual / decision items

- **Real-environment install test**: run the signed admin installer on a
  disposable Windows Sandbox/VM and verify `pcsuite_.exe`
  preinstall/installDrive/postinstall/repairService actually install Dokkan,
  USB driver, `vivoesService`, shell extensions, firewall rules; then verify
  uninstall removes them. Sandboxie intercepts `pcsuite_.exe` args and blocks
  the elevated uninstaller self-copy, so this cannot be automated under
  Sandboxie.
- **Trust self-signed cert** (optional, manual): import
  `work/certs/vivokit-codesign.cer` into CurrentUser Root + Trusted Publishers
  to turn signature status from `UnknownError` to `Valid`.
- **Functional device test**: need a real phone (USB/Wi-Fi) to verify device
  connection, file transfer, album/file management UI flows.
- **Packed `node_modules` pruning**: intentionally untouched until runtime
  dependency audit is done (`pinyin`, `pdf-lib`, `jspdf`, `vconsole`, etc.).
