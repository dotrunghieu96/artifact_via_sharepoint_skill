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

## 2. Where to write

- Default: the `Artifacts` folder inside the OneDrive for Business root (`$env:OneDriveCommercial\Artifacts`;
  create it if missing). A single page goes in as `<kebab-case-name>.html`; a multi-file page goes in
  `<name>\index.html`. If several work accounts are synced, use OneDriveCommercial unless the user names another.
- To see every synced library and its web address, run the script with `-List`.
- If the user names a team site / shared library, it must be synced to this PC (library > **Sync**; it then
  appears under `%USERPROFILE%\<Org name>\<Site> - <Library>\`). If it isn't listed, ask the user to click Sync.
  "Add shortcut to My files" shortcuts are not reliable for URL resolution.
- Never overwrite an existing file without checking with the user first. To edit a page you made earlier, edit
  the file in place (the URL stays the same).

## 3. Deliver: always end with the SharePoint link

1. Write the file(s) once, following the design rules.
2. Resolve the web URL with `resolve-url.ps1` from this skill's base directory:
   `powershell -NoProfile -ExecutionPolicy Bypass -File "<skill dir>\resolve-url.ps1" "<file path>"`
3. Reply in one sentence on what the page is (or what changed), then the SharePoint URL on its own line, then
   the local path. If it 404s, sync may still be uploading, so wait a few seconds.

This applies every time a page is created **or edited**, including small follow-up edits later in the
conversation: re-run the script and show the link again, even though it hasn't changed. Never finish a
create/edit turn without the link. For a multi-file page, link its `index.html`.

A tenant or team site may be set to download HTML instead of rendering it. For the first page in a new library,
tell the user to check it renders.
'@
[IO.File]::WriteAllText((Join-Path $dir 'SKILL.md'), $skill, $utf8)

$resolver = @'
# Resolve a local file in a OneDrive/SharePoint-synced folder to its web URL.
# Usage: powershell -NoProfile -File resolve-url.ps1 "<absolute path>"   (or -List to show synced libraries)
param([string]$Path, [switch]$List)

$mounts = Get-ChildItem 'HKCU:\Software\SyncEngines\Providers\OneDrive' -ErrorAction SilentlyContinue |
  ForEach-Object { Get-ItemProperty $_.PSPath } |
  Where-Object { $_.MountPoint -and $_.UrlNamespace -like 'https://*sharepoint.com/*' } |
  Select-Object @{n='Mount';e={$_.MountPoint.TrimEnd('\')}}, @{n='Url';e={$_.UrlNamespace.TrimEnd('/')}} |
  Sort-Object Mount -Unique

if ($List) { $mounts | Format-Table -AutoSize -Wrap; exit 0 }
if (-not $Path) { Write-Error 'Pass a file path, or -List.'; exit 2 }

$full = [IO.Path]::GetFullPath($Path).TrimEnd('\')
# Longest mount wins (a team-site library may sit inside another synced root).
$m = $mounts | Where-Object { $full -eq $_.Mount -or $full.StartsWith($_.Mount + '\', 'OrdinalIgnoreCase') } |
  Sort-Object { $_.Mount.Length } -Descending | Select-Object -First 1
if (-not $m) { Write-Error "Not inside a synced SharePoint/OneDrive for Business library: $full"; exit 1 }

$rel = $full.Substring($m.Mount.Length).TrimStart('\')
$enc = ($rel -split '\\' | Where-Object { $_ } | ForEach-Object { [Uri]::EscapeDataString($_) }) -join '/'
if ($enc) { "$($m.Url)/$enc" } else { $m.Url }
'@
[IO.File]::WriteAllText((Join-Path $dir 'resolve-url.ps1'), $resolver, $utf8)

New-Item -ItemType Directory -Force (Join-Path $env:OneDriveCommercial 'Artifacts') | Out-Null
"Installed to $dir. Pages will go to $env:OneDriveCommercial\Artifacts. Restart Claude Code."
