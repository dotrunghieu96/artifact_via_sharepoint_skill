# Security

## Reporting a problem

Report privately through GitHub: **Security > Report a vulnerability** on this repo. Please don't open a public
issue for a security problem.

## What the scripts can do

The skill ships three short scripts in `skills/sharepoint-artifact/`. They:

- read OneDrive's own settings (the Windows registry key `HKCU\Software\SyncEngines\Providers\OneDrive`, or
  OneDrive for Mac's settings and sync database, opened read-only) to map a local folder to its SharePoint
  address, and check whether the file has finished uploading;
- make no network calls, read no credentials or tokens, and never create share links or change permissions;
- write nothing, except moving a page out of a lookalike folder (an accented name typed in a different Unicode
  form) into the real synced folder and removing the empty lookalike.

Nothing runs at install: Claude Code's plugin system only copies the files. Claude runs a script when it
saves a page.

## Checking a release

Each `v*` release carries `SHA256SUMS` and a build-provenance attestation signed by GitHub Actions, which
proves the files were built from this repo's tagged source. Releases are immutable: once published,
neither the assets nor the tag can change.

```
gh attestation verify resolve-url.ps1 --repo dotrunghieu96/artifact_via_sharepoint_skill
sha256sum -c SHA256SUMS
```
