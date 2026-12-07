# Installs the sharepoint-artifact skill for Claude Code (Windows + OneDrive for Business)
$ErrorActionPreference = 'Stop'
if (-not $env:OneDriveCommercial) { throw 'OneDriveCommercial is empty: sign in to OneDrive with your work account first.' }
$dir = Join-Path $env:USERPROFILE '.claude\skills\sharepoint-artifact'
New-Item -ItemType Directory -Force $dir | Out-Null
$utf8 = New-Object System.Text.UTF8Encoding $false

$skill = @'
---
name: sharepoint-artifact
description: Make an HTML page/artifact (report, dashboard, explainer, mockup, tool, test page...) designed to claude.ai artifact standards, but hosted on the user's SharePoint/OneDrive for Business by writing it into a locally synced folder instead of publishing to claude.ai; then give the web URL so the user can open it and share it within their Microsoft org. Use when the user asks for a page, artifact or shareable HTML and wants it on SharePoint/OneDrive, or invokes /sharepoint-artifact.
---

# HTML artifacts via synced SharePoint / OneDrive

Same artifacts as claude.ai, different final location. Design and build the page exactly as you would a
claude.ai artifact; only the delivery step changes. The OneDrive sync client uploads anything written into a
synced folder, so delivery is just a file write. The user opens the URL and shares it from the browser themselves
(Share > "People in <org>"). Do not create share links or change permissions.

## 1. Design: use the claude.ai artifact design rules

Before writing a new page or restyling one, load the current rules from the claude-artifacts server (they are
updated there, so always fetch them, never rely on memory):

- `mcp__claude-artifacts__guide` with `topic: "design"`: always.
- `topic: "diagrams"` if the page draws a diagram; `topic: "editorial"` for a landing page, game, or a tool/app
  the user will keep or share.

Follow them fully (the six-line plan comment in `<style>`, picture, colour, type, layout, substance, the
"build it not to break" rules, the starter CSS, both themes, 400px/720px widths). An edit of an existing page
keeps its look. If the guide tool isn't available, still apply the same standard from what you know of it.

**Ignore the claude.ai-only parts** (in the guide and the pages topic): publishing (`publish_files`,
`publish_version`, `edit_version`, slugs, base_version, shared_live), `guide(intent)` / artifact types,
`describe_capabilities`, `window.claude.hot` snapshot/ready, thumbnails, and the outside-org review.
Do **not** call any claude-artifacts publish tool.

**Hosting differences on SharePoint:**
- No viewer-set `data-theme`, so `prefers-color-scheme` decides. Keep the starter CSS's `data-theme` rules anyway
  (harmless), and make sure both light and dark look right.
- Pages are not in claude.ai's sandbox, but the tenant's own policy is unknown. Stay conservative: load
  libraries/fonts from the same CDNs the guide allows (cdnjs, jsdelivr, unpkg, Google Fonts), inline images as
  data: URIs or ship them as files next to the page, and don't rely on alert/confirm, downloads, window.open or
  cross-origin fetch.
- Multi-file is fine: a subfolder with `index.html` plus relative `.css/.js/.csv/.json/.png` files. Datasets over
  ~100 KB go in a sibling file and are fetched by relative path.
- localStorage is shared by every page on the same SharePoint origin, so prefix keys with the page name.

## Platform: pick the right script

Both scripts live in this skill's base directory and take the same jobs:

| Job | Windows (PowerShell) | macOS and WSL |
| --- | --- | --- |
| Default folder | `resolve-url.ps1 -Root` | `resolve-url.sh --root` |
| List synced libraries | `resolve-url.ps1 -List` | `resolve-url.sh --list` |
| Link for a file | `resolve-url.ps1 "<path>"` | `resolve-url.sh "<path>"` |
| Skip the upload wait | `-NoWait` | `--no-wait` |

On Windows call it as `powershell -NoProfile -ExecutionPolicy Bypass -File "<skill dir>\resolve-url.ps1" ...`;
on macOS and in WSL run `"<skill dir>/resolve-url.sh" ...` directly (it picks the platform itself).
- macOS: OneDrive for Mac syncs into `~/Library/CloudStorage/OneDrive-<Org>` (your files) and
  `~/Library/CloudStorage/OneDrive-SharedLibraries-<Org>/<Site> - <Library>` (team sites). Write pages there,
  never into a OneDrive folder elsewhere in the home folder.
- WSL (the shell is Linux and `powershell.exe` is on PATH): the Windows OneDrive app does the syncing, so pages
  must be written under `/mnt/c/...` (never the Linux home folder); `--root` prints that path.
- Plain Linux is not supported: say so and stop.

## 2. Where to write

- Default: the `Artifacts` folder inside the OneDrive for Business root (get it with `-Root` / `--root`;
  create it if missing). A single page goes in as `<kebab-case-name>.html`; a multi-file page goes in
  `<name>/index.html`. If several work accounts are synced, use the default unless the user names another.
