# vivokit

Repository: <https://github.com/degen-era/vivokit>

Local-first tooling for slimming down **vivo Office Kit (vivo办公套件) PC Suite
7.2.1.0-cn** and rebuilding a trimmed installer.

> **Status:** local tooling covers repo bootstrap, audit, unpack/verify, ASAR
> pack/verify/extract, approved slimming, ASAR pruning/repack (with HTML asset
> guard), `ELECTRONASARINTEGRITY` patching, a rebuilt admin NSIS installer that
> restores the vendor `pcsuite_.exe` driver/service install flow and runtime
> state (config.ini / database / registry / vbs), and local self-signed code
> signing for `pcsuite.exe`, embedded uninstaller and installer.
> `work/slim-final` = 459 files, 724.7 MiB (−52.7% vs baseline); signed installer
> = 201.4 MiB, SHA-256 `1e7a7dfe…5cca86`. GUI patches (`slim/gui-patches.json`,
> 46 rules) fix the QR-login dialog hang, force dark theme, restore 版本信息
> with vivokit patch info/link, keep 验证码接力/图片接力 in the device feature
> menu, and hide removed features/options across login, sidebar, home, device
> card, connection menus, album welcome, global banners, account center and
> settings. Install → dark UI → settings → 版本信息 verified in Windows Sandbox.
> Remaining manual items (real phone functional test, Dokan/USB driver uninstall
> decision, optional cert trust) are listed in `docs/installer-rebuild.md`.
>
> This repository is source-only and local-first. It does **not** contain, and
> must never contain, vivo binaries, installers, extracted vendor files or
> rebuilt packages.

## Scope

Retained functionality:

- **Interconnect core** — device connection and file transfer only
  (screen casting, multi-screen collaboration and remote control are removed)
- **Account service** — login, account state and account configuration
- **Album and file management** — gallery browsing, file management and the
  device storage access required by them

Removed / disabled (non-exhaustive, tracked in `slim/manifest.json`):

- Screen casting (`vivoScreen`), multi-screen collaboration
  (`vivoExtScreen`, virtual display/camera helpers)
- Remote control (`vivoControl`, remote service/watch helpers, guide assets)
- Auto-update, promotions, analytics/telemetry, crash upload
- Overseas `-ex` / `-br` assets and unused locales
- `vivoBackup`, SyncService RecordSync / AI summary logic
- `skills`, `phonecall` and other unrelated or AI/transcription modules
- Unneeded driver architectures and redundant helper binaries

Anything whose ownership is ambiguous is audited first, then listed for an
explicit decision before removal.

## Legal / disclaimer

This project is **not affiliated with, endorsed by, or supported by vivo**.
You must supply your own legally obtained installer. Third-party names and
binaries remain the property of their owners; see [LICENSE](LICENSE).

Rebuilt installers produced locally by these scripts are unsigned (or signed
with a self-signed certificate for local testing only). Modifying vendor
executables invalidates the vendor's Authenticode signature.

## Repository layout

```text
docs/                 architecture, audit results, slimming decisions
slim/                 manifest.json + overlays/ + patches/
scripts/              unpack / asar / apply-slim / build-installer tooling
installer/            NSIS installer script and resources (text only)
tests/                synthetic fixtures and unit tests
.github/workflows/    CI for when the repo is published
```

## Local workflow

```powershell
# 1. verify the user-supplied CN installer (read-only, hash pinned in slim/manifest.json)
pwsh -File scripts/verify-installer.ps1

# 2. unpack into ignored work/cn-7.2.1.0 (requires 7-Zip on PATH)
pwsh -File scripts/unpack.ps1

# 3. read-only size audit (optionally write a markdown report)
pwsh -File scripts/audit.ps1 -OutFile docs/audit-7.2.1.0-cn.md

# 4. preview approved/pending slimming rules (no writes)
pwsh -File scripts/apply-slim.ps1

# 5. stage the kept tree into ignored work/build (copies; source untouched)
pwsh -File scripts/apply-slim.ps1 -Apply

# 5b. repack ASAR, prune assets, patch ELECTRONASARINTEGRITY, materialize final tree
node scripts/repack-app.mjs

# 7. build rebuilt per-user installer (requires NSIS 3.x / makensis)
pwsh -File scripts/build-installer.ps1

# 6. ASAR tooling and tests
node scripts/asar.mjs verify <archive.asar>
node --test tests/
```

- `scripts/apply-slim.ps1` only applies `approved` rules; `pending` items are
  listed for an explicit decision. It never mutates the unpacked source; the
  generated `work/build` copy can be replaced only with `-Force`.
- Installer rebuild testing uses **Windows Sandbox** or **Sandboxie-Plus** (or a
  disposable VM) so the vendor installer's services/drivers never touch the
  development host.

All scripts default to read-only preview mode. Deleting or overwriting
anything requires an explicit confirmation switch; partial scan failures abort
instead of being treated as empty.

## Documentation

- [`docs/architecture.md`](docs/architecture.md) — installed layout and component map
- [`docs/audit-7.2.1.0-cn.md`](docs/audit-7.2.1.0-cn.md) — generated size audit
- [`docs/slimming.md`](docs/slimming.md) — approved/pending slimming decisions
- [`docs/gui-patches.md`](docs/gui-patches.md) — login-hang fix and hidden GUI features
- [`docs/installer-rebuild.md`](docs/installer-rebuild.md) — NSIS findings and rebuild plan

## License

All Rights Reserved — see [LICENSE](LICENSE).
