# ==============================================================================
#  Catalog.ps1  -  every tweak the tool knows about
#
#  Level:  1 = Safe (OfficeSafe preset and up)
#          2 = Moderate (Performance preset and up)
#          3 = Aggressive (Aggressive preset only)
#          0 = Optional / personal preference (never auto-selected)
# ==============================================================================

$script:Tweaks = New-Object System.Collections.ArrayList

function RegOp {
    param([string]$Path, [string]$Name, $Value, [string]$Type = 'DWord')
    return @{ Path = $Path; Name = $Name; Value = $Value; Type = $Type }
}
function SvcOp {
    param([string]$Name, [string]$Start = 'Disabled')
    return @{ Name = $Name; Start = $Start }
}

function Add-Tweak {
    param(
        [Parameter(Mandatory)][string]$Id,
        [Parameter(Mandatory)][string]$Category,
        [Parameter(Mandatory)][string]$Name,
        [string]$Desc = '',
        [int]$Level = 1,
        $Reg = @(), $Svc = @(), $Tasks = @(),
        [scriptblock]$Action, [scriptblock]$Undo, [scriptblock]$When,
        [int]$MinBuild = 0, [int]$MaxBuild = 0,
        [switch]$Long, [switch]$DryAware, [switch]$Explorer
    )
    [void]$script:Tweaks.Add([pscustomobject]@{
        Id = $Id; Category = $Category; Name = $Name; Desc = $Desc; Level = $Level
        Reg = @($Reg); Svc = @($Svc); Tasks = @($Tasks)
        Action = $Action; Undo = $Undo; When = $When
        MinBuild = $MinBuild; MaxBuild = $MaxBuild
        Long = [bool]$Long; DryAware = [bool]$DryAware; Explorer = [bool]$Explorer
    })
}

function Get-RiskText {
    param([int]$Level)
    switch ($Level) { 1 { 'Safe' } 2 { 'Moderate' } 3 { 'Aggressive' } default { 'Optional' } }
}

$script:Pages = @(
    @{ Key = 'Cleanup';  Title = 'Cleanup (temp / junk)';           Cats = @('Cleanup') },
    @{ Key = 'Services'; Title = 'Services';                        Cats = @('Services') },
    @{ Key = 'Startup';  Title = 'Startup && Background';           Cats = @('Startup') },
    @{ Key = 'Visual';   Title = 'Animations && Visual Effects';    Cats = @('Visual') },
    @{ Key = 'Power';    Title = 'Power && Disk';                   Cats = @('Power') },
    @{ Key = 'Privacy';  Title = 'Privacy, AI && Gaming';           Cats = @('Privacy', 'AI', 'Gaming') },
    @{ Key = 'WinUI';    Title = 'Windows UI (Taskbar/Start/Explorer)'; Cats = @('Taskbar', 'Start', 'Explorer', 'System', 'MultiTask', 'Update') }
)

# ------------------------------------------------------------------------------
#  CLEANUP
# ------------------------------------------------------------------------------
Add-Tweak -Id CLN_UserTemp -Category Cleanup -Level 1 -DryAware -Name 'User temp files' `
    -Desc 'Files in %TEMP% of the current user' `
    -Action { param($J) [void](Invoke-CleanTarget -Id 'UserTemp') }

Add-Tweak -Id CLN_WinTemp -Category Cleanup -Level 1 -DryAware -Name 'Windows temp folder' `
    -Desc 'C:\Windows\Temp' `
    -Action { param($J) [void](Invoke-CleanTarget -Id 'WinTemp') }

Add-Tweak -Id CLN_Browser -Category Cleanup -Level 1 -DryAware -Name 'Browser cache (Chrome, Edge, Firefox)' `
    -Desc 'Cache only - passwords, bookmarks and history are NOT touched. Close browsers first.' `
    -Action { param($J) [void](Invoke-CleanTarget -Id 'BrowserCache') }

Add-Tweak -Id CLN_WER -Category Cleanup -Level 1 -DryAware -Name 'Crash dumps and error reports' `
    -Desc 'CrashDumps, Minidump, MEMORY.DMP, WER report queue' `
    -Action { param($J) [void](Invoke-CleanTarget -Id 'WER') }

Add-Tweak -Id CLN_Thumbs -Category Cleanup -Level 2 -DryAware -Name 'Thumbnail cache' `
    -Desc 'Explorer rebuilds it automatically (first folder open is a bit slower)' `
    -Action { param($J) [void](Invoke-CleanTarget -Id 'Thumbs') }

Add-Tweak -Id CLN_Recycle -Category Cleanup -Level 2 -DryAware -Name 'Empty Recycle Bin' `
    -Desc 'Permanently deletes files currently in the Recycle Bin' `
    -Action { param($J) [void](Invoke-CleanTarget -Id 'Recycle') }

Add-Tweak -Id CLN_WUCache -Category Cleanup -Level 2 -DryAware -Name 'Windows Update download cache' `
    -Desc 'SoftwareDistribution\Download - Windows re-downloads only if needed' `
    -Action { param($J) [void](Invoke-CleanTarget -Id 'WUCache') }

Add-Tweak -Id CLN_DOCache -Category Cleanup -Level 2 -DryAware -Name 'Delivery Optimization cache' `
    -Desc 'Peer-to-peer update cache' `
    -Action { param($J) [void](Invoke-CleanTarget -Id 'DOCache') }

Add-Tweak -Id CLN_Cleanmgr -Category Cleanup -Level 3 -Long -DryAware -Name 'Windows.old and old setup files (Disk Cleanup)' `
    -Desc 'Removes previous Windows installation and update leftovers. You cannot roll back to the old Windows after this.' `
    -Action { param($J) [void](Invoke-CleanTarget -Id 'Cleanmgr') }

Add-Tweak -Id CLN_DISM -Category Cleanup -Level 3 -Long -DryAware -Name 'Component store cleanup (DISM)' `
    -Desc 'DISM StartComponentCleanup - frees WinSxS space, slow on HDD (10-30 min)' `
    -Action { param($J) [void](Invoke-CleanTarget -Id 'DISM') }

# ------------------------------------------------------------------------------
#  SERVICES
# ------------------------------------------------------------------------------
Add-Tweak -Id SVC_SysMain -Category Services -Level 1 -Name 'SysMain (Superfetch)' `
    -Desc 'Most common cause of 100% disk usage on HDD. Disabling is recommended for HDD + low RAM.' `
    -Svc (SvcOp 'SysMain')

