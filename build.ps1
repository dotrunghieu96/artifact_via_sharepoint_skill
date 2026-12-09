# Regenerates docs/index.html from skills/sharepoint-artifact/* and docs/template.html.
# Run after changing any of them:  powershell -ExecutionPolicy RemoteSigned -File build.ps1
# Optional: -Publish <path> also writes the page there (e.g. into a synced OneDrive folder).
param([string]$Publish)
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$utf8 = New-Object System.Text.UTF8Encoding $false
function Read-Text($p) { [IO.File]::ReadAllText((Join-Path $root $p)).Replace("`r`n", "`n").TrimEnd() }

$dir = 'skills\sharepoint-artifact'
Add-Type -AssemblyName System.Web
$enc = { param($s) [System.Web.HttpUtility]::HtmlEncode($s) }
$page = [IO.File]::ReadAllText((Join-Path $root 'docs\template.html'))
# SVG defs live in a zero-size, always-rendered svg so both route diagrams can use them.
$m = [regex]::Match($page, '(?s)\s*<defs>.*?</defs>')
if ($m.Success) {
  $page = $page.Remove($m.Index, $m.Length)
  $page = $page.Replace('<figure>', "<svg width=`"0`" height=`"0`" style=`"position:absolute`" aria-hidden=`"true`">$($m.Value.Trim())</svg>`n  <figure>")
}
$page = $page.Replace('{{SKILL}}', (& $enc (Read-Text "$dir\SKILL.md"))).Replace('{{SCRIPT}}', (& $enc (Read-Text "$dir\resolve-url.ps1")))
$page = $page.Replace('{{SH}}', (& $enc (Read-Text "$dir\resolve-url.sh"))).Replace('{{MACJS}}', (& $enc (Read-Text "$dir\resolve-url-mac.js")))
if ($page -match '\{\{\w+\}\}') { throw 'Unreplaced token in template.' }
[IO.File]::WriteAllText((Join-Path $root 'docs\index.html'), $page, $utf8)
if ($Publish) { [IO.File]::WriteAllText($Publish, $page, $utf8); "Published to $Publish" }
'Built docs/index.html'
