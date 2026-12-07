# Regenerates install.ps1 and docs/index.html from sharepoint-artifact/*, install.sh and docs/template.html.
# Run after changing any of them:  powershell -ExecutionPolicy Bypass -File build.ps1
# Optional: -Publish <path> also writes the page there (e.g. into a synced OneDrive folder).
param([string]$Publish)
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$utf8 = New-Object System.Text.UTF8Encoding $false
function Read-Text($p) { [IO.File]::ReadAllText((Join-Path $root $p)).Replace("`r`n", "`n").TrimEnd() }

$skill = Read-Text 'sharepoint-artifact\SKILL.md'
$resolver = Read-Text 'sharepoint-artifact\resolve-url.ps1'
foreach ($t in $skill, $resolver) {
  if ($t -match '[^\x00-\x7F]') { throw 'Skill files must be ASCII (they are pasted into a PowerShell console).' }
  if ($t -match "(?m)^'@") { throw "A skill file has a line starting with '@, which would end the here-string." }
}

$install = @"
# Installs the sharepoint-artifact skill for Claude Code (Windows + OneDrive for Business)
`$ErrorActionPreference = 'Stop'
if (-not `$env:OneDriveCommercial) { throw 'OneDriveCommercial is empty: sign in to OneDrive with your work account first.' }
`$dir = Join-Path `$env:USERPROFILE '.claude\skills\sharepoint-artifact'
New-Item -ItemType Directory -Force `$dir | Out-Null
`$utf8 = New-Object System.Text.UTF8Encoding `$false

`$skill = @'
$skill
'@
[IO.File]::WriteAllText((Join-Path `$dir 'SKILL.md'), `$skill, `$utf8)

`$resolver = @'
$resolver
'@
[IO.File]::WriteAllText((Join-Path `$dir 'resolve-url.ps1'), `$resolver, `$utf8)

New-Item -ItemType Directory -Force (Join-Path `$env:OneDriveCommercial 'Artifacts') | Out-Null
"Installed to `$dir. Pages will go to `$env:OneDriveCommercial\Artifacts. Restart Claude Code."
"@
[IO.File]::WriteAllText((Join-Path $root 'install.ps1'), $install + "`n", $utf8)

Add-Type -AssemblyName System.Web
$enc = { param($s) [System.Web.HttpUtility]::HtmlEncode($s) }
$page = [IO.File]::ReadAllText((Join-Path $root 'docs\template.html'))
# SVG defs live in a zero-size, always-rendered svg so both route diagrams can use them.
$m = [regex]::Match($page, '(?s)\s*<defs>.*?</defs>')
if ($m.Success) {
  $page = $page.Remove($m.Index, $m.Length)
  $page = $page.Replace('<figure>', "<svg width=`"0`" height=`"0`" style=`"position:absolute`" aria-hidden=`"true`">$($m.Value.Trim())</svg>`n  <figure>")
}
$page = $page.Replace('{{INSTALL}}', (& $enc $install)).Replace('{{SKILL}}', (& $enc $skill)).Replace('{{SCRIPT}}', (& $enc $resolver))
$page = $page.Replace('{{INSTALLSH}}', (& $enc (Read-Text 'install.sh'))).Replace('{{SH}}', (& $enc (Read-Text 'sharepoint-artifact\resolve-url.sh'))).Replace('{{MACJS}}', (& $enc (Read-Text 'sharepoint-artifact\resolve-url-mac.js')))
if ($page -match '\{\{\w+\}\}') { throw 'Unreplaced token in template.' }
[IO.File]::WriteAllText((Join-Path $root 'docs\index.html'), $page, $utf8)
if ($Publish) { [IO.File]::WriteAllText($Publish, $page, $utf8); "Published to $Publish" }
'Built install.ps1 and docs/index.html'