Add-Tweak -Id SVC_DiagTrack -Category Services -Level 1 -Name 'Connected User Experiences and Telemetry (DiagTrack)' `
    -Desc 'Telemetry uploader, background disk and network use' `
    -Svc @((SvcOp 'DiagTrack'), (SvcOp 'dmwappushservice'))

Add-Tweak -Id SVC_Xbox -Category Services -Level 1 -Name 'Xbox services (4)' `
    -Desc 'XblAuthManager, XblGameSave, XboxNetApiSvc, XboxGipSvc - useless on office PCs' `
    -Svc @((SvcOp 'XblAuthManager'), (SvcOp 'XblGameSave'), (SvcOp 'XboxNetApiSvc'), (SvcOp 'XboxGipSvc'))

Add-Tweak -Id SVC_Maps -Category Services -Level 1 -Name 'Downloaded Maps Manager (MapsBroker)' `
    -Desc 'Only needed by the Maps app' -Svc (SvcOp 'MapsBroker')

Add-Tweak -Id SVC_Retail -Category Services -Level 1 -Name 'Retail Demo Service' `
    -Desc 'Shop demo mode' -Svc (SvcOp 'RetailDemo')

Add-Tweak -Id SVC_Fax -Category Services -Level 1 -Name 'Fax' `
    -Desc 'Windows Fax and Scan fax service (scanner service WIA is NOT touched)' -Svc (SvcOp 'Fax')

Add-Tweak -Id SVC_RemoteReg -Category Services -Level 1 -Name 'Remote Registry' `
    -Desc 'Security: nobody should edit this PC registry remotely' -Svc (SvcOp 'RemoteRegistry')

Add-Tweak -Id SVC_AIFabric -Category Services -Level 1 -MinBuild 22621 -Name 'Windows AI Fabric service' `
    -Desc 'Set to Manual so it does not start with Windows (Win11 22H2+)' -Svc (SvcOp 'WSAIFabricSvc' 'Manual')

Add-Tweak -Id SVC_WER -Category Services -Level 2 -Name 'Windows Error Reporting' `
    -Desc 'Stops crash report uploads' -Svc (SvcOp 'WerSvc')

Add-Tweak -Id SVC_WSearch -Category Services -Level 2 -Name 'Windows Search (indexing)' `
    -Desc 'Big HDD relief. Trade-off: Start/Explorer/Outlook search becomes slower.' -Svc (SvcOp 'WSearch')

Add-Tweak -Id SVC_Geo -Category Services -Level 2 -Name 'Geolocation service' `
    -Desc 'Location access for apps' -Svc (SvcOp 'lfsvc')

Add-Tweak -Id SVC_DiagHub -Category Services -Level 2 -Name 'Diagnostics Hub collector' `
    -Desc 'Diagnostics data collector' -Svc (SvcOp 'diagnosticshub.standardcollector.service')

Add-Tweak -Id SVC_Misc -Category Services -Level 2 -Name 'Phone, Wallet, Hotspot, Payments services' `
    -Desc 'PhoneSvc, WalletService, icssvc (Mobile Hotspot), SEMgrSvc - not used on office desktops' `
    -Svc @((SvcOp 'PhoneSvc'), (SvcOp 'WalletService'), (SvcOp 'icssvc'), (SvcOp 'SEMgrSvc'))

Add-Tweak -Id SVC_TrkWks -Category Services -Level 3 -Name 'Distributed Link Tracking Client' `
    -Desc 'Tracks moved shortcuts on NTFS/network shares. Leave ON if your office uses DFS or old shortcuts.' `
    -Svc (SvcOp 'TrkWks')

# ------------------------------------------------------------------------------
#  STARTUP & BACKGROUND  (individual startup programs: see the Startup page list)
# ------------------------------------------------------------------------------
Add-Tweak -Id STA_Delay -Category Startup -Level 1 -Name 'Remove startup app delay' `
    -Desc 'Windows waits ~10 s before launching startup apps - this removes the wait' `
    -Reg @((RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Serialize' 'StartupDelayInMSec' 0),
           (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Serialize' 'WaitForIdleState' 0))

Add-Tweak -Id STA_BgApps -Category Startup -Level 1 -Name 'Stop Store apps running in background' `
    -Desc 'Saves RAM and disk (current user)' `
    -Reg @((RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' 'GlobalUserDisabled' 1),
           (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'BackgroundAppGlobalToggle' 0))

Add-Tweak -Id STA_Tasks -Category Startup -Level 2 -Name 'Telemetry scheduled tasks (Compatibility Appraiser, CEIP ...)' `
    -Desc 'These tasks hammer the HDD after boot and after updates' `
    -Tasks @('\Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser',
             '\Microsoft\Windows\Application Experience\ProgramDataUpdater',
             '\Microsoft\Windows\Customer Experience Improvement Program\Consolidator',
             '\Microsoft\Windows\Customer Experience Improvement Program\UsbCeip',
             '\Microsoft\Windows\Windows Error Reporting\QueueReporting',
             '\Microsoft\Windows\DiskDiagnostic\Microsoft-Windows-DiskDiagnosticDataCollector')

Add-Tweak -Id STA_FastStartup -Category Startup -Level 2 -Name 'Turn off Fast Startup (hybrid boot)' `
    -Desc 'Fixes odd hangs after Shut down. Boot on HDD may take a few seconds longer.' `
    -Reg (RegOp 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' 'HiberbootEnabled' 0)

Add-Tweak -Id STA_BgPolicy -Category Startup -Level 3 -Name 'Block all Store apps in background (policy)' `
    -Desc 'Machine-wide policy LetAppsRunInBackground = Force deny' `
    -Reg (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy' 'LetAppsRunInBackground' 2)

# ------------------------------------------------------------------------------
#  ANIMATIONS & VISUAL EFFECTS
# ------------------------------------------------------------------------------
Add-Tweak -Id VIS_Preset -Category Visual -Level 1 -Explorer -Name 'Visual effects: best performance (keeps ClearType + thumbnails)' `
    -Desc 'Turns off window/menu/taskbar animations, fades, shadows. Needs sign-out to fully apply.' `
    -Reg @((RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects' 'VisualFXSetting' 2),
           (RegOp 'HKCU:\Control Panel\Desktop' 'UserPreferencesMask' @(0x90,0x12,0x03,0x80,0x10,0x00,0x00,0x00) 'Binary'),
           (RegOp 'HKCU:\Control Panel\Desktop' 'FontSmoothing' '2' 'String'),
           (RegOp 'HKCU:\Control Panel\Desktop\WindowMetrics' 'MinAnimate' '0' 'String'),
           (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'TaskbarAnimations' 0),
           (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'ListviewAlphaSelect' 0),
           (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'ListviewShadow' 0),
           (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'IconsOnly' 0),
           (RegOp 'HKCU:\Software\Microsoft\Windows\DWM' 'EnableAeroPeek' 0),
           (RegOp 'HKCU:\Software\Microsoft\Windows\DWM' 'AlwaysHibernateThumbnails' 0))

Add-Tweak -Id VIS_Transparency -Category Visual -Level 1 -Explorer -Name 'Turn off transparency effects' `
    -Desc 'Acrylic/Mica blur costs GPU and RAM, noticeable on old PCs' `
    -Reg (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'EnableTransparency' 0)

Add-Tweak -Id VIS_MenuDelay -Category Visual -Level 1 -Name 'Instant menus (no menu show delay)' `
    -Desc 'MenuShowDelay = 0 so menus open immediately' `
    -Reg (RegOp 'HKCU:\Control Panel\Desktop' 'MenuShowDelay' '0' 'String')

Add-Tweak -Id VIS_FastShutdown -Category Visual -Level 2 -Name 'Faster sign-out / shutdown (2 s app timeout)' `
    -Desc 'Hung apps are closed after 2 seconds instead of 5-20 s' `
    -Reg @((RegOp 'HKCU:\Control Panel\Desktop' 'WaitToKillAppTimeout' '2000' 'String'),
           (RegOp 'HKCU:\Control Panel\Desktop' 'HungAppTimeout' '2000' 'String'),
           (RegOp 'HKLM:\SYSTEM\CurrentControlSet\Control' 'WaitToKillServiceTimeout' '2000' 'String'))

Add-Tweak -Id VIS_Dark -Category Visual -Level 0 -Explorer -Name 'Dark mode for system and apps' `
    -Desc 'Personal preference' `
    -Reg @((RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'AppsUseLightTheme' 0),
           (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'SystemUsesLightTheme' 0))

Add-Tweak -Id VIS_Spotlight -Category Visual -Level 0 -Name 'Turn off Windows Spotlight on desktop' `
    -Desc 'Stops spotlight wallpaper collection' `
    -Reg (RegOp 'HKCU:\Software\Policies\Microsoft\Windows\CloudContent' 'DisableSpotlightCollectionOnDesktop' 1)

# ------------------------------------------------------------------------------
#  POWER & DISK
# ------------------------------------------------------------------------------
Add-Tweak -Id PWR_LastAccess -Category Power -Level 1 -Name 'Stop NTFS last-access timestamp writes' `
    -Desc 'Fewer tiny disk writes - helps HDD (fsutil disablelastaccess)' `
    -Action {
        param($J)
        $q = (& fsutil.exe behavior query disablelastaccess) -join ' '
        if ($q -match '=\s*(\d)') { $J.Notes['PrevLastAccess'] = $Matches[1] }
        & fsutil.exe behavior set disablelastaccess 1 | Out-Null
        Write-Log 'NTFS last-access updates disabled' 'OK'
    } `
    -Undo {
        param($J)
        $v = $J.Notes.PrevLastAccess
        if (-not $v) { $v = 2 }
        & fsutil.exe behavior set disablelastaccess $v | Out-Null
    }

