# Resolve a local file in a OneDrive/SharePoint-synced folder to its web URL.
#   resolve-url.ps1 "<path>"            print the URL once OneDrive has uploaded the file (waits up to 60 s)
#   resolve-url.ps1 "<path>" -NoWait    print the URL straight away
#   resolve-url.ps1 -List               show every synced library and its web address
# The URL is the only thing written to stdout; sync progress and warnings go to stderr.
param([string]$Path, [switch]$List, [switch]$NoWait, [int]$Timeout = 60)

# OneDrive records each synced library (local folder + web address) here.
$mounts = Get-ChildItem 'HKCU:\Software\SyncEngines\Providers\OneDrive' -ErrorAction SilentlyContinue |
  ForEach-Object { Get-ItemProperty $_.PSPath } |
  Where-Object { $_.MountPoint -and $_.UrlNamespace -like 'https://*sharepoint.com/*' -and (Test-Path -LiteralPath $_.MountPoint) } |
  Select-Object @{n='Mount';e={$_.MountPoint.TrimEnd('\')}}, @{n='Url';e={$_.UrlNamespace.TrimEnd('/')}}, @{n='Type';e={$_.LibraryType}} |
  Sort-Object Mount -Unique

if ($List) { $mounts | Format-Table -AutoSize -Wrap; exit 0 }
if (-not $Path) { [Console]::Error.WriteLine('Pass a file path, or -List.'); exit 2 }

$full = [IO.Path]::GetFullPath($Path).TrimEnd('\')
# Longest mount wins (a team-site library may sit inside another synced root).
$m = $mounts | Where-Object { $full -eq $_.Mount -or $full.StartsWith($_.Mount + '\', 'OrdinalIgnoreCase') } |
  Sort-Object { $_.Mount.Length } -Descending | Select-Object -First 1
if (-not $m) { [Console]::Error.WriteLine("Not inside a synced SharePoint/OneDrive for Business library: $full. Run with -List to see synced libraries."); exit 1 }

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
