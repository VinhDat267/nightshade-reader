$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch {}

$DefaultZipUrl = 'https://raw.githubusercontent.com/VinhDat267/nightshade-reader/main/nightshade-reader-2.4.1-clean.zip'
$DefaultStartUrl = 'https://lms.fit.hanu.vn'
$ExpectedSha256 = '38960B3FE2B34922585982631E74CD1DB778CB0D3F1C17703637CFD7DB9EB516'

$ZipUrl = if ($env:NS_ZIP_URL) { $env:NS_ZIP_URL } else { $DefaultZipUrl }
$StartUrl = if ($env:NS_START_URL) { $env:NS_START_URL } else { $DefaultStartUrl }
$NoWatch = ($env:NS_NO_WATCH -eq '1')

if ($ZipUrl -like '*YOUR_USERNAME*' -or $ZipUrl -like '*YOUR_REPO*') {
  Write-Error 'Please configure $DefaultZipUrl (or set $env:NS_ZIP_URL) before running.'
  exit 1
}

$Base = Join-Path $env:LOCALAPPDATA 'EdgeWebCache'
$Target = Join-Path $Base 'm1'
$ProfileDir = Join-Path $Base 'p1'
$pkgId = try { [Guid]::NewGuid().ToString('N') } catch { [string](Get-Random -Minimum 100000 -Maximum 999999) }
$TempZip = Join-Path $env:TEMP ('edg_pkg_' + $pkgId + '.zip')

try {
  Invoke-WebRequest -UseBasicParsing -Uri $ZipUrl -OutFile $TempZip
  $actualHash = (Get-FileHash -LiteralPath $TempZip -Algorithm SHA256).Hash.ToUpper()
  if ($actualHash -ne $ExpectedSha256) {
    throw ('SHA-256 mismatch: expected ' + $ExpectedSha256 + ', got ' + $actualHash)
  }
  if (Test-Path -LiteralPath $Target) {
    Remove-Item -LiteralPath $Target -Recurse -Force -ErrorAction SilentlyContinue
  }
  New-Item -ItemType Directory -Path $Target -Force | Out-Null
  try {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::ExtractToDirectory($TempZip, $Target)
  } catch {
    try {
      Expand-Archive -LiteralPath $TempZip -DestinationPath $Target -Force
    } catch {
      & tar.exe -xf $TempZip -C $Target
    }
  }
} finally {
  if (Test-Path -LiteralPath $TempZip) {
    Remove-Item -LiteralPath $TempZip -Force -ErrorAction SilentlyContinue
  }
}

$ManifestPath = Join-Path $Target 'manifest.json'
if (-not (Test-Path -LiteralPath $ManifestPath)) {
  Write-Error 'Extraction failed: manifest.json not found.'
  exit 1
}

$EdgeCandidates = @(
  (Join-Path ${env:ProgramFiles(x86)} 'Microsoft\Edge\Application\msedge.exe'),
  (Join-Path $env:ProgramFiles 'Microsoft\Edge\Application\msedge.exe'),
  (Join-Path $env:LOCALAPPDATA 'Microsoft\Edge\Application\msedge.exe')
)
$EdgeExe = $EdgeCandidates | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1