Add-Tweak -Id PWR_DiskNever -Category Power -Level 1 -When { -not $script:Sys.IsLaptop } -Name 'Never spin down the hard disk (plugged in)' `
    -Desc 'Prevents the freeze when the HDD wakes up after idle' `
    -Action {
        param($J)
        $out = (& powercfg.exe /query SCHEME_CURRENT SUB_DISK DISKIDLE) -join ' '
        if ($out -match 'Current AC Power Setting Index:\s*0x([0-9a-fA-F]+)') {
            $J.Notes['PrevDiskTimeoutMin'] = [int]([Convert]::ToInt32($Matches[1], 16) / 60)
        }
        & powercfg.exe /change disk-timeout-ac 0 | Out-Null
        Write-Log 'disk timeout (AC) set to Never' 'OK'
    } `
    -Undo {
        param($J)
        $m = $J.Notes.PrevDiskTimeoutMin
        if ($null -eq $m) { $m = 20 }
        & powercfg.exe /change disk-timeout-ac $m | Out-Null
    }

Add-Tweak -Id PWR_PageFile -Category Power -Level 1 -Name 'Make sure pagefile is system managed' `
    -Desc 'Important with 8 GB RAM - a broken fixed pagefile causes hangs. Needs restart.' `
    -When { try { -not (Get-CimInstance -ClassName Win32_ComputerSystem).AutomaticManagedPagefile } catch { $false } } `
    -Action {
        param($J)
        $cs = Get-CimInstance -ClassName Win32_ComputerSystem
        Set-CimInstance -InputObject $cs -Property @{ AutomaticManagedPagefile = $true } -ErrorAction Stop
        Write-Log 'pagefile set to system managed (restart needed)' 'OK'
    }

Add-Tweak -Id PWR_HighPerf -Category Power -Level 2 -When { -not $script:Sys.IsLaptop } -Name 'High Performance power plan (desktops only)' `
    -Desc 'Stops CPU from sleeping between tasks. Slightly more power use.' `
    -Action {
        param($J)
        $cur = (& powercfg.exe /getactivescheme) -join ' '
        if ($cur -match '([0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12})') { $J.Notes['PrevPowerScheme'] = $Matches[1] }
        $hp = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
        & powercfg.exe /setactive $hp 2>$null
        if ($LASTEXITCODE -ne 0) {
            $dup = (& powercfg.exe /duplicatescheme $hp 2>&1) -join ' '
            if ($dup -match '([0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12})') { & powercfg.exe /setactive $Matches[1] }
            else { Write-Log 'High Performance plan not available on this PC' 'WARN'; return }
        }
        Write-Log 'power plan: High Performance' 'OK'
    } `
    -Undo {
        param($J)
        $g = $J.Notes.PrevPowerScheme
        if ($g) { & powercfg.exe /setactive $g }
    }

Add-Tweak -Id PWR_Hibernate -Category Power -Level 2 -When { -not $script:Sys.IsLaptop } -Name 'Turn off hibernation (frees 3-6 GB)' `
    -Desc 'Deletes hiberfil.sys. Fast Startup also stops working. Desktops only.' `
    -Action {
        param($J)
        $on = 0
        try { $on = [int](Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' -Name HibernateEnabled -ErrorAction Stop).HibernateEnabled } catch { }
        $J.Notes['HibernateWasOn'] = $on
        & powercfg.exe -h off
        Write-Log 'hibernation off' 'OK'
    } `
    -Undo {
        param($J)
        if ($J.Notes.HibernateWasOn -eq 1) { & powercfg.exe -h on }
    }

