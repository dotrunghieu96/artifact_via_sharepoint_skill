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
