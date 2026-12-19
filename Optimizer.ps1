<#
.SYNOPSIS
    PC Optimizer - speeds up slow Windows 10 / 11 PCs (HDD, 8 GB RAM).

.EXAMPLES
    Run.bat                                   -> GUI
    Run.bat -Preset OfficeSafe -DryRun        -> preview only, no changes
    Run.bat -Preset Performance -Yes          -> apply Performance preset
    Run.bat -Cli                              -> text menu
    Run.bat -UndoLast                         -> revert the newest run
    Run.bat -Diagnose                         -> system report only
#>
[CmdletBinding()]
param(
    [switch]$Cli,
    [ValidateSet('OfficeSafe', 'Performance', 'Aggressive')][string]$Preset,
    [string]$Plan,
    [string]$Undo,
    [switch]$UndoLast,
    [switch]$DryRun,
    [switch]$NoRestorePoint,
    [switch]$WithStartup,
    [switch]$Diagnose,
    [switch]$Yes,
    [string]$LogFile
)

$ErrorActionPreference = 'Continue'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$mod  = Join-Path $here 'modules'
. (Join-Path $mod 'Core.ps1')
. (Join-Path $mod 'Engine.ps1')
. (Join-Path $mod 'Catalog.ps1')

if ($PSVersionTable.PSVersion.Major -lt 5) {
    Write-Host 'PowerShell 5.1 or newer is required.' -ForegroundColor Red
    exit 1
}

# ---- make sure we are Administrator ------------------------------------------
if (-not $env:PCOPT_SKIPADMIN -and -not (Test-IsAdmin)) {
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"{0}"' -f $MyInvocation.MyCommand.Path))
    foreach ($k in $PSBoundParameters.Keys) {
        $v = $PSBoundParameters[$k]
        if ($v -is [switch]) { if ($v) { $argList += ('-' + $k) } }
        else { $argList += ('-' + $k); $argList += ('"{0}"' -f $v) }
    }
    Start-Process -FilePath 'powershell.exe' -ArgumentList $argList -Verb RunAs
    exit
}

Initialize-Folders
$script:Sys = Get-SystemProfile

function Show-Credit {
    Write-Host '  PC Optimizer - created by Shitiz Rana  |  https://github.com/rana-utils/PC-Optimizer' -ForegroundColor DarkCyan
}

function Show-SystemReport {
    Show-Credit
    $s = $script:Sys
    Write-Host ''
    Write-Host ('  Computer     : {0}' -f $s.Computer)
    Write-Host ('  Windows      : {0} (build {1})' -f $s.OSName, $s.Build)
    Write-Host ('  RAM          : {0} GB' -f $s.RamGB)
    Write-Host ('  System drive : {0}, {1} GB free of {2} GB, health: {3}' -f $s.Drive, $s.FreeGB, $s.TotalGB, $s.DiskHealth)
    Write-Host ('  Laptop       : {0}     Domain: {1}     Uptime: {2} days' -f $s.IsLaptop, $s.IsDomain, $s.UptimeDays)
    Write-Host '  Top memory users:'
    foreach ($p in (Get-TopProcesses -Count 6)) { Write-Host ('     {0,-28} {1,6} MB' -f $p.Name, $p.MB) }
    $n = @(Get-StartupItems | Where-Object { $_.Enabled }).Count
    Write-Host ('  Startup items enabled: {0}' -f $n)
    Write-Host ''
}

function Invoke-PresetCli {
    param([string]$Name, [switch]$ForceDry)
    $dry = ([bool]$DryRun -or [bool]$ForceDry)
    $plan = New-PresetPlan -Preset $Name -WithStartup:$WithStartup -DryRunPlan:$dry -RestorePoint:(-not $NoRestorePoint) -LogFile (Set-LogFile -Path $LogFile)
    Write-Host ("Preset {0}: {1} tweak(s), {2} app(s), {3} startup item(s)" -f $Name, @($plan.Ids).Count, @($plan.Apps).Count, @($plan.Startup).Count) -ForegroundColor Cyan
    if (-not $dry -and -not $Yes) {
        $a = Read-Host 'Apply now? (Y/N)'
        if ($a -notmatch '^[Yy]') { Write-Host 'Cancelled.'; return }
    }
    Invoke-Plan -Plan $plan
}

function Get-LastJournalFile {
    $j = Get-JournalList | Where-Object { -not $_.Undone } | Select-Object -First 1
    if ($j) { return $j.File }
    return $null
}

function Show-CliMenu {
    while ($true) {
        Write-Host ''
        Write-Host '=== PC Optimizer ===' -ForegroundColor Cyan
        Show-Credit
        Write-Host ' 1) System report'
        Write-Host ' 2) Office-Safe preset'
        Write-Host ' 3) Performance preset'
        Write-Host ' 4) Aggressive preset'
        Write-Host ' 5) Dry run of Performance preset (no changes)'
        Write-Host ' 6) Undo last run'
        Write-Host ' 7) Open GUI'
        Write-Host ' 0) Exit'
        $c = Read-Host 'Choose'
        switch ($c) {
            '1' { Show-SystemReport }
            '2' { Invoke-PresetCli -Name 'OfficeSafe' }
            '3' { Invoke-PresetCli -Name 'Performance' }
            '4' { Invoke-PresetCli -Name 'Aggressive' }
            '5' { Invoke-PresetCli -Name 'Performance' -ForceDry }
            '6' {
                $f = Get-LastJournalFile
                if ($f) { Invoke-Undo -File $f -LogFile (Set-LogFile -Path '') } else { Write-Host 'No journal found.' -ForegroundColor Yellow }
            }
            '7' { . (Join-Path $mod 'Gui.ps1'); Show-MainWindow }
            '0' { return }
        }
    }
}

# ---- dispatch ----------------------------------------------------------------
if ($Plan) {
    # started by the GUI: log file only, no console output
    $script:Quiet = $true
    $p = Get-Content -Raw -LiteralPath $Plan | ConvertFrom-Json
    Invoke-Plan -Plan $p
    exit
}

if ($Undo)     { Invoke-Undo -File $Undo -LogFile $LogFile; exit }
if ($UndoLast) {
    $f = Get-LastJournalFile
    if ($f) { Invoke-Undo -File $f -LogFile $LogFile } else { Write-Host 'No journal found - nothing to undo.' -ForegroundColor Yellow }
    exit
}
if ($Diagnose) { Show-SystemReport; exit }
if ($Preset)   { Invoke-PresetCli -Name $Preset; exit }
if ($Cli)      { Show-CliMenu; exit }

# default: GUI
try {
    . (Join-Path $mod 'Gui.ps1')
    Show-MainWindow
} catch {
    $msg = $_ | Out-String
    try { [System.IO.File]::WriteAllText((Join-Path $script:LogDir 'gui-error.log'), $msg) } catch { }
    try {
        Add-Type -AssemblyName System.Windows.Forms
        [void][System.Windows.Forms.MessageBox]::Show(("The window could not start:`r`n`r`n" + $_.Exception.Message + "`r`n`r`nDetails: logs\gui-error.log`r`nTip: run  Run.bat -Cli  for the text menu."), 'PC Optimizer')
    } catch { }
}