Add-Tweak -Id PWR_Optimize -Category Power -Level 3 -Long -Name 'Defragment HDD / TRIM SSD (auto-detects drive type)' `
    -Desc 'HDD: full defrag (20-60 min). SSD: retrim only. Unknown drive type: skipped.' `
    -Action {
        param($J)
        $dl = $env:SystemDrive.TrimEnd(':')
        if ($script:Sys.Drive -eq 'HDD') {
            Write-Log 'defragmenting system drive (HDD) - please wait ...'
            Optimize-Volume -DriveLetter $dl -Defrag -ErrorAction Stop | Out-Null
            Write-Log 'defrag finished' 'OK'
        } elseif ($script:Sys.Drive -eq 'SSD') {
            Optimize-Volume -DriveLetter $dl -ReTrim -ErrorAction Stop | Out-Null
            Write-Log 'SSD retrim finished (no defrag on SSD)' 'OK'
        } else {
            Write-Log 'drive type could not be detected - skipped for safety' 'WARN'
        }
    }

Add-Tweak -Id PWR_ChkDsk -Category Power -Level 0 -Long -Name 'Disk error scan (chkdsk /scan, read-only)' `
    -Desc 'Online scan of the system drive. Only reports problems, does not repair.' `
    -Action {
        param($J)
        $out = @(& chkdsk.exe $env:SystemDrive /scan 2>&1)
        foreach ($l in ($out | Where-Object { $_ -and ([string]$_).Trim().Length -gt 0 } | Select-Object -Last 6)) { Write-Log ([string]$l) }
    }

