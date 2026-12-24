# vivokit

Local-first tooling for slimming down **vivo Office Kit (vivo办公套件) PC Suite
7.2.1.0-cn** and rebuilding a trimmed installer.

> **Status:** work in progress. This repository is source-only and local-first.
> It does **not** contain, and must never contain, vivo binaries, installers,
> extracted vendor files or rebuilt packages.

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

1. Put the original `pcsuite_setup_v7.2.1.0-cn_*.exe` in the repository root
   (or pass its path) and verify it with `scripts/verify-installer.ps1`.
2. Unpack into the ignored `work/` directory with `scripts/unpack.ps1`.
3. Run the audit / preview slimming plan (`scripts/apply-slim.ps1`, dry run by
   default). Real deletion requires an explicit confirmation flag.
4. Build a trimmed installer locally with `scripts/build-installer.ps1`.

All scripts default to read-only preview mode. Deleting or overwriting
anything requires an explicit confirmation switch; partial scan failures abort
instead of being treated as empty.

## License

All Rights Reserved — see [LICENSE](LICENSE).
