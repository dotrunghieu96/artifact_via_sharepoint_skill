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
