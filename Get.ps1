<#
.SYNOPSIS
    Online launcher for PC Optimizer (like the "irm ... | iex" debloaters).
    Downloads the repo from GitHub, installs it to  C:\Program Files\PC-Optimizer
    (admin-only folder, so normal users cannot tamper with scripts that run
    elevated) and starts it.

.USAGE
    GUI:
        irm https://raw.githubusercontent.com/rana-utils/PC-Optimizer/main/Get.ps1 | iex

    With options (any Optimizer.ps1 switch works):
        & ([scriptblock]::Create((irm https://raw.githubusercontent.com/rana-utils/PC-Optimizer/main/Get.ps1))) -Preset OfficeSafe -DryRun

    BEFORE you publish: replace rana-utils below and in README.md.
#>
[CmdletBinding(PositionalBinding = $false)]
param(
    [string]$Repo   = 'rana-utils/PC-Optimizer',
    [string]$Branch = 'main',
    [Parameter(ValueFromRemainingArguments = $true)][string[]]$OptimizerArgs
)

$ErrorActionPreference = 'Stop'
$ProgressPreference    = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

if ($Repo -like 'rana-utils*') {
    Write-Host 'Get.ps1 is not configured yet: replace rana-utils with your GitHub user name (or pass -Repo user/repo).' -ForegroundColor Yellow
    return
}

# ---- 1. need Administrator: relaunch this same online script elevated -------
$id      = [Security.Principal.WindowsIdentity]::GetCurrent()
$isAdmin = (New-Object Security.Principal.WindowsPrincipal($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    $raw   = "https://raw.githubusercontent.com/$Repo/$Branch/Get.ps1"
    $extra = ''
    if ($OptimizerArgs) {
        $parts = @()
        foreach ($a in $OptimizerArgs) { if ($a -like '-*') { $parts += $a } else { $parts += ("'" + $a + "'") } }
        $extra = ' ' + ($parts -join ' ')
    }
    $cmd  = "& ([scriptblock]::Create((Invoke-RestMethod -UseBasicParsing '$raw'))) -Repo '$Repo' -Branch '$Branch'$extra"
    $argv = @('-NoProfile', '-ExecutionPolicy', 'Bypass')
    if ($OptimizerArgs) { $argv += '-NoExit' }
    $argv += @('-Command', ('"' + $cmd + '"'))
    Write-Host 'Requesting Administrator rights ...'
    Start-Process -FilePath 'powershell.exe' -ArgumentList $argv -Verb RunAs
    return
}

# ---- 2. download + unpack ----------------------------------------------------
$tmp = Join-Path $env:TEMP ('PC-Optimizer-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp -Force | Out-Null
$zip = Join-Path $tmp 'repo.zip'
$url = "https://github.com/$Repo/archive/refs/heads/$Branch.zip"
Write-Host ("Downloading {0} ..." -f $url)
try {
    Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing
} catch {
    Write-Host ("Download failed: {0}" -f $_.Exception.Message) -ForegroundColor Red
    Write-Host 'Check internet / proxy / firewall, or use the offline ZIP + Run.bat instead.' -ForegroundColor Yellow
    return
}
Expand-Archive -LiteralPath $zip -DestinationPath $tmp -Force
$src = Get-ChildItem -LiteralPath $tmp -Directory | Select-Object -First 1
if (-not $src -or -not (Test-Path -LiteralPath (Join-Path $src.FullName 'Optimizer.ps1'))) {
    Write-Host 'Optimizer.ps1 not found in the downloaded repo.' -ForegroundColor Red
    return
}

# ---- 3. install (keeps your journals, logs and edited protect-list) ---------
$dest = Join-Path $env:ProgramFiles 'PC-Optimizer'
$keep = Join-Path $dest 'config\protect-list.txt'
$keepData = $null
if (Test-Path -LiteralPath $keep) { $keepData = Get-Content -Raw -LiteralPath $keep }
New-Item -ItemType Directory -Path $dest -Force | Out-Null
Copy-Item -Path (Join-Path $src.FullName '*') -Destination $dest -Recurse -Force
if ($keepData) { Set-Content -LiteralPath $keep -Value $keepData -NoNewline }
Get-ChildItem -LiteralPath $dest -Recurse -File | Unblock-File
Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
Write-Host ("Installed to {0}" -f $dest) -ForegroundColor Green

# ---- 4. run ------------------------------------------------------------------
$main = Join-Path $dest 'Optimizer.ps1'
if ($OptimizerArgs -and $OptimizerArgs.Count -gt 0) {
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $main @OptimizerArgs
} else {
    Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + $main + '"'))
}
