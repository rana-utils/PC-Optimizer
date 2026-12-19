# ==============================================================================
#  Engine.ps1  -  tracked changes (registry / services / tasks), cleanup,
#                 startup items, app removal, plan runner, undo
#  Every change is written to a journal (backups\journal-*.json) so it can be
#  rolled back later with "Undo".
# ==============================================================================

$script:FreedBytes   = 0
$script:Sys          = $null
$script:NeedExplorer = $false

# ------------------------------------------------------------------------------
#  Journal
# ------------------------------------------------------------------------------
function New-Journal {
    param([string]$Label = '')
    [ordered]@{
        Created  = (Get-Date).ToString('s')
        Computer = $env:COMPUTERNAME
        Label    = $Label
        Applied  = (New-Object System.Collections.ArrayList)
        Regs     = (New-Object System.Collections.ArrayList)
        Services = (New-Object System.Collections.ArrayList)
        Tasks    = (New-Object System.Collections.ArrayList)
        Notes    = [ordered]@{}
    }
}

function Save-Journal {
    param($J)
    Initialize-Folders
    $file = Join-Path $script:BackupDir ("journal-{0:yyyyMMdd-HHmmss}.json" -f (Get-Date))
    $J | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $file -Encoding UTF8
    return $file
}

function Get-JournalList {
    Initialize-Folders
    $out = @()
    foreach ($f in (Get-ChildItem -LiteralPath $script:BackupDir -Filter 'journal-*.json' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)) {
        $n = 0; $label = ''
        try {
            $j = Get-Content -Raw -LiteralPath $f.FullName | ConvertFrom-Json
            $n = @($j.Applied).Count + @($j.Regs).Count
            $label = [string]$j.Label
        } catch { }
        $out += [pscustomobject]@{
            File   = $f.FullName
            Name   = $f.Name
            When   = $f.LastWriteTime
            Items  = $n
            Label  = $label
            Undone = ($f.Name -like '*-undone.json')
        }
    }
    return $out
}

