# ==============================================================================
#  Core.ps1  -  paths, logging, system detection
# ==============================================================================

$script:Root      = Split-Path -Parent $PSScriptRoot
$script:LogDir    = Join-Path $script:Root 'logs'
$script:BackupDir = Join-Path $script:Root 'backups'
$script:ConfigDir = Join-Path $script:Root 'config'
$script:CurrentLog   = $null
$script:IsDry    = $false
$script:Quiet     = $false      # true = do not echo to console (GUI mode)

function Initialize-Folders {
    foreach ($d in @($script:LogDir, $script:BackupDir)) {
        if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
    }
}

function Set-LogFile {
    param([string]$Path)
    Initialize-Folders
    if (-not $Path) { $Path = Join-Path $script:LogDir ("run-{0:yyyyMMdd-HHmmss}.log" -f (Get-Date)) }
    $script:CurrentLog = $Path
    return $Path
}

function Write-Log {
    param(
        [Parameter(Mandatory)][string]$Message,
        [ValidateSet('INFO','OK','WARN','ERROR','STEP','DRY')][string]$Level = 'INFO'
    )
    $line = "{0:HH:mm:ss} [{1,-5}] {2}" -f (Get-Date), $Level, $Message
    if ($script:CurrentLog) {
        try { [System.IO.File]::AppendAllText($script:CurrentLog, $line + "`r`n") } catch { }
    }
    if (-not $script:Quiet) {
        $color = 'Gray'
        switch ($Level) {
            'OK'    { $color = 'Green' }
            'WARN'  { $color = 'Yellow' }
            'ERROR' { $color = 'Red' }
            'STEP'  { $color = 'Cyan' }
            'DRY'   { $color = 'Magenta' }
        }
        Write-Host $line -ForegroundColor $color
    }
}

function Test-IsAdmin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $p  = New-Object Security.Principal.WindowsPrincipal($id)
    return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Format-Size {
    param([double]$Bytes)
    if ($Bytes -ge 1GB) { return ("{0:N2} GB" -f ($Bytes / 1GB)) }
    if ($Bytes -ge 1MB) { return ("{0:N1} MB" -f ($Bytes / 1MB)) }
    if ($Bytes -ge 1KB) { return ("{0:N0} KB" -f ($Bytes / 1KB)) }
    return ("{0:N0} B" -f $Bytes)
}

# ------------------------------------------------------------------------------
#  System detection
# ------------------------------------------------------------------------------
function Get-SystemDriveMediaType {
    # returns HDD | SSD | Unknown
    try {
        $letter = $env:SystemDrive.TrimEnd(':')
        $part = Get-Partition -DriveLetter $letter -ErrorAction Stop
        $pd = Get-PhysicalDisk -ErrorAction Stop | Where-Object { $_.DeviceId -eq [string]$part.DiskNumber } | Select-Object -First 1
        if ($pd) {
            $mt = [string]$pd.MediaType
            if ($mt -eq 'HDD' -or $mt -eq 'SSD') { return $mt }
            if ([string]$pd.BusType -eq 'NVMe') { return 'SSD' }
        }
    } catch { }
    return 'Unknown'
}

function Get-DiskHealthText {
    try {
        $letter = $env:SystemDrive.TrimEnd(':')
        $part = Get-Partition -DriveLetter $letter -ErrorAction Stop
        $pd = Get-PhysicalDisk -ErrorAction Stop | Where-Object { $_.DeviceId -eq [string]$part.DiskNumber } | Select-Object -First 1
        if (-not $pd) { return 'n/a' }
        $txt = [string]$pd.HealthStatus
        try {
            $rc = $pd | Get-StorageReliabilityCounter -ErrorAction Stop
            if ($rc -and $rc.Temperature) { $txt += (", {0} C" -f $rc.Temperature) }
            if ($rc -and $null -ne $rc.Wear -and $rc.Wear -gt 0) { $txt += (", wear {0}%" -f $rc.Wear) }
        } catch { }
        return $txt
    } catch { return 'n/a' }
}

function Test-IsLaptop {
    try {
        if (Get-CimInstance -ClassName Win32_Battery -ErrorAction Stop) { return $true }
    } catch { }
    try {
        $ct = (Get-CimInstance -ClassName Win32_SystemEnclosure -ErrorAction Stop).ChassisTypes
        foreach ($c in @($ct)) { if (@(8,9,10,11,12,14,18,21,30,31,32) -contains [int]$c) { return $true } }
    } catch { }
    return $false
}

function Get-SystemProfile {
    $os = $null; $cs = $null
    try { $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop } catch { }
    try { $cs = Get-CimInstance -ClassName Win32_ComputerSystem  -ErrorAction Stop } catch { }

    $build = 0
    if ($os) { [int]::TryParse([string]$os.BuildNumber, [ref]$build) | Out-Null }

    $ramGB = 0
    if ($cs) { $ramGB = [math]::Round($cs.TotalPhysicalMemory / 1GB, 1) }

    $free = 0; $total = 0
    try {
        $dr = New-Object System.IO.DriveInfo($env:SystemDrive)
        $free  = [math]::Round($dr.AvailableFreeSpace / 1GB, 1)
        $total = [math]::Round($dr.TotalSize / 1GB, 1)
    } catch { }

    $uptime = 0
    if ($os -and $os.LastBootUpTime) { $uptime = [math]::Round(((Get-Date) - $os.LastBootUpTime).TotalDays, 1) }

    $name = 'Windows'
    if ($os) { $name = [string]$os.Caption }

    $isDomain = $false
    if ($cs) { $isDomain = [bool]$cs.PartOfDomain }

    [pscustomobject]@{
        Computer   = $env:COMPUTERNAME
        OSName     = $name
        Build      = $build
        IsWin11    = ($build -ge 22000)
        RamGB      = $ramGB
        Drive      = (Get-SystemDriveMediaType)
        DiskHealth = (Get-DiskHealthText)
        FreeGB     = $free
        TotalGB    = $total
        IsLaptop   = (Test-IsLaptop)
        IsDomain   = $isDomain
        UptimeDays = $uptime
    }
}

function Get-TopProcesses {
    param([int]$Count = 6)
    Get-Process -ErrorAction SilentlyContinue |
        Sort-Object WorkingSet64 -Descending |
        Select-Object -First $Count |
        ForEach-Object { [pscustomobject]@{ Name = $_.ProcessName; MB = [math]::Round($_.WorkingSet64 / 1MB) } }
}

function Get-ProtectKeywords {
    $f = Join-Path $script:ConfigDir 'protect-list.txt'
    $list = @()
    if (Test-Path -LiteralPath $f) {
        foreach ($l in (Get-Content -LiteralPath $f -ErrorAction SilentlyContinue)) {
            $t = $l.Trim()
            if ($t -and -not $t.StartsWith('#')) { $list += $t.ToLower() }
        }
    }
    return $list
}