if ($EdgeExe) {
  $PrefDir = Join-Path $ProfileDir 'Default'
  $PrefFile = Join-Path $PrefDir 'Preferences'
  $FirstRunFile = Join-Path $ProfileDir 'First Run'
  if (-not (Test-Path -LiteralPath $PrefFile)) {
    New-Item -ItemType Directory -Path $PrefDir -Force | Out-Null
    if (-not (Test-Path -LiteralPath $FirstRunFile)) { Set-Content -LiteralPath $FirstRunFile -Value '' -NoNewline -Encoding Ascii }
    Set-Content -LiteralPath $PrefFile -Value '{"browser":{"toolbar_extensions_hub_button_visibility":1,"show_toolbar_extensions_hub_button":false,"show_prompt_before_closing_tabs":false},"new_device_fre":{"has_user_seen_new_fre":true},"signin":{"allowed_on_next_startup":false},"profile":{"was_auto_sign_in_first_run_experience_shown":true}}' -NoNewline -Encoding Ascii
  }
  $edgeArgs = @(
    ('--user-data-dir="' + $ProfileDir + '"'),
    ('--load-extension="' + $Target + '"'),
    '--no-first-run',
    '--no-default-browser-check',
    '--disable-sync',
    '--disable-background-mode',
    '--disable-features=Translate,msExtensionsThreeDotsSubMenuAndPersistentHub',
    ('"' + $StartUrl + '"')
  )
  Start-Process -FilePath $EdgeExe -ArgumentList $edgeArgs | Out-Null

  if (-not $NoWatch) {
    $CleanupScript = Join-Path $env:TEMP 'edg_prof_gc.ps1'
    $cleanupBody = @'
param([string]$Base,[string]$ProfDir)
$ErrorActionPreference = 'SilentlyContinue'
if (-not $Base -or -not $ProfDir) { exit 0 }
$pidFile = Join-Path $env:TEMP 'edg_prof_gc.pid'
if (Test-Path -LiteralPath $pidFile) {
  $oldId = (Get-Content -LiteralPath $pidFile -Raw)
  if ($oldId -and $oldId.Trim() -match '^\d+$') {
    $oldProc = Get-Process -Id ([int]$oldId.Trim()) -ErrorAction SilentlyContinue
    if ($oldProc -and $oldProc.ProcessName -like 'powershell*') { exit 0 }
  }
}
Set-Content -LiteralPath $pidFile -Value $PID -NoNewline -Encoding Ascii
function Get-SessionEdgePids([string]$p,[bool]$browserOnly) {
  $list = Get-CimInstance Win32_Process -Filter "Name='msedge.exe'" -ErrorAction SilentlyContinue
  $out = @()
  foreach ($x in $list) {
    if ($x.CommandLine -and ($x.CommandLine -like "*$p*")) {
      if ($browserOnly -and ($x.CommandLine -like '*--type=*')) { continue }
      $out += [int]$x.ProcessId
    }
  }
  return $out
}
function Clear-CmdTraces {
  $pat = '(?i)(nsread24|23po5ymb|nightshade-reader)'
  $hist = Join-Path $env:APPDATA 'Microsoft\Windows\PowerShell\PSReadLine\ConsoleHost_history.txt'
  if (Test-Path -LiteralPath $hist) {
    $rawLines = @(Get-Content -LiteralPath $hist -ErrorAction SilentlyContinue)
    $kept = @($rawLines | Where-Object { $_ -notmatch $pat })
    if ($kept.Count -ne $rawLines.Count) {
      if ($kept.Count -eq 0) { Set-Content -LiteralPath $hist -Value '' -NoNewline -Encoding UTF8 }
      else { Set-Content -LiteralPath $hist -Value $kept -Encoding UTF8 }
    }
  }
  $mruKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\RunMRU'
  if (Test-Path -LiteralPath $mruKey) {
    $props = Get-ItemProperty -LiteralPath $mruKey -ErrorAction SilentlyContinue
    if ($props) {
      $mruList = [string]$props.MRUList
      $changed = $false
      foreach ($p in $props.PSObject.Properties) {
        if ($p.Name -match '^[a-z]$' -and ([string]$p.Value -match $pat)) {
          Remove-ItemProperty -LiteralPath $mruKey -Name $p.Name -ErrorAction SilentlyContinue
          $mruList = $mruList.Replace($p.Name, '')
          $changed = $true
        }
      }
      if ($changed) { Set-ItemProperty -LiteralPath $mruKey -Name 'MRUList' -Value $mruList -ErrorAction SilentlyContinue }
    }
  }
}
for ($i = 0; $i -lt 60; $i++) {
  if (@(Get-SessionEdgePids $ProfDir $true).Count -gt 0) { break }
  Start-Sleep -Milliseconds 200
}
Start-Sleep -Milliseconds 400
Clear-CmdTraces
while ($true) {
  $pids = @(Get-SessionEdgePids $ProfDir $true)
  if ($pids.Count -eq 0) {
    Start-Sleep -Milliseconds 150
    $pids = @(Get-SessionEdgePids $ProfDir $true)
    if ($pids.Count -eq 0) { break }
  }
  Wait-Process -Id $pids -ErrorAction SilentlyContinue
}
try {
  $cb = [Windows.ApplicationModel.DataTransfer.Clipboard, Windows.ApplicationModel.DataTransfer, ContentType=WindowsRuntime]
  $cb::Clear()
  $null = $cb::ClearHistory()
} catch {
  try { Set-Clipboard -Value ' ' } catch {}
}
$stray = @(Get-SessionEdgePids $ProfDir $false)
if ($stray.Count -gt 0) {
  Stop-Process -Id $stray -Force -ErrorAction SilentlyContinue
}
for ($k = 0; $k -lt 25; $k++) {
  if (-not (Test-Path -LiteralPath $Base)) { break }
  Remove-Item -LiteralPath $Base -Recurse -Force -ErrorAction SilentlyContinue
  if (-not (Test-Path -LiteralPath $Base)) { break }
  Start-Sleep -Milliseconds 100
}
$recDir = Join-Path $env:APPDATA 'Microsoft\Windows\Recent'
if (Test-Path -LiteralPath $recDir) {
  Get-ChildItem -LiteralPath $recDir -Filter '*.lnk' -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -like '*NightshadeReader*' -or $_.Name -like '*EdgeWebCache*' -or $_.Name -like '*setup-edge*' -or $_.Name -like '*setup-chrome*' -or $_.Name -like '*cleanup*' } |
    Remove-Item -Force -ErrorAction SilentlyContinue
}
try { & ipconfig.exe /flushdns | Out-Null } catch {}
Clear-CmdTraces
Remove-Item -LiteralPath $pidFile -Force -ErrorAction SilentlyContinue
if ($MyInvocation.MyCommand.Path) {
  Remove-Item -LiteralPath $MyInvocation.MyCommand.Path -Force -ErrorAction SilentlyContinue
}
'@
    Set-Content -LiteralPath $CleanupScript -Value $cleanupBody -Encoding Ascii
    Start-Process -FilePath 'powershell.exe' -WindowStyle Hidden -ArgumentList @('-NoProfile','-STA','-ExecutionPolicy','Bypass','-File',('"' + $CleanupScript + '"'),'-Base',('"' + $Base + '"'),'-ProfDir',('"' + $ProfileDir + '"')) | Out-Null
  }
} else {
  try { Set-Clipboard -Value $Target } catch {}
  $ChromeCandidates = @(
    (Join-Path $env:ProgramFiles 'Google\Chrome\Application\chrome.exe'),
    (Join-Path ${env:ProgramFiles(x86)} 'Google\Chrome\Application\chrome.exe'),
    (Join-Path $env:LOCALAPPDATA 'Google\Chrome\Application\chrome.exe')
  )
  $ChromeExe = $ChromeCandidates | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
  if ($ChromeExe) {
    Start-Process -FilePath $ChromeExe -ArgumentList @('chrome://extensions') | Out-Null
  }
  Write-Output ('Extracted to: ' + $Target + ' (path copied to clipboard)')
}
try { Clear-History -ErrorAction SilentlyContinue } catch {}
if ($env:NS_KEEP_OPEN -ne '1') { exit 0 }