# ------------------------------------------------------------------------------
#  Registry
# ------------------------------------------------------------------------------
function Get-RegSnapshot {
    param([string]$Path, [string]$Name)
    $snap = [pscustomobject]@{ Path = $Path; Name = $Name; KeyExisted = $false; Exists = $false; Kind = ''; Value = $null }
    try {
        $k = Get-Item -LiteralPath $Path -ErrorAction Stop
        $snap.KeyExisted = $true
        $n = $Name
        if ($n -eq '(default)') { $n = '' }
        if ($k.GetValueNames() -contains $n) {
            $snap.Exists = $true
            $snap.Kind   = [string]$k.GetValueKind($n)
            $v = $k.GetValue($n, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
            if ($v -is [byte[]]) { $v = @($v | ForEach-Object { [int]$_ }) }
            $snap.Value = $v
        }
    } catch { }
    return $snap
}

function Set-RegTracked {
    param($Op, $J)
    $path = $Op.Path
    $name = $Op.Name
    $type = $Op.Type
    $val  = $Op.Value
    if (-not $type) { $type = 'DWord' }

    if ($script:IsDry) {
        Write-Log ("would set {0}  [{1}] = {2}" -f $path, $name, $val) 'DRY'
        return $true
    }

    $snap = Get-RegSnapshot -Path $path -Name $name
    $seen = $false
    foreach ($e in $J.Regs) { if ($e.Path -eq $path -and $e.Name -eq $name) { $seen = $true; break } }
    if (-not $seen) { [void]$J.Regs.Add($snap) }

    try {
        if (-not (Test-Path -LiteralPath $path)) { New-Item -Path $path -Force -ErrorAction Stop | Out-Null }
        if ($name -eq '(default)') {
            Set-ItemProperty -LiteralPath $path -Name '(default)' -Value $val -ErrorAction Stop
        } else {
            if ($type -eq 'Binary') { $val = [byte[]]$val }
            New-ItemProperty -LiteralPath $path -Name $name -Value $val -PropertyType $type -Force -ErrorAction Stop | Out-Null
        }
        return $true
    } catch {
        Write-Log ("registry write failed  {0} [{1}] : {2}" -f $path, $name, $_.Exception.Message) 'WARN'
        return $false
    }
}

# ------------------------------------------------------------------------------
#  Services
# ------------------------------------------------------------------------------
function Get-SvcStart {
    param([string]$Name)
    try {
        $k = Get-ItemProperty -LiteralPath ("HKLM:\SYSTEM\CurrentControlSet\Services\" + $Name) -ErrorAction Stop
        $d = 0
        if ($k.PSObject.Properties['DelayedAutostart']) { $d = [int]$k.DelayedAutostart }
        return [pscustomobject]@{ Start = [int]$k.Start; Delayed = $d }
    } catch { return $null }
}

function Set-ServiceTracked {
    param($Op, $J)
    $cur = Get-SvcStart -Name $Op.Name
    if ($null -eq $cur) { Write-Log ("service {0} not present on this PC - skipped" -f $Op.Name); return $false }
    $want = 3
    if ($Op.Start -eq 'Disabled')  { $want = 4 }
    if ($Op.Start -eq 'Automatic') { $want = 2 }
    if ($cur.Start -eq $want) { Write-Log ("service {0} already {1}" -f $Op.Name, $Op.Start); return $true }

    if ($script:IsDry) { Write-Log ("would set service {0} -> {1}" -f $Op.Name, $Op.Start) 'DRY'; return $true }

    $running = $false
    $svc = Get-Service -Name $Op.Name -ErrorAction SilentlyContinue
    if ($svc -and $svc.Status -eq 'Running') { $running = $true }

    $seen = $false
    foreach ($e in $J.Services) { if ($e.Name -eq $Op.Name) { $seen = $true; break } }
    if (-not $seen) {
        [void]$J.Services.Add([pscustomobject]@{ Name = $Op.Name; Start = $cur.Start; Delayed = $cur.Delayed; WasRunning = $running })
    }

    if ($Op.Start -eq 'Disabled' -and $running) {
        try { Stop-Service -Name $Op.Name -Force -ErrorAction Stop } catch { Write-Log ("could not stop {0}: {1}" -f $Op.Name, $_.Exception.Message) 'WARN' }
    }
    try {
        Set-Service -Name $Op.Name -StartupType $Op.Start -ErrorAction Stop
    } catch {
        try {
            Set-ItemProperty -LiteralPath ("HKLM:\SYSTEM\CurrentControlSet\Services\" + $Op.Name) -Name Start -Value $want -ErrorAction Stop
        } catch {
            Write-Log ("service {0} change failed: {1}" -f $Op.Name, $_.Exception.Message) 'WARN'
            return $false
        }
    }
    Write-Log ("service {0} -> {1}" -f $Op.Name, $Op.Start) 'OK'
    return $true
}

# ------------------------------------------------------------------------------
#  Scheduled tasks
# ------------------------------------------------------------------------------
function Split-TaskPath {
    param([string]$Full)
    $i = $Full.LastIndexOf('\')
    [pscustomobject]@{ Path = $Full.Substring(0, $i + 1); Name = $Full.Substring($i + 1) }
}

function Set-TaskTracked {
    param([string]$FullPath, $J)
    $p = Split-TaskPath $FullPath
    $t = $null
    try { $t = Get-ScheduledTask -TaskPath $p.Path -TaskName $p.Name -ErrorAction Stop } catch { }
    if (-not $t) { Write-Log ("task {0} not present - skipped" -f $FullPath); return }
    if ($t.State -eq 'Disabled') { Write-Log ("task {0} already disabled" -f $p.Name); return }
    if ($script:IsDry) { Write-Log ("would disable task {0}" -f $FullPath) 'DRY'; return }
    try {
        Disable-ScheduledTask -TaskPath $p.Path -TaskName $p.Name -ErrorAction Stop | Out-Null
        [void]$J.Tasks.Add([pscustomobject]@{ TaskPath = $p.Path; TaskName = $p.Name })
        Write-Log ("task disabled: {0}" -f $p.Name) 'OK'
    } catch { Write-Log ("task {0} could not be disabled: {1}" -f $p.Name, $_.Exception.Message) 'WARN' }
}

# ------------------------------------------------------------------------------
#  Cleanup targets
# ------------------------------------------------------------------------------
function Get-DirSize {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return 0 }
    $s = (Get-ChildItem -LiteralPath $Path -Recurse -Force -File -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum
    if ($s) { return [double]$s }
    return 0
}

function Remove-DirContents {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return }
    $full = $Path.TrimEnd('\')
    $blocked = @($env:SystemDrive, $env:SystemRoot, $env:USERPROFILE, $env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramData, ($env:SystemDrive + '\Users'))
    foreach ($b in $blocked) {
        if ($b -and ($full -ieq $b.TrimEnd('\'))) { Write-Log ("refusing to clean protected folder {0}" -f $Path) 'WARN'; return }
    }
    if ($full.Length -lt 10) { return }
    if (-not (Test-Path -LiteralPath $Path)) { return }
    foreach ($c in (Get-ChildItem -LiteralPath $Path -Force -ErrorAction SilentlyContinue)) {
        try { Remove-Item -LiteralPath $c.FullName -Recurse -Force -ErrorAction Stop } catch { }
    }
}

function Get-BrowserCacheDirs {
    $dirs = @()
    $patterns = @(
        "$env:LOCALAPPDATA\Google\Chrome\User Data\*\Cache",
        "$env:LOCALAPPDATA\Google\Chrome\User Data\*\Code Cache",
        "$env:LOCALAPPDATA\Google\Chrome\User Data\*\GPUCache",
        "$env:LOCALAPPDATA\Microsoft\Edge\User Data\*\Cache",
        "$env:LOCALAPPDATA\Microsoft\Edge\User Data\*\Code Cache",
        "$env:LOCALAPPDATA\Microsoft\Edge\User Data\*\GPUCache",
        "$env:LOCALAPPDATA\Mozilla\Firefox\Profiles\*\cache2"
    )
    foreach ($p in $patterns) {
        foreach ($d in (Get-Item -Path $p -ErrorAction SilentlyContinue)) { $dirs += $d.FullName }
    }
    return $dirs
}

function Get-CleanDirs {
    param([string]$Id)
    switch ($Id) {
        'UserTemp'     { return @($env:TEMP) }
        'WinTemp'      { return @("$env:SystemRoot\Temp") }
        'BrowserCache' { return (Get-BrowserCacheDirs) }
        'WER'          { return @("$env:LOCALAPPDATA\CrashDumps", "$env:ProgramData\Microsoft\Windows\WER\ReportArchive", "$env:ProgramData\Microsoft\Windows\WER\ReportQueue", "$env:SystemRoot\Minidump") }
        'WUCache'      { return @("$env:SystemRoot\SoftwareDistribution\Download") }
        'DOCache'      { return @("$env:SystemRoot\ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache", "$env:SystemRoot\SoftwareDistribution\DeliveryOptimization") }
        default        { return @() }
    }
}

function Get-CleanTargetSize {
    param([string]$Id)
    $total = 0
    switch ($Id) {
        'Thumbs' {
            $d = "$env:LOCALAPPDATA\Microsoft\Windows\Explorer"
            foreach ($f in (Get-ChildItem -LiteralPath $d -Filter 'thumbcache_*.db' -Force -ErrorAction SilentlyContinue)) { $total += $f.Length }
        }
        'Recycle' {
            $rb = Join-Path $env:SystemDrive '$Recycle.Bin'
            $total = Get-DirSize -Path $rb
        }
        'WER' {
            foreach ($d in (Get-CleanDirs -Id $Id)) { $total += Get-DirSize -Path $d }
            $m = "$env:SystemRoot\MEMORY.DMP"
            if (Test-Path -LiteralPath $m) { $total += (Get-Item -LiteralPath $m -Force).Length }
        }
        'Cleanmgr' { return 0 }
        'DISM'     { return 0 }
        default {
            foreach ($d in (Get-CleanDirs -Id $Id)) { $total += Get-DirSize -Path $d }
        }
    }
    return [double]$total
}

function Invoke-CleanTarget {
    param([string]$Id)
    $before = Get-CleanTargetSize -Id $Id

    if ($script:IsDry) {
        Write-Log ("would free about {0}  ({1})" -f (Format-Size $before), $Id) 'DRY'
        return $before
    }

    switch ($Id) {
        'BrowserCache' {
            foreach ($n in @('chrome','msedge','firefox')) {
                if (Get-Process -Name $n -ErrorAction SilentlyContinue) { Write-Log ("{0} is running - locked cache files will be skipped (close it for a full clean)" -f $n) 'WARN' }
            }
            foreach ($d in (Get-CleanDirs -Id $Id)) { Remove-DirContents -Path $d }
        }
        'WER' {
            foreach ($d in (Get-CleanDirs -Id $Id)) { Remove-DirContents -Path $d }
            $m = "$env:SystemRoot\MEMORY.DMP"
            if (Test-Path -LiteralPath $m) { try { Remove-Item -LiteralPath $m -Force -ErrorAction Stop } catch { } }
        }
        'Thumbs' {
            $d = "$env:LOCALAPPDATA\Microsoft\Windows\Explorer"
            foreach ($f in (Get-ChildItem -LiteralPath $d -Filter 'thumbcache_*.db' -Force -ErrorAction SilentlyContinue)) {
                try { Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Stop } catch { }
            }
        }
        'Recycle' {
            try { Clear-RecycleBin -DriveLetter ($env:SystemDrive.TrimEnd(':')) -Force -ErrorAction Stop } catch {
                Remove-DirContents -Path (Join-Path $env:SystemDrive '$Recycle.Bin')
            }
        }
        'WUCache' {
            $wasRunning = $false
            $s = Get-Service -Name wuauserv -ErrorAction SilentlyContinue
            if ($s -and $s.Status -eq 'Running') { $wasRunning = $true }
            try { Stop-Service -Name bits -Force -ErrorAction SilentlyContinue } catch { }
            try { Stop-Service -Name wuauserv -Force -ErrorAction SilentlyContinue } catch { }
            foreach ($d in (Get-CleanDirs -Id $Id)) { Remove-DirContents -Path $d }
            if ($wasRunning) { try { Start-Service -Name wuauserv -ErrorAction SilentlyContinue } catch { } }
        }
        'Cleanmgr' {
            $base = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches'
            $keys = @('Previous Installations','Update Cleanup','Temporary Setup Files','Old ChkDsk Files','Setup Log Files','Windows Upgrade Log Files','Windows Error Reporting Files')
            $set = @()
            foreach ($k in $keys) {
                $p = Join-Path $base $k
                if (Test-Path -LiteralPath $p) {
                    try { New-ItemProperty -LiteralPath $p -Name 'StateFlags9999' -Value 2 -PropertyType DWord -Force -ErrorAction Stop | Out-Null; $set += $p } catch { }
                }
            }
            Write-Log 'running Windows Disk Cleanup (cleanmgr) - this can take several minutes on HDD'
            try { Start-Process -FilePath "$env:SystemRoot\System32\cleanmgr.exe" -ArgumentList '/sagerun:9999' -Wait -WindowStyle Hidden } catch { Write-Log ("cleanmgr failed: {0}" -f $_.Exception.Message) 'WARN' }
            foreach ($p in $set) { try { Remove-ItemProperty -LiteralPath $p -Name 'StateFlags9999' -ErrorAction SilentlyContinue } catch { } }
        }
        'DISM' {
            Write-Log 'DISM component store cleanup started (slow on HDD, please wait)'
            $out = @(& "$env:SystemRoot\System32\dism.exe" /Online /Cleanup-Image /StartComponentCleanup 2>&1)
            foreach ($l in ($out | Where-Object { $_ -and ([string]$_).Trim().Length -gt 0 } | Select-Object -Last 3)) { Write-Log ([string]$l) }
        }
        default {
            foreach ($d in (Get-CleanDirs -Id $Id)) { Remove-DirContents -Path $d }
        }
    }

    $after = Get-CleanTargetSize -Id $Id
    $freed = [math]::Max(0, ($before - $after))
    $script:FreedBytes += $freed
    Write-Log ("{0}: freed {1}" -f $Id, (Format-Size $freed)) 'OK'
    return $freed
}

# ------------------------------------------------------------------------------
#  Startup items  (disable = same switch Task Manager uses, fully reversible)
# ------------------------------------------------------------------------------
function Test-StartupEnabled {
    param([string]$ApprovedPath, [string]$Name)
    try {
        $k = Get-Item -LiteralPath $ApprovedPath -ErrorAction Stop
        $v = $k.GetValue($Name)
        if ($v -is [byte[]] -and $v.Length -gt 0) { return (($v[0] -band 1) -eq 0) }
    } catch { }
    return $true
}

function Test-ProtectedItem {
    param([string]$Name, [string]$Command, $Keywords)
    $t = ("{0} {1}" -f $Name, $Command).ToLower()
    foreach ($k in $Keywords) { if ($t.Contains($k)) { return $true } }
    return $false
}

function Get-StartupItems {
    $items = New-Object System.Collections.ArrayList
    $kw = Get-ProtectKeywords
    $apprBase = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\'
    $apprUser = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\'
    $skip = @('PSPath','PSParentPath','PSChildName','PSDrive','PSProvider')

    $runKeys = @(
        @{ Where = 'Registry Run (user)';    Run = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run';             Appr = ($apprUser + 'Run') },
        @{ Where = 'Registry Run (all)';     Run = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run';             Appr = ($apprBase + 'Run') },
        @{ Where = 'Registry Run (32-bit)';  Run = 'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; Appr = ($apprBase + 'Run32') }
    )
    foreach ($d in $runKeys) {
        $props = $null
        try { $props = Get-ItemProperty -LiteralPath $d.Run -ErrorAction Stop } catch { continue }
        foreach ($p in $props.PSObject.Properties) {
            if ($skip -contains $p.Name) { continue }
            $cmd = [string]$p.Value
            [void]$items.Add([pscustomobject]@{
                Kind = 'Run'; Where = $d.Where; Name = $p.Name; Command = $cmd
                Enabled = (Test-StartupEnabled -ApprovedPath $d.Appr -Name $p.Name)
                Protected = (Test-ProtectedItem -Name $p.Name -Command $cmd -Keywords $kw)
                ApprovedPath = $d.Appr; TaskFull = ''
            })
        }
    }

    $folders = @(
        @{ Where = 'Startup folder (user)'; Dir = "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Startup";    Appr = ($apprUser + 'StartupFolder') },
        @{ Where = 'Startup folder (all)';  Dir = "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\StartUp"; Appr = ($apprBase + 'StartupFolder') }
    )
    foreach ($f in $folders) {
        if (-not (Test-Path -LiteralPath $f.Dir)) { continue }
        foreach ($file in (Get-ChildItem -LiteralPath $f.Dir -File -Force -ErrorAction SilentlyContinue)) {
            if ($file.Name -eq 'desktop.ini') { continue }
            $cmd = $file.FullName
            if ($file.Extension -eq '.lnk') {
                try { $cmd = (New-Object -ComObject WScript.Shell).CreateShortcut($file.FullName).TargetPath } catch { }
            }
            [void]$items.Add([pscustomobject]@{
                Kind = 'Folder'; Where = $f.Where; Name = $file.Name; Command = $cmd
                Enabled = (Test-StartupEnabled -ApprovedPath $f.Appr -Name $file.Name)
                Protected = (Test-ProtectedItem -Name $file.Name -Command $cmd -Keywords $kw)
                ApprovedPath = $f.Appr; TaskFull = ''
            })
        }
    }

    try {
        $tasks = Get-ScheduledTask -ErrorAction Stop | Where-Object { $_.TaskPath -notlike '\Microsoft\*' -and $_.State -ne 'Disabled' }
        foreach ($t in $tasks) {
            $names = @()
            foreach ($tr in $t.Triggers) { $names += [string]$tr.CimClass.CimClassName }
            $isStart = $false
            foreach ($n in $names) { if ($n -match 'Logon|Boot') { $isStart = $true } }
            if (-not $isStart) { continue }
            $cmd = ''
            $a = $t.Actions | Select-Object -First 1
            if ($a) { $cmd = ("{0} {1}" -f $a.Execute, $a.Arguments).Trim() }
            [void]$items.Add([pscustomobject]@{
                Kind = 'Task'; Where = 'Scheduled task (at logon/boot)'; Name = $t.TaskName; Command = $cmd
                Enabled = $true
                Protected = (Test-ProtectedItem -Name $t.TaskName -Command $cmd -Keywords $kw)
                ApprovedPath = ''; TaskFull = ($t.TaskPath + $t.TaskName)
            })
        }
    } catch { }

    return $items
}

function Disable-StartupItemTracked {
    param($Item, $J)
    if ($Item.Kind -eq 'Task') {
        Set-TaskTracked -FullPath $Item.TaskFull -J $J
        return
    }
    $b = New-Object byte[] 12
    $b[0] = 3
    $ft = [BitConverter]::GetBytes((Get-Date).ToFileTime())
    [Array]::Copy($ft, 0, $b, 4, 8)
    $op = @{ Path = $Item.ApprovedPath; Name = $Item.Name; Type = 'Binary'; Value = $b }
    if (Set-RegTracked -Op $op -J $J) { Write-Log ("startup disabled: {0}" -f $Item.Name) 'OK' }
}

# ------------------------------------------------------------------------------
#  App removal
# ------------------------------------------------------------------------------
function Remove-AppPackages {
    param([string[]]$Ids, $J)
    if (-not $Ids -or $Ids.Count -eq 0) { return }
    Write-Log 'reading installed apps (takes a few seconds) ...'
    $all  = @(Get-AppxPackage -AllUsers -ErrorAction SilentlyContinue)
    $prov = @(Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue)
    $removed = @()
    foreach ($id in $Ids) {
        $pk = @($all | Where-Object { ($_.Name -eq $id -or $_.Name -like ($id + '.*')) -and -not $_.NonRemovable })
        $pv = @($prov | Where-Object { $_.DisplayName -eq $id -or $_.DisplayName -like ($id + '.*') })
        if ($pk.Count -eq 0 -and $pv.Count -eq 0) { continue }
        if ($script:IsDry) { Write-Log ("would remove app {0}" -f $id) 'DRY'; continue }
        foreach ($p in $pk) {
            try { Remove-AppxPackage -Package $p.PackageFullName -AllUsers -ErrorAction Stop }
            catch {
                try { Remove-AppxPackage -Package $p.PackageFullName -ErrorAction Stop }
                catch { Write-Log ("could not remove {0}: {1}" -f $p.Name, $_.Exception.Message) 'WARN' }
            }
        }
        foreach ($p in $pv) {
            try { Remove-AppxProvisionedPackage -Online -PackageName $p.PackageName -ErrorAction Stop | Out-Null } catch { }
        }
        Write-Log ("app removed: {0}" -f $id) 'OK'
        $removed += $id
    }
    if ($removed.Count -gt 0) { $J.Notes['RemovedApps'] = ($removed -join ', ') }
}

# ------------------------------------------------------------------------------
#  Restore point
# ------------------------------------------------------------------------------
function New-SafeRestorePoint {
    if ($script:IsDry) { Write-Log 'would create a System Restore point' 'DRY'; return }
    $k = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
    $old = $null
    try {
        $old = (Get-ItemProperty -LiteralPath $k -Name SystemRestorePointCreationFrequency -ErrorAction SilentlyContinue).SystemRestorePointCreationFrequency
        New-ItemProperty -LiteralPath $k -Name SystemRestorePointCreationFrequency -Value 0 -PropertyType DWord -Force -ErrorAction SilentlyContinue | Out-Null
        Checkpoint-Computer -Description ("PC-Optimizer {0:yyyy-MM-dd HH:mm}" -f (Get-Date)) -RestorePointType MODIFY_SETTINGS -ErrorAction Stop
        Write-Log 'System Restore point created' 'OK'
    } catch {
        Write-Log ("Restore point not created ({0}). Changes are still undoable from the Backups page." -f $_.Exception.Message) 'WARN'
    } finally {
        try {
            if ($null -eq $old) { Remove-ItemProperty -LiteralPath $k -Name SystemRestorePointCreationFrequency -ErrorAction SilentlyContinue }
            else { New-ItemProperty -LiteralPath $k -Name SystemRestorePointCreationFrequency -Value $old -PropertyType DWord -Force -ErrorAction SilentlyContinue | Out-Null }
        } catch { }
    }
}

# ------------------------------------------------------------------------------
#  Tweak runner
# ------------------------------------------------------------------------------
function Test-TweakApplicable {
    param($T)
    if ($T.MinBuild -gt 0 -and $script:Sys.Build -lt $T.MinBuild) { return $false }
    if ($T.MaxBuild -gt 0 -and $script:Sys.Build -gt $T.MaxBuild) { return $false }
    if ($T.When) {
        try { if (-not (& $T.When)) { return $false } } catch { return $false }
    }
    return $true
}

function Invoke-Tweak {
    param($T, $J)
    $ok = $true
    foreach ($r in $T.Reg)   { if (-not (Set-RegTracked -Op $r -J $J)) { $ok = $false } }
    foreach ($s in $T.Svc)   { [void](Set-ServiceTracked -Op $s -J $J) }
    foreach ($t in $T.Tasks) { Set-TaskTracked -FullPath $t -J $J }
    if ($T.Action) {
        if ($script:IsDry -and -not $T.DryAware) {
            Write-Log ("would run: {0}" -f $T.Name) 'DRY'
        } else {
            try { & $T.Action $J } catch { Write-Log ("failed: {0}" -f $_.Exception.Message) 'ERROR'; $ok = $false }
        }
    }
    if (-not $script:IsDry -and $ok) {
        [void]$J.Applied.Add($T.Id)
        if ($T.Explorer) { $script:NeedExplorer = $true }
    }
    return $ok
}

function Invoke-Plan {
    param($Plan)
    $script:IsDry = [bool]$Plan.DryRun
    [void](Set-LogFile -Path $Plan.LogFile)
    $script:FreedBytes = 0
    $script:NeedExplorer = $false
    if (-not $script:Sys) { $script:Sys = Get-SystemProfile }
    $sys = $script:Sys

    Write-Log ("=== PC-Optimizer on {0} | {1} (build {2}) | RAM {3} GB | disk {4} ===" -f $sys.Computer, $sys.OSName, $sys.Build, $sys.RamGB, $sys.Drive) 'STEP'
    if ($script:IsDry) { Write-Log 'DRY RUN - nothing will be changed' 'DRY' }

    $ids   = @($Plan.Ids     | Where-Object { $_ })
    $stup  = @($Plan.Startup | Where-Object { $_ })
    $apps  = @($Plan.Apps    | Where-Object { $_ })
    $queue = @()
    foreach ($t in $script:Tweaks) { if ($ids -contains $t.Id) { $queue += $t } }
    $total = $queue.Count + $stup.Count
    if ($apps.Count -gt 0) { $total++ }
    if ($total -eq 0) { Write-Log 'nothing selected' 'WARN'; Write-Log '=== DONE ===' 'OK'; return }

    $freeBefore = $script:Sys.FreeGB
    $J = New-Journal -Label $Plan.Label

    if ($Plan.RestorePoint) { New-SafeRestorePoint }

    $n = 0; $fail = 0
    foreach ($t in $queue) {
        $n++
        Write-Log ("[{0}/{1}] {2}" -f $n, $total, $t.Name) 'STEP'
        if (-not (Test-TweakApplicable -T $t)) { Write-Log 'not applicable on this PC - skipped'; continue }
        if (-not (Invoke-Tweak -T $t -J $J)) { $fail++ }
    }
    foreach ($s in $stup) {
        $n++
        Write-Log ("[{0}/{1}] startup item: {2}" -f $n, $total, $s.Name) 'STEP'
        if ($script:IsDry) { Write-Log ("would disable startup item {0}" -f $s.Name) 'DRY' }
        else { Disable-StartupItemTracked -Item $s -J $J }
    }
    if ($apps.Count -gt 0) {
        $n++
        Write-Log ("[{0}/{1}] removing {2} selected app(s)" -f $n, $total, $apps.Count) 'STEP'
        Remove-AppPackages -Ids $apps -J $J
    }

    if (-not $script:IsDry) {
        if ($script:NeedExplorer) {
            Write-Log 'restarting Windows Explorer to apply visual / taskbar changes ...'
            try { Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue } catch { }
        }
        $jf = Save-Journal -J $J
        Write-Log ("undo journal saved: {0}" -f (Split-Path -Leaf $jf)) 'OK'
        try {
            $dr = New-Object System.IO.DriveInfo($env:SystemDrive)
            $freeAfter = [math]::Round($dr.AvailableFreeSpace / 1GB, 1)
            Write-Log ("free space on {0}: {1} GB -> {2} GB   (cleanup freed {3})" -f $env:SystemDrive, $freeBefore, $freeAfter, (Format-Size $script:FreedBytes)) 'OK'
        } catch { }
        Write-Log 'Some changes (services, animations, power) need a sign-out or restart to fully apply.' 'INFO'
    }
    if ($fail -gt 0) { Write-Log ("{0} item(s) had warnings - see log above" -f $fail) 'WARN' }
    Write-Log '=== DONE ===' 'OK'
}

# ------------------------------------------------------------------------------
#  Undo
# ------------------------------------------------------------------------------
function Invoke-Undo {
    param([string]$File, [string]$LogFile)
    $script:IsDry = $false
    [void](Set-LogFile -Path $LogFile)
    if (-not (Test-Path -LiteralPath $File)) { Write-Log ("journal not found: {0}" -f $File) 'ERROR'; return }
    Write-Log ("=== UNDO  {0} ===" -f (Split-Path -Leaf $File)) 'STEP'
    $J = Get-Content -Raw -LiteralPath $File | ConvertFrom-Json

    $regs = @($J.Regs)
    [array]::Reverse($regs)
    foreach ($r in $regs) {
        try {
            if ($r.Exists) {
                $val = $r.Value
                if ($r.Kind -eq 'Binary') { $val = [byte[]]@($val) }
                if ($r.Name -eq '(default)') { Set-ItemProperty -LiteralPath $r.Path -Name '(default)' -Value $val -ErrorAction Stop }
                else { New-ItemProperty -LiteralPath $r.Path -Name $r.Name -Value $val -PropertyType $r.Kind -Force -ErrorAction Stop | Out-Null }
            } else {
                if ($r.Name -ne '(default)') { Remove-ItemProperty -LiteralPath $r.Path -Name $r.Name -ErrorAction SilentlyContinue }
                if (-not $r.KeyExisted) {
                    $k = Get-Item -LiteralPath $r.Path -ErrorAction SilentlyContinue
                    if ($k -and $k.ValueCount -eq 0 -and $k.SubKeyCount -eq 0) { Remove-Item -LiteralPath $r.Path -Force -ErrorAction SilentlyContinue }
                }
            }
        } catch { Write-Log ("could not restore {0} [{1}]: {2}" -f $r.Path, $r.Name, $_.Exception.Message) 'WARN' }
    }
    Write-Log ("{0} registry value(s) restored" -f $regs.Count) 'OK'

    foreach ($s in @($J.Services)) {
        $mode = 'Manual'
        if ($s.Start -eq 2) { $mode = 'Automatic' }
        if ($s.Start -eq 4) { $mode = 'Disabled' }
        try { Set-Service -Name $s.Name -StartupType $mode -ErrorAction Stop }
        catch { try { Set-ItemProperty -LiteralPath ("HKLM:\SYSTEM\CurrentControlSet\Services\" + $s.Name) -Name Start -Value $s.Start -ErrorAction Stop } catch { } }
        if ($s.Start -eq 2 -and $s.Delayed -eq 1) { & sc.exe config $s.Name start= delayed-auto | Out-Null }
        if ($s.WasRunning -and $mode -ne 'Disabled') { try { Start-Service -Name $s.Name -ErrorAction SilentlyContinue } catch { } }
        Write-Log ("service {0} -> {1}" -f $s.Name, $mode) 'OK'
    }

    foreach ($t in @($J.Tasks)) {
        try { Enable-ScheduledTask -TaskPath $t.TaskPath -TaskName $t.TaskName -ErrorAction Stop | Out-Null; Write-Log ("task enabled: {0}" -f $t.TaskName) 'OK' } catch { }
    }

    $applied = @($J.Applied)
    [array]::Reverse($applied)
    foreach ($id in $applied) {
        foreach ($t in $script:Tweaks) {
            if ($t.Id -eq $id -and $t.Undo) {
                try { & $t.Undo $J; Write-Log ("reverted: {0}" -f $t.Name) 'OK' } catch { Write-Log ("could not revert {0}: {1}" -f $t.Name, $_.Exception.Message) 'WARN' }
            }
        }
    }

    if ($J.Notes -and $J.Notes.RemovedApps) { Write-Log 'Removed apps cannot be restored here - reinstall them from Microsoft Store if needed.' 'INFO' }

    try {
        $new = $File -replace '\.json$', '-undone.json'
        if ($File -notlike '*-undone.json') { Rename-Item -LiteralPath $File -NewName (Split-Path -Leaf $new) -ErrorAction SilentlyContinue }
    } catch { }
    Write-Log 'Undo finished. Sign out / restart to fully apply.' 'OK'
    Write-Log '=== DONE ===' 'OK'
}

# ------------------------------------------------------------------------------
#  Presets
# ------------------------------------------------------------------------------
function Get-PresetLevel {
    param([string]$Preset)
    switch ($Preset) {
        'OfficeSafe'  { return 1 }
        'Performance' { return 2 }
        'Aggressive'  { return 3 }
        default       { return 1 }
    }
}

function New-PresetPlan {
    param([string]$Preset, [switch]$WithStartup, [switch]$DryRunPlan, [bool]$RestorePoint = $true, [string]$LogFile)
    $lvl = Get-PresetLevel -Preset $Preset
    $ids = @()
    foreach ($t in $script:Tweaks) {
        if ($t.Level -ge 1 -and $t.Level -le $lvl -and (Test-TweakApplicable -T $t)) { $ids += $t.Id }
    }
    $apps = @()
    if ($lvl -ge 2) { foreach ($a in $script:AppCatalog) { if ($a.Default) { $apps += $a.Id } } }
    $stup = @()
    if ($WithStartup) {
        foreach ($s in (Get-StartupItems)) { if ($s.Enabled -and -not $s.Protected -and $s.Kind -ne 'Task') { $stup += $s } }
    }
    return [pscustomobject]@{
        Label = $Preset; DryRun = [bool]$DryRunPlan; RestorePoint = $RestorePoint
        LogFile = $LogFile; Ids = $ids; Startup = $stup; Apps = $apps
    }
}