Add-Tweak -Id SYS_StorageSense -Category System -Level 0 -MinBuild 22000 -Name 'Turn off Storage Sense' `
    -Desc 'Automatic disk cleanup by Windows' `
    -Reg (RegOp 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\StorageSense\Parameters\StoragePolicy' '01' 0)

# ------------------------------------------------------------------------------
#  PRIVACY
# ------------------------------------------------------------------------------
Add-Tweak -Id PRV_TelemetryUser -Category Privacy -Level 1 -Name 'Telemetry, ad ID and tracking (current user)' `
    -Desc 'Advertising ID, tailored experiences, inking/typing data, app launch tracking, feedback prompts' `
    -Reg @((RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' 'Enabled' 0),
           (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy' 'TailoredExperiencesWithDiagnosticDataEnabled' 0),
           (RegOp 'HKCU:\Software\Microsoft\Speech_OneCore\Settings\OnlineSpeechPrivacy' 'HasAccepted' 0),
           (RegOp 'HKCU:\Software\Microsoft\Input\TIPC' 'Enabled' 0),
           (RegOp 'HKCU:\Software\Microsoft\InputPersonalization' 'RestrictImplicitInkCollection' 1),
           (RegOp 'HKCU:\Software\Microsoft\InputPersonalization' 'RestrictImplicitTextCollection' 1),
           (RegOp 'HKCU:\Software\Microsoft\InputPersonalization\TrainedDataStore' 'HarvestContacts' 0),
           (RegOp 'HKCU:\Software\Microsoft\Personalization\Settings' 'AcceptedPrivacyPolicy' 0),
           (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'Start_TrackProgs' 0),
           (RegOp 'HKCU:\SOFTWARE\Microsoft\Siuf\Rules' 'NumberOfSIUFInPeriod' 0),
           (RegOp 'HKCU:\Control Panel\International\User Profile' 'HttpAcceptLanguageOptOut' 1))

Add-Tweak -Id PRV_TelemetryMachine -Category Privacy -Level 2 -Name 'Telemetry minimum + activity history (machine policy)' `
    -Desc 'AllowTelemetry=0, no activity history upload, no feedback notifications, no app telemetry' `
    -Reg @((RegOp 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection' 'AllowTelemetry' 0),
           (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' 'PublishUserActivities' 0),
           (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' 'UploadUserActivities' 0),
           (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' 'DoNotShowFeedbackNotifications' 1),
           (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppCompat' 'AITEnable' 0),
           (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'PersonalizationReportingEnabled' 0),
           (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'DiagnosticData' 0))

Add-Tweak -Id PRV_Suggestions -Category Privacy -Level 1 -Name 'Tips, suggestions and ads in Windows' `
    -Desc 'Start suggestions, Settings suggestions, silent app installs, sync-provider ads, welcome experience' `
    -Reg @((RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'SubscribedContent-310093Enabled' 0),
           (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'SubscribedContent-338388Enabled' 0),
           (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'SubscribedContent-338389Enabled' 0),
           (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'SubscribedContent-338393Enabled' 0),
           (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'SubscribedContent-353694Enabled' 0),
           (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'SubscribedContent-353696Enabled' 0),
           (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'SubscribedContent-353698Enabled' 0),
           (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'SystemPaneSuggestionsEnabled' 0),
           (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'SoftLandingEnabled' 0),
           (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'SilentInstalledAppsEnabled' 0),
           (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'PreInstalledAppsEnabled' 0),
           (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'OemPreInstalledAppsEnabled' 0),
           (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'Start_IrisRecommendations' 0),
           (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'ShowSyncProviderNotifications' 0),
           (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'Start_AccountNotifications' 0),
           (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\SystemSettings\AccountNotifications' 'EnableAccountNotifications' 0),
           (RegOp 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\UserProfileEngagement' 'ScoobeSystemSettingEnabled' 0),
           (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings\Windows.SystemToast.Suggested' 'Enabled' 0),
           (RegOp 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Notifications\Settings\Windows.SystemToast.BackupReminder' 'Enabled' 0),
           (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\CDP' 'EnablePromotionalAppsForShare' 0))

Add-Tweak -Id PRV_LockTips -Category Privacy -Level 1 -Name 'Tips and fun facts on lock screen' `
    -Desc 'Removes spotlight tips and ads from lock screen' `
    -Reg @((RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'SubscribedContent-338387Enabled' 0),
           (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'RotatingLockScreenOverlayEnabled' 0))

Add-Tweak -Id PRV_Bing -Category Privacy -Level 1 -Name 'No Bing web results in Start search' `
    -Desc 'Faster Start search, local results only' `
    -Reg @((RegOp 'HKCU:\Software\Policies\Microsoft\Windows\Explorer' 'DisableSearchBoxSuggestions' 1),
           (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'BingSearchEnabled' 0))

Add-Tweak -Id PRV_Cortana -Category Privacy -Level 2 -Name 'Cortana in search (machine policy)' `
    -Desc 'AllowCortana = 0' `
    -Reg @((RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search' 'AllowCortana' 0),
           (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search' 'CortanaConsent' 0))

Add-Tweak -Id PRV_EdgeAds -Category Privacy -Level 2 -Name 'Edge ads, shopping assistant and feed (policy)' `
    -Desc 'Edge may show "managed by your organization". Remove with Undo if not wanted.' `
    -Reg @((RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'NewTabPageContentEnabled' 0),
           (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'NewTabPageHideDefaultTopSites' 1),
           (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'EdgeShoppingAssistantEnabled' 0),
           (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'TabServicesEnabled' 0),
           (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'AlternateErrorPagesEnabled' 0),
           (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'UserFeedbackAllowed' 0),
           (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'ShowRecommendationsEnabled' 0),
           (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'WalletDonationEnabled' 0),
           (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'HideFirstRunExperience' 1),
           (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'ShowMicrosoftRewards' 0),
           (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'DefaultBrowserSettingEnabled' 0),
           (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'SpotlightExperiencesAndRecommendationsEnabled' 0))

Add-Tweak -Id PRV_Settings365 -Category Privacy -Level 2 -MinBuild 22000 -Name 'Microsoft 365 ads on Settings home' `
    -Desc 'Hides consumer account state content' `
    -Reg (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent' 'DisableConsumerAccountStateContent' 1)

Add-Tweak -Id PRV_Location -Category Privacy -Level 0 -Name 'Location services (policy)' `
    -Desc 'Turns off Windows location for all apps' `
    -Reg (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\LocationAndSensors' 'DisableLocation' 1)

Add-Tweak -Id PRV_FindMyDevice -Category Privacy -Level 0 -Name 'Find My Device tracking' `
    -Desc 'AllowFindMyDevice = 0' `
    -Reg (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\FindMyDevice' 'AllowFindMyDevice' 0)

Add-Tweak -Id PRV_Notifications -Category Privacy -Level 0 -Name 'All Windows toast notifications' `
    -Desc 'Turns off popup notifications for the current user' `
    -Reg (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\PushNotifications' 'ToastEnabled' 0)

# ------------------------------------------------------------------------------
#  AI
# ------------------------------------------------------------------------------
Add-Tweak -Id AI_Copilot -Category AI -Level 1 -MinBuild 22621 -Explorer -Name 'Copilot button and nudges (current user)' `
    -Desc 'Hides taskbar Copilot and turns the service off for this user' `
    -Reg @((RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'ShowCopilotButton' 0),
           (RegOp 'HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot' 'TurnOffWindowsCopilot' 1),
           (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'CopilotPWAPin' 0),
           (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'TaskbarCompanion' 0),
           (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'ShowCopilotNudges' 0))

Add-Tweak -Id AI_CopilotPolicy -Category AI -Level 2 -MinBuild 22621 -Name 'Copilot for all users + hide Ask Copilot menu' `
    -Desc 'Machine policy' `
    -Reg @((RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot' 'TurnOffWindowsCopilot' 1),
           (RegOp 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Shell Extensions\Blocked' '{CB3B0003-8088-4EDE-8769-8B354AB2FF8C}' '' 'String'))

Add-Tweak -Id AI_Recall -Category AI -Level 2 -MinBuild 22621 -Name 'Windows Recall, Click to Do and AI data analysis' `
    -Desc 'Disables snapshots and AI analysis' `
    -Reg @((RegOp 'HKCU:\Software\Policies\Microsoft\Windows\WindowsAI' 'DisableAIDataAnalysis' 1),
           (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI' 'DisableAIDataAnalysis' 1),
           (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI' 'AllowRecallEnablement' 0),
           (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI' 'TurnOffSavingSnapshots' 1),
           (RegOp 'HKCU:\Software\Policies\Microsoft\Windows\WindowsAI' 'DisableClickToDo' 1),
           (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI' 'DisableClickToDo' 1),
           (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'RecallPin' 0))

Add-Tweak -Id AI_Edge -Category AI -Level 2 -MinBuild 22621 -Name 'AI features in Microsoft Edge (policy)' `
    -Desc 'Copilot sidebar, compose, AI themes, page context' `
    -Reg @((RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'CopilotCDPPageContext' 0),
           (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'CopilotPageContext' 0),
           (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'HubsSidebarEnabled' 0),
           (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'Microsoft365CopilotChatIconEnabled' 0),
           (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'EdgeEntraCopilotPageContext' 0),
           (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'EdgeHistoryAISearchEnabled' 0),
           (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'ComposeInlineEnabled' 0),
           (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'NewTabPageBingChatEnabled' 0),
           (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'BuiltInAIAPIsEnabled' 0),
           (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'AIGenThemesEnabled' 0),
           (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'ShareBrowsingHistoryWithCopilotSearchAllowed' 0))

Add-Tweak -Id AI_Paint -Category AI -Level 2 -MinBuild 22621 -Name 'AI features in Paint' `
    -Desc 'Cocreator, generative fill/erase, image creator, remove background' `
    -Reg @((RegOp 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint' 'DisableCocreator' 1),
           (RegOp 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint' 'DisableGenerativeFill' 1),
           (RegOp 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint' 'DisableImageCreator' 1),
           (RegOp 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint' 'DisableGenerativeErase' 1),
           (RegOp 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint' 'DisableRemoveBackground' 1))

Add-Tweak -Id AI_Notepad -Category AI -Level 2 -MinBuild 22621 -Name 'AI features in Notepad' `
    -Desc 'DisableAIFeatures policy' `
    -Reg (RegOp 'HKLM:\SOFTWARE\Policies\WindowsNotepad' 'DisableAIFeatures' 1)

# ------------------------------------------------------------------------------
#  GAMING
# ------------------------------------------------------------------------------
Add-Tweak -Id GAM_DVR -Category Gaming -Level 1 -Name 'Xbox game / screen recording (Game DVR)' `
    -Desc 'Background capture uses CPU, GPU and disk' `
    -Reg @((RegOp 'HKCU:\System\GameConfigStore' 'GameDVR_Enabled' 0),
           (RegOp 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\GameDVR' 'AppCaptureEnabled' 0))

Add-Tweak -Id GAM_GameBar -Category Gaming -Level 1 -Name 'Game Bar controller shortcut' `
    -Desc 'Stops the controller from opening Game Bar' `
    -Reg (RegOp 'HKCU:\SOFTWARE\Microsoft\GameBar' 'UseNexusForGameBarEnabled' 0)

# ------------------------------------------------------------------------------
#  TASKBAR
# ------------------------------------------------------------------------------
Add-Tweak -Id TSK_Widgets -Category Taskbar -Level 1 -Explorer -Name 'Widgets and News & Interests' `
    -Desc 'Widgets run WebView2 processes in the background - big RAM saver on 8 GB' `
    -Reg @((RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh' 'AllowNewsAndInterests' 0),
           (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Feeds' 'ShellFeedsTaskbarViewMode' 2))

Add-Tweak -Id TSK_Chat -Category Taskbar -Level 1 -Explorer -Name 'Chat / Meet Now icon' `
    -Desc 'Hides taskbar chat button' `
    -Reg @((RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'TaskbarMn' 0),
           (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer' 'HideSCAMeetNow' 1))

Add-Tweak -Id TSK_Search -Category Taskbar -Level 0 -MinBuild 22000 -Explorer -Name 'Hide search from taskbar' `
    -Desc 'Search stays available with the Windows key' `
    -Reg (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'SearchboxTaskbarMode' 0)

Add-Tweak -Id TSK_TaskView -Category Taskbar -Level 0 -MinBuild 22000 -Explorer -Name 'Hide Task View button' `
    -Desc 'Win+Tab still works' `
    -Reg (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'ShowTaskViewButton' 0)

Add-Tweak -Id TSK_Left -Category Taskbar -Level 0 -MinBuild 22000 -Explorer -Name 'Align taskbar to the left' `
    -Desc 'Windows 10 style' `
    -Reg (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'TaskbarAl' 0)

Add-Tweak -Id TSK_EndTask -Category Taskbar -Level 0 -MinBuild 22631 -Explorer -Name 'Add End Task to taskbar right-click' `
    -Desc 'Quickly kill a hung app' `
    -Reg (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced\TaskbarDeveloperSettings' 'TaskbarEndTask' 1)

# ------------------------------------------------------------------------------
#  START MENU
# ------------------------------------------------------------------------------
Add-Tweak -Id STR_WebView2 -Category Start -Level 2 -MinBuild 22000 -Name 'Lighter Start/Search (disable WebView2 in search)' `
    -Desc 'Cuts search memory use on Windows 11' `
    -Reg (RegOp 'HKLM:\SYSTEM\CurrentControlSet\Control\FeatureManagement\Overrides\8\1694661260' 'EnabledState' 1)

Add-Tweak -Id STR_Recommended -Category Start -Level 0 -MinBuild 22621 -Name 'Hide Recommended section in Start' `
    -Desc 'Works on Education/Enterprise editions' `
    -Reg (RegOp 'HKCU:\SOFTWARE\Policies\Microsoft\Windows\Explorer' 'HideRecommendedSection' 1)

Add-Tweak -Id STR_PhoneLink -Category Start -Level 0 -MinBuild 22621 -Name 'Phone Link in Start' `
    -Desc 'Hides the mobile device panel' `
    -Reg (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Start\Companions\Microsoft.YourPhone_8wekyb3d8bbwe' 'IsEnabled' 0)

# ------------------------------------------------------------------------------
#  FILE EXPLORER
# ------------------------------------------------------------------------------
Add-Tweak -Id EXP_KnownExt -Category Explorer -Level 1 -Explorer -Name 'Show file extensions' `
    -Desc 'Helps spot invoice.pdf.exe style malware' `
    -Reg (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'HideFileExt' 0)

Add-Tweak -Id EXP_Hidden -Category Explorer -Level 0 -Explorer -Name 'Show hidden files and folders' `
    -Desc 'Useful for IT support work' `
    -Reg (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'Hidden' 1)

Add-Tweak -Id EXP_ThisPC -Category Explorer -Level 0 -Explorer -Name 'Open Explorer on "This PC"' `
    -Desc 'Skips Home / Quick access' `
    -Reg (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'LaunchTo' 1)

Add-Tweak -Id EXP_ClassicMenu -Category Explorer -Level 0 -MinBuild 22000 -Explorer -Name 'Classic right-click menu (Windows 10 style)' `
    -Desc 'No more "Show more options"' `
    -Reg @((RegOp 'HKCU:\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32' '(default)' '' 'String'),
           (RegOp 'HKCU:\Software\Classes\CLSID\{51668040-5e31-4023-bbe3-149163bd80f1}\InprocServer32' '(default)' '' 'String'))

Add-Tweak -Id EXP_NoGallery -Category Explorer -Level 0 -MinBuild 22000 -Explorer -Name 'Hide Gallery from navigation pane' `
    -Desc 'Windows 11 23H2+' `
    -Reg (RegOp 'HKCU:\Software\Classes\CLSID\{e88865ea-0e1c-4e20-9aa6-edcd0212c87c}' 'System.IsPinnedToNameSpaceTree' 0)

Add-Tweak -Id EXP_NoHome -Category Explorer -Level 0 -MinBuild 22000 -Explorer -Name 'Hide Home from navigation pane' `
    -Desc 'Windows 11 23H2+' `
    -Reg @((RegOp 'HKCU:\Software\Classes\CLSID\{f874310e-b6b7-47dc-bc84-b9e6b38f5903}' '(default)' 'CLSID_MSGraphHomeFolder' 'String'),
           (RegOp 'HKCU:\Software\Classes\CLSID\{f874310e-b6b7-47dc-bc84-b9e6b38f5903}' 'System.IsPinnedToNameSpaceTree' 0))

# ------------------------------------------------------------------------------
#  SYSTEM
# ------------------------------------------------------------------------------
Add-Tweak -Id SYS_Mouse -Category System -Level 0 -Name 'Turn off mouse acceleration' `
    -Desc 'Enhance Pointer Precision off' `
    -Reg @((RegOp 'HKCU:\Control Panel\Mouse' 'MouseSpeed' '0' 'String'),
           (RegOp 'HKCU:\Control Panel\Mouse' 'MouseThreshold1' '0' 'String'),
           (RegOp 'HKCU:\Control Panel\Mouse' 'MouseThreshold2' '0' 'String'))

Add-Tweak -Id SYS_StickyKeys -Category System -Level 0 -Name 'Disable Sticky Keys shortcut (5x Shift)' `
    -Desc 'No more popup when Shift is pressed repeatedly' `
    -Reg (RegOp 'HKCU:\Control Panel\Accessibility\StickyKeys' 'Flags' '506' 'String')

Add-Tweak -Id SYS_LockScreen -Category System -Level 0 -Name 'Turn off lock screen (NOT recommended on shared office PCs)' `
    -Desc 'Security trade-off: only for private, physically secured PCs' `
    -Reg (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Personalization' 'NoLockScreen' 1)

Add-Tweak -Id SYS_BitLocker -Category System -Level 0 -MinBuild 22000 -Name 'Prevent automatic BitLocker device encryption' `
    -Desc 'Check your office security policy first - encryption may be required' `
    -Reg (RegOp 'HKLM:\SYSTEM\CurrentControlSet\Control\BitLocker' 'PreventDeviceEncryption' 1)

Add-Tweak -Id SYS_ModernStandby -Category System -Level 0 -MinBuild 22000 -Name 'Disable network in Modern Standby' `
    -Desc 'Laptop battery saver' `
    -Reg @((RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Power\PowerSettings\f15576e8-98b7-4186-b944-eafa664402d9' 'ACSettingIndex' 0),
           (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Power\PowerSettings\f15576e8-98b7-4186-b944-eafa664402d9' 'DCSettingIndex' 0))

# ------------------------------------------------------------------------------
#  MULTITASKING
# ------------------------------------------------------------------------------
Add-Tweak -Id MT_SnapAssist -Category MultiTask -Level 0 -MinBuild 22000 -Name 'Turn off Snap Assist suggestions' `
    -Desc 'No app suggestions when snapping windows' `
    -Reg (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'SnapAssist' 0)

Add-Tweak -Id MT_SnapLayouts -Category MultiTask -Level 0 -MinBuild 22000 -Name 'Hide Snap Layouts flyout' `
    -Desc 'Top of screen and maximize button' `
    -Reg @((RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'EnableSnapBar' 0),
           (RegOp 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'EnableSnapAssistFlyout' 0))

Add-Tweak -Id MT_NoSnap -Category MultiTask -Level 0 -Name 'Turn off window snapping completely' `
    -Desc 'Needs sign-out' `
    -Reg (RegOp 'HKCU:\Control Panel\Desktop' 'WindowArrangementActive' '0' 'String')

Add-Tweak -Id MT_AltTab -Category MultiTask -Level 0 -MinBuild 22000 -Name 'No browser tabs in Alt+Tab' `
    -Desc 'Shows windows only' `
    -Reg (RegOp 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'MultiTaskingAltTabFilter' 3)

# ------------------------------------------------------------------------------
#  WINDOWS UPDATE BEHAVIOUR
# ------------------------------------------------------------------------------
Add-Tweak -Id UPD_DeliveryOpt -Category Update -Level 2 -Name 'Stop sharing updates with other PCs (Delivery Optimization)' `
    -Desc 'DODownloadMode = 0, saves upload bandwidth and disk activity' `
    -Reg (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization' 'DODownloadMode' 0)

Add-Tweak -Id UPD_NoAutoReboot -Category Update -Level 2 -Name 'No automatic restart while a user is signed in' `
    -Desc 'Prevents surprise reboots in the middle of work' `
    -Reg (RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU' 'NoAutoRebootWithLoggedOnUsers' 1)

Add-Tweak -Id UPD_ASAP -Category Update -Level 0 -Name 'Do not get latest updates "as soon as available"' `
    -Desc 'Waits for the normal update schedule' `
    -Reg (RegOp 'HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings' 'IsContinuousInnovationOptedIn' 0)

Add-Tweak -Id UPD_Drivers -Category Update -Level 0 -Name 'Do not install drivers through Windows Update' `
    -Desc 'Keep OEM drivers; you must update drivers yourself afterwards' `
    -Reg @((RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate' 'ExcludeWUDriversInQualityUpdate' 1),
           (RegOp 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\DriverSearching' 'SearchOrderConfig' 3))

Add-Tweak -Id UPD_OemApps -Category Update -Level 0 -Name 'Block automatic OEM / device manufacturer apps' `
    -Desc 'Device metadata download, co-installers, WPBT firmware app injection' `
    -Reg @((RegOp 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Device Metadata' 'PreventDeviceMetadataFromNetwork' 1),
           (RegOp 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Device Installer' 'DisableCoInstallers' 1),
           (RegOp 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' 'DisableWpbtExecution' 1))

# ==============================================================================
#  APP CATALOG   Id | Friendly name | Group | Default
#  Group: Safe = promo/consumer apps nobody needs at office
#         Optional = useful to some people, never pre-selected
# ==============================================================================
$script:AppCatalog = New-Object System.Collections.ArrayList
$appTable = @'
Clipchamp.Clipchamp|Clipchamp video editor|Safe|1
Microsoft.549981C3F5F10|Cortana|Safe|1
Microsoft.BingFinance|MSN Money|Safe|1
Microsoft.BingFoodAndDrink|MSN Food and Drink|Safe|1
Microsoft.BingHealthAndFitness|MSN Health and Fitness|Safe|1
Microsoft.BingNews|News|Safe|1
Microsoft.BingSports|MSN Sports|Safe|1
Microsoft.BingTranslator|Microsoft Translator|Safe|1
Microsoft.BingTravel|MSN Travel|Safe|1
Microsoft.BingWeather|Weather|Safe|1
Microsoft.Copilot|Copilot app|Safe|1
Microsoft.Windows.AIHub|Copilot+ AI Hub|Safe|1
Microsoft.Getstarted|Tips|Safe|1
Microsoft.3DBuilder|3D Builder|Safe|1
Microsoft.Microsoft3DViewer|3D Viewer|Safe|1
Microsoft.Print3D|Print 3D|Safe|1
Microsoft.MixedReality.Portal|Mixed Reality Portal|Safe|1
Microsoft.MicrosoftJournal|Journal|Safe|1
Microsoft.MicrosoftOfficeHub|Microsoft 365 (Office hub)|Safe|1
Microsoft.MicrosoftPowerBIForWindows|Power BI|Safe|1
Microsoft.MicrosoftSolitaireCollection|Solitaire and casual games|Safe|1
Microsoft.NetworkSpeedTest|Network Speed Test|Safe|1
Microsoft.Office.OneNote|OneNote for Windows 10|Safe|1
Microsoft.Office.Sway|Sway|Safe|1
Microsoft.OneConnect|Mobile Plans|Safe|1
Microsoft.PowerAutomateDesktop|Power Automate|Safe|1
Microsoft.SkypeApp|Skype|Safe|1
Microsoft.Todos|Microsoft To Do|Safe|1
Microsoft.Windows.DevHome|Dev Home|Safe|1
Microsoft.WindowsFeedbackHub|Feedback Hub|Safe|1
Microsoft.WindowsMaps|Maps|Safe|1
Microsoft.XboxApp|Xbox Console Companion|Safe|1
Microsoft.ZuneVideo|Movies and TV|Safe|1
Microsoft.People|People|Safe|1
Microsoft.Messaging|Messaging|Safe|1
MicrosoftCorporationII.MicrosoftFamily|Microsoft Family|Safe|1
MicrosoftTeams|Microsoft Teams (personal / old)|Safe|1
Amazon.com.Amazon|Amazon|Safe|1
AmazonVideo.PrimeVideo|Prime Video|Safe|1
4DF9E0F8.Netflix|Netflix|Safe|1
Disney.37853FC22B2CE|Disney+|Safe|1
SpotifyAB.SpotifyMusic|Spotify|Safe|1
BytedancePte.Ltd.TikTok|TikTok|Safe|1
Facebook.Facebook|Facebook|Safe|1
Facebook.Instagram|Instagram|Safe|1
LinkedInforWindows|LinkedIn|Safe|1
Flipboard|Flipboard|Safe|1
Duolingo-LearnLanguagesforFree|Duolingo|Safe|1
king.com.CandyCrushSaga|Candy Crush Saga|Safe|1
king.com.CandyCrushSodaSaga|Candy Crush Soda Saga|Safe|1
king.com.BubbleWitch3Saga|Bubble Witch 3 Saga|Safe|1
Asphalt8Airborne|Asphalt 8|Safe|1
FarmVille2CountryEscape|FarmVille 2|Safe|1
CaesarsSlotsFreeCasino|Caesars Slots|Safe|1
DisneyMagicKingdoms|Disney Magic Kingdoms|Safe|1
MarchofEmpires|March of Empires|Safe|1
HiddenCity|Hidden City|Safe|1
COOKINGFEVER|Cooking Fever|Safe|1
NYTCrossword|NYT Crossword|Safe|1
HULULLC.HULUPLUS|Hulu|Safe|1
iHeartRadio|iHeartRadio|Safe|1
PandoraMediaInc|Pandora|Safe|1
TuneInRadio|TuneIn Radio|Safe|1
SlingTV|Sling TV|Safe|1
PicsArt-PhotoStudio|PicsArt|Safe|1
PhototasticCollage|Phototastic Collage|Safe|1
PolarrPhotoEditorAcademicEdition|Polarr Photo Editor|Safe|1
AdobeSystemsIncorporated.AdobePhotoshopExpress|Adobe Photoshop Express|Safe|1
AutodeskSketchBook|Autodesk SketchBook|Safe|1
ACGMediaPlayer|ACG Media Player|Safe|1
CyberLinkMediaSuiteEssentials|CyberLink Media Suite|Safe|1
WinZipUniversal|WinZip Universal|Safe|1
OneCalendar|One Calendar|Safe|1
Microsoft.YourPhone|Phone Link|Optional|0
MicrosoftWindows.CrossDevice|Cross Device (mobile devices)|Optional|0
Microsoft.GamingApp|Xbox app|Optional|0
Microsoft.XboxGamingOverlay|Xbox Game Bar|Optional|0
Microsoft.XboxGameOverlay|Xbox Game Overlay|Optional|0
Microsoft.MicrosoftStickyNotes|Sticky Notes|Optional|0
Microsoft.WindowsAlarms|Clock and Alarms|Optional|0
Microsoft.WindowsSoundRecorder|Sound Recorder|Optional|0
Microsoft.ZuneMusic|Media Player|Optional|0
Microsoft.windowscommunicationsapps|Mail and Calendar|Optional|0
Microsoft.OutlookForWindows|New Outlook|Optional|0
MSTeams|Microsoft Teams (new, work)|Optional|0
Microsoft.Whiteboard|Microsoft Whiteboard|Optional|0
Microsoft.BingSearch|Bing Search app|Optional|0
Microsoft.MSPaint|Paint 3D|Optional|0
Microsoft.WindowsCamera|Camera|Optional|0
Microsoft.Windows.Photos|Photos|Optional|0
MicrosoftWindows.Client.WebExperience|Windows Widgets|Optional|0
Microsoft.WidgetsPlatformRuntime|Widgets Platform Runtime|Optional|0
Microsoft.StartExperiencesApp|Start Experiences App|Optional|0
Microsoft.M365Companions|Microsoft 365 Companions|Optional|0
Microsoft.RemoteDesktop|Remote Desktop (Store app)|Optional|0
MicrosoftCorporationII.Windows365|Windows App (Windows 365)|Optional|0
AD2F1837.HPSupportAssistant|HP Support Assistant|Optional|0
AD2F1837.myHP|myHP|Optional|0
AD2F1837.HPJumpStarts|HP JumpStarts|Optional|0
AD2F1837.HPWelcome|HP Welcome|Optional|0
AD2F1837.HPPrivacySettings|HP Privacy Settings|Optional|0
AD2F1837.HPQuickDrop|HP QuickDrop|Optional|0
AD2F1837.HPWorkWell|HP WorkWell|Optional|0
AD2F1837.HPPrinterControl|HP Smart (printer app)|Optional|0
AD2F1837.HPSystemInformation|HP System Information|Optional|0
AD2F1837.HPRegistration|HP Registration|Optional|0
AD2F1837.HPEasyClean|HP Easy Clean|Optional|0
AD2F1837.HPConnectedMusic|HP Connected Music|Optional|0
AD2F1837.HPFileViewer|HP File Viewer|Optional|0
AD2F1837.HPDesktopSupportUtilities|HP Desktop Support Utilities|Optional|0
AD2F1837.HPPowerManager|HP Power Manager|Optional|0
AD2F1837.OMENCommandCenter|HP OMEN Gaming Hub|Optional|0
E046963F.LenovoCompanion|Lenovo Vantage|Optional|0
LenovoCompanyLimited.LenovoVantageService|Lenovo Vantage Service|Optional|0
E0469640.SmartAppearance|Lenovo Smart Appearance|Optional|0
DellInc.DellSupportAssistforPCs|Dell SupportAssist|Optional|0
DellInc.DellDigitalDelivery|Dell Digital Delivery|Optional|0
DellInc.DellMobileConnect|Dell Mobile Connect|Optional|0
B9ECED6F.ASUSPCAssistant|MyASUS|Optional|0
AcerIncorporated.AcerCareCenterS|Acer Care Center|Optional|0
AcerIncorporated.AcerRegistration|Acer Registration|Optional|0
9426MICRO-STARINTERNATION.MSICenter|MSI Center|Optional|0
'@
foreach ($line in ($appTable -split "`r?`n")) {
    $p = $line.Trim().Split('|')
    if ($p.Count -lt 4) { continue }
    [void]$script:AppCatalog.Add([pscustomobject]@{ Id = $p[0]; Name = $p[1]; Group = $p[2]; Default = ($p[3] -eq '1') })
}