- To see every synced library and its web address, use `-List` / `--list`.
- If the user names a team site / shared library, it must be synced to this computer (library > **Sync**; it
  then appears under `%USERPROFILE%\<Org name>\<Site> - <Library>\` on Windows, or
  `~/Library/CloudStorage/OneDrive-SharedLibraries-<Org>/<Site> - <Library>/` on macOS). If it isn't listed, ask
  the user to click Sync.
  "Add shortcut to My files" shortcuts are not reliable for URL resolution.
- Never overwrite an existing file without checking with the user first. To edit a page you made earlier, edit
  the file in place (the URL stays the same).

## 3. Deliver: always end with the SharePoint link

1. Write the file(s) once, following the design rules.
2. Resolve the web URL with the script for this platform (see the table above), passing the file's path.
   It waits (up to 60 s) until OneDrive has uploaded the file, then prints only the URL on stdout. Messages on
   stderr matter: "still uploading" means the link works shortly; a "sync problem" warning or a non-zero exit
   must be passed on to the user, with the fix it suggests.
   Accented folder names (common in non-English orgs) can be typed in a different Unicode form from the real
   folder, which silently creates a lookalike folder outside the library. The script detects this and moves the
   file into the real folder; if it says "Moved", use the path it printed from then on (for later edits too).
3. Reply in one sentence on what the page is (or what changed), then the SharePoint URL on its own line, then
   the local path.

This applies every time a page is created **or edited**, including small follow-up edits later in the
conversation: re-run the script and show the link again, even though it hasn't changed. Never finish a
create/edit turn without the link. For a multi-file page, link its `index.html`.

A tenant or team site may be set to download HTML instead of rendering it. For the first page in a new library,
tell the user to check it renders.
'@
[IO.File]::WriteAllText((Join-Path $dir 'SKILL.md'), $skill, $utf8)

$resolver = @'
# Resolve a local file in a OneDrive/SharePoint-synced folder to its web URL.
#   resolve-url.ps1 "<path>"            print the URL once OneDrive has uploaded the file (waits up to 60 s)
#   resolve-url.ps1 "<path>" -NoWait    print the URL straight away
#   resolve-url.ps1 -List               show every synced library and its web address
#   resolve-url.ps1 -Root               print the default folder for pages (<OneDrive for Business>\Artifacts)
#   -Utf8                               write UTF-8 (used by resolve-url.sh from WSL); -List then prints mount<TAB>url
# The URL is the only thing written to stdout; sync progress and warnings go to stderr.
param([string]$Path, [switch]$List, [switch]$NoWait, [int]$Timeout = 60, [switch]$Root, [switch]$Utf8)
if ($Utf8) { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false }

if ($Root) {
  if (-not $env:OneDriveCommercial) { [Console]::Error.WriteLine('OneDriveCommercial is empty: sign in to OneDrive with a work account.'); exit 1 }
  Join-Path $env:OneDriveCommercial 'Artifacts'; exit 0
}

# OneDrive records each synced library (local folder + web address) here.
$mounts = Get-ChildItem 'HKCU:\Software\SyncEngines\Providers\OneDrive' -ErrorAction SilentlyContinue |
  ForEach-Object { Get-ItemProperty $_.PSPath } |
  Where-Object { $_.MountPoint -and $_.UrlNamespace -like 'https://*sharepoint.com/*' -and (Test-Path -LiteralPath $_.MountPoint) } |
  Select-Object @{n='Mount';e={$_.MountPoint.TrimEnd('\')}}, @{n='Url';e={$_.UrlNamespace.TrimEnd('/')}}, @{n='Type';e={$_.LibraryType}} |
  Sort-Object Mount -Unique

if ($List) {
  if ($Utf8) { $mounts | ForEach-Object { "$($_.Mount)`t$($_.Url)" } } else { $mounts | Format-Table -AutoSize -Wrap }
  exit 0
}
if (-not $Path) { [Console]::Error.WriteLine('Pass a file path, or -List.'); exit 2 }

$full = [IO.Path]::GetFullPath($Path).TrimEnd('\')
# Accented names can be stored composed or decomposed; NTFS treats the two as different names, so compare in one
# form (NFC) and then work with the real on-disk names.
function Get-Nfc([string]$s) { $s.Normalize([Text.NormalizationForm]::FormC) }
# Note: PowerShell's -eq/-ceq are culture-aware and treat both forms as equal; use ordinal comparisons for real names.
$fullN = Get-Nfc $full
# Longest mount wins (a team-site library may sit inside another synced root).
$m = $mounts | Where-Object { $mn = Get-Nfc $_.Mount; $fullN -ieq $mn -or $fullN.StartsWith($mn + '\', 'OrdinalIgnoreCase') } |
  Sort-Object { $_.Mount.Length } -Descending | Select-Object -First 1
if (-not $m) { [Console]::Error.WriteLine("Not inside a synced SharePoint/OneDrive for Business library: $full. Run with -List to see synced libraries."); exit 1 }

# Rebuild the path from the real names on disk: segment by segment, use an existing entry whose name matches
# in NFC, otherwise keep the segment as given (it doesn't exist yet).
$segs = $fullN.Substring((Get-Nfc $m.Mount).Length) -split '\\' | Where-Object { $_ }
$exact = $m.Mount
foreach ($seg in $segs) {
  $hit = if (Test-Path -LiteralPath $exact -PathType Container) {
    Get-ChildItem -LiteralPath $exact -Force -ErrorAction SilentlyContinue | Where-Object { (Get-Nfc $_.Name) -ieq $seg } | Select-Object -First 1
  }
  $exact = Join-Path $exact $(if ($hit) { $hit.Name } else { $seg })
}

# A path typed in the other Unicode form creates a lookalike folder outside the library, which never syncs.
# If the file landed there, move it into the real folder and remove the lookalike folders once empty.
if (-not [string]::Equals($exact, $full, [StringComparison]::Ordinal) -and (Test-Path -LiteralPath $full -PathType Leaf) -and -not (Test-Path -LiteralPath $exact)) {
  New-Item -ItemType Directory -Force -Path (Split-Path -LiteralPath $exact) | Out-Null
  Move-Item -LiteralPath $full -Destination $exact
  $d = Split-Path -LiteralPath $full
  # Only lookalike folders: empty, not on the real path, and not above the library's own level.
  while ($d -and -not $exact.StartsWith($d + '\', 'Ordinal') -and (Get-Nfc $d).Length -ge (Get-Nfc $m.Mount).Length -and
         (Test-Path -LiteralPath $d) -and -not (Get-ChildItem -LiteralPath $d -Force)) {
    Remove-Item -LiteralPath $d; $d = Split-Path -LiteralPath $d
  }
  [Console]::Error.WriteLine("Moved the file into the synced folder (its path used a different Unicode form): $exact")
} elseif (-not [string]::Equals($exact, $full, [StringComparison]::Ordinal) -and (Test-Path -LiteralPath $full -PathType Leaf) -and (Test-Path -LiteralPath $exact)) {
  [Console]::Error.WriteLine("Warning: two copies exist. $full is a lookalike path (same name, different Unicode form) and should be deleted; the link is for $exact.")
}
$full = $exact

# Encode every path segment; unescape first so an already-encoded base (Shared%20Documents) isn't encoded twice.
function ConvertTo-UrlPath([string]$p, [string]$sep) {
  ($p -split [regex]::Escape($sep) | Where-Object { $_ } | ForEach-Object { [Uri]::EscapeDataString([Uri]::UnescapeDataString($_)) }) -join '/'
}
$base = [Uri]$m.Url
$url = $base.GetLeftPart([UriPartial]::Authority) + '/' + (ConvertTo-UrlPath $base.AbsolutePath '/')
$rel = ConvertTo-UrlPath $full.Substring($m.Mount.Length) '\'
if ($rel) { $url = "$url/$rel" }

# Wait for OneDrive to finish uploading, using the sync state Explorer shows as the status icon.
# System.StorageProviderState: 1 sparse, 2 in sync, 3 pinned = done; 7 error, 8 warning, 9 excluded = problem;
# anything else (4 pending upload, 6 transferring, ...) = still syncing.
if (-not $NoWait) {
  if (-not (Test-Path -LiteralPath $full)) {
    [Console]::Error.WriteLine("Warning: $full does not exist yet; the link will 404 until it does.")
  } else {
    $shell = New-Object -ComObject Shell.Application
    $deadline = (Get-Date).AddSeconds($Timeout)
    $said = $false
    while ($true) {
      $item = $shell.Namespace([IO.Path]::GetDirectoryName($full)).ParseName([IO.Path]::GetFileName($full))
      $state = if ($item) { $item.ExtendedProperty('System.StorageProviderState') } else { $null }
      if ($null -eq $state -or $state -in 1, 2, 3) { break }
      if ($state -in 7, 8, 9) {
        [Console]::Error.WriteLine("Warning: OneDrive reports a sync problem for this file (state $state). Check the OneDrive icon in the taskbar.")
        break
      }
      if ((Get-Date) -gt $deadline) {
        [Console]::Error.WriteLine("Warning: still uploading after $Timeout s; the link works once OneDrive finishes.")
        break
      }
      if (-not $said) { [Console]::Error.WriteLine('Waiting for OneDrive to upload...'); $said = $true }
      Start-Sleep -Milliseconds 1000
    }
  }
}
$url
'@
[IO.File]::WriteAllText((Join-Path $dir 'resolve-url.ps1'), $resolver, $utf8)

New-Item -ItemType Directory -Force (Join-Path $env:OneDriveCommercial 'Artifacts') | Out-Null
"Installed to $dir. Pages will go to $env:OneDriveCommercial\Artifacts. Restart Claude Code."
