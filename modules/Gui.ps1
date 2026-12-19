# ==============================================================================
#  Gui.ps1  -  dark WinForms front-end
#  The GUI only collects choices. The real work runs in a separate hidden
#  PowerShell process (Optimizer.ps1 -Plan ...) so the window never freezes;
#  the log box simply tails the log file of that process.
# ==============================================================================

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$script:C = @{
    Bg      = [System.Drawing.Color]::FromArgb(22, 24, 30)
    Side    = [System.Drawing.Color]::FromArgb(16, 18, 23)
    Panel   = [System.Drawing.Color]::FromArgb(30, 33, 41)
    Panel2  = [System.Drawing.Color]::FromArgb(38, 42, 52)
    Text    = [System.Drawing.Color]::FromArgb(228, 231, 238)
    Muted   = [System.Drawing.Color]::FromArgb(140, 148, 165)
    Accent  = [System.Drawing.Color]::FromArgb(64, 156, 255)
    Good    = [System.Drawing.Color]::FromArgb(110, 215, 140)
    Warn    = [System.Drawing.Color]::FromArgb(240, 200, 100)
    Bad     = [System.Drawing.Color]::FromArgb(240, 120, 120)
    Opt     = [System.Drawing.Color]::FromArgb(160, 170, 190)
}

$script:Lists      = @{}      # page key -> ListView with tweaks
$script:LvStartup  = $null
$script:LvApps     = $null
$script:LvBackups  = $null
$script:Pn         = @{}      # page panels
$script:NavBtns    = @{}
$script:Busy       = $false
$script:Proc       = $null
$script:CurLog     = $null
$script:LogPos     = 0
$script:Suspend    = $false
$script:AppsLoaded = $false
$script:LblCount   = $null
$script:LogBox     = $null
$script:BtnApply   = $null
$script:BtnUndoLast = $null
$script:ChkDry     = $null
$script:ChkRestore = $null
$script:Timer      = $null
$script:LblHeader  = $null
$script:LblSub     = $null
$script:Form       = $null

$script:CleanMap = @{
    CLN_UserTemp = 'UserTemp'; CLN_WinTemp = 'WinTemp'; CLN_Browser = 'BrowserCache'; CLN_WER = 'WER'
    CLN_Thumbs = 'Thumbs'; CLN_Recycle = 'Recycle'; CLN_WUCache = 'WUCache'; CLN_DOCache = 'DOCache'
}

# ------------------------------------------------------------------------------
#  small helpers
# ------------------------------------------------------------------------------
function New-Btn {
    param([string]$Text, [int]$W = 130, [int]$H = 32, [switch]$Primary)
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $Text
    $b.Width = $W
    $b.Height = $H
    $b.FlatStyle = 'Flat'
    $b.FlatAppearance.BorderSize = 0
    $b.Cursor = [System.Windows.Forms.Cursors]::Hand
    $b.ForeColor = $script:C.Text
    if ($Primary) { $b.BackColor = $script:C.Accent; $b.ForeColor = [System.Drawing.Color]::White }
    else { $b.BackColor = $script:C.Panel2 }
    return $b
}

function New-Lbl {
    param([string]$Text, [int]$Size = 9, [bool]$Bold = $false, $Color = $null)
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $Text
    $l.AutoSize = $true
    $l.UseMnemonic = $false
    if ($null -eq $Color) { $Color = $script:C.Text }
    $l.ForeColor = $Color
    $style = [System.Drawing.FontStyle]::Regular
    if ($Bold) { $style = [System.Drawing.FontStyle]::Bold }
    $l.Font = New-Object System.Drawing.Font('Segoe UI', $Size, $style)
    return $l
}

function Get-RiskColor {
    param([int]$Level)
    switch ($Level) { 1 { $script:C.Good } 2 { $script:C.Warn } 3 { $script:C.Bad } default { $script:C.Opt } }
}

function Get-TweakById {
    param([string]$Id)
    foreach ($t in $script:Tweaks) { if ($t.Id -eq $Id) { return $t } }
    return $null
}

function Update-Count {
    if ($script:Suspend -or -not $script:LblCount) { return }
    $n = 0
    foreach ($lv in $script:Lists.Values) { foreach ($i in $lv.Items) { if ($i.Checked) { $n++ } } }
    if ($script:LvStartup) { foreach ($i in $script:LvStartup.Items) { if ($i.Checked) { $n++ } } }
    if ($script:LvApps)    { foreach ($i in $script:LvApps.Items)    { if ($i.Checked) { $n++ } } }
    $script:LblCount.Text = ("Selected: {0} item(s)" -f $n)
}

function Set-Busy {
    param([bool]$Busy)
    $script:Busy = $Busy
    $script:BtnApply.Enabled = -not $Busy
    $script:BtnUndoLast.Enabled = -not $Busy
    if ($Busy) { $script:Form.Cursor = [System.Windows.Forms.Cursors]::AppStarting }
    else { $script:Form.Cursor = [System.Windows.Forms.Cursors]::Default }
}

# ------------------------------------------------------------------------------
#  list builders
# ------------------------------------------------------------------------------
function New-BaseListView {
    $lv = New-Object System.Windows.Forms.ListView
    $lv.View = 'Details'
    $lv.CheckBoxes = $true
    $lv.FullRowSelect = $true
    $lv.HideSelection = $false
    $lv.BorderStyle = 'None'
    $lv.Dock = 'Fill'
    $lv.BackColor = $script:C.Panel
    $lv.ForeColor = $script:C.Text
    $lv.Font = New-Object System.Drawing.Font('Segoe UI', 9)
    $lv.Add_ItemChecked({ Update-Count })
    return $lv
}

function New-TweakListView {
    param([string[]]$Cats, [switch]$WithSize)
    $lv = New-BaseListView
    [void]$lv.Columns.Add('Tweak', 360)
    [void]$lv.Columns.Add('Risk', 85)
    if ($WithSize) { [void]$lv.Columns.Add('Size', 90) }
    [void]$lv.Columns.Add('What it does', 640)
    foreach ($cat in $Cats) {
        $grp = New-Object System.Windows.Forms.ListViewGroup($cat, $cat)
        [void]$lv.Groups.Add($grp)
        foreach ($t in $script:Tweaks) {
            if ($t.Category -ne $cat) { continue }
            if (-not (Test-TweakApplicable -T $t)) { continue }
            $it = New-Object System.Windows.Forms.ListViewItem($t.Name)
            [void]$it.SubItems.Add((Get-RiskText -Level $t.Level))
            if ($WithSize) { [void]$it.SubItems.Add('') }
            $d = $t.Desc
            if ($t.Long) { $d = '[long task] ' + $d }
            [void]$it.SubItems.Add($d)
            $it.Tag = $t.Id
            $it.Group = $grp
            $it.ForeColor = (Get-RiskColor -Level $t.Level)
            [void]$lv.Items.Add($it)
        }
    }
    return $lv
}

function New-ListToolbar {
    param($Lv, [switch]$Scan)
    $bar = New-Object System.Windows.Forms.FlowLayoutPanel
    $bar.Dock = 'Top'
    $bar.Height = 42
    $bar.Padding = New-Object System.Windows.Forms.Padding(8, 6, 0, 0)
    $bar.BackColor = $script:C.Bg
    $b1 = New-Btn 'Tick Safe only' 120 28
    $b2 = New-Btn 'Tick all' 90 28
    $b3 = New-Btn 'Untick all' 90 28
    $b1.Tag = $Lv; $b2.Tag = $Lv; $b3.Tag = $Lv
    $b1.Add_Click({
        $script:Suspend = $true
        foreach ($i in $this.Tag.Items) { $t = Get-TweakById -Id ([string]$i.Tag); $i.Checked = ($t -and $t.Level -eq 1) }
        $script:Suspend = $false; Update-Count })
    $b2.Add_Click({
        $script:Suspend = $true
        foreach ($i in $this.Tag.Items) { $i.Checked = $true }
        $script:Suspend = $false; Update-Count })
    $b3.Add_Click({
        $script:Suspend = $true
        foreach ($i in $this.Tag.Items) { $i.Checked = $false }
        $script:Suspend = $false; Update-Count })
    [void]$bar.Controls.Add($b1); [void]$bar.Controls.Add($b2); [void]$bar.Controls.Add($b3)
    if ($Scan) {
        $b4 = New-Btn 'Scan sizes' 110 28 -Primary
        $b4.Tag = $Lv
        $b4.Add_Click({
            $lv = $this.Tag
            $script:Form.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
            $sum = 0
            foreach ($i in $lv.Items) {
                $tid = [string]$i.Tag
                if ($script:CleanMap.ContainsKey($tid)) {
                    $sz = Get-CleanTargetSize -Id $script:CleanMap[$tid]
                    $sum += $sz
                    $i.SubItems[2].Text = (Format-Size $sz)
                } else { $i.SubItems[2].Text = 'n/a' }
                [System.Windows.Forms.Application]::DoEvents()
            }
            $script:Form.Cursor = [System.Windows.Forms.Cursors]::Default
            Write-GuiLog ("Cleanable junk found (excluding Windows.old / DISM): {0}" -f (Format-Size $sum))
        })
        [void]$bar.Controls.Add($b4)
    }
    return $bar
}

function New-TweakPage {
    param([string]$Key, [string[]]$Cats, [switch]$WithSize)
    $p = New-Object System.Windows.Forms.Panel
    $p.Dock = 'Fill'
    $p.Visible = $false
    $lv = New-TweakListView -Cats $Cats -WithSize:$WithSize
    $script:Lists[$Key] = $lv
    $bar = New-ListToolbar -Lv $lv -Scan:$WithSize
    [void]$p.Controls.Add($lv)
    [void]$p.Controls.Add($bar)
    $lv.BringToFront()
    return $p
}

function New-StartupPage {
    $p = New-Object System.Windows.Forms.Panel
    $p.Dock = 'Fill'
    $p.Visible = $false

    $top = New-Object System.Windows.Forms.Panel
    $top.Dock = 'Top'
    $top.Height = 210
    $lv1 = New-TweakListView -Cats @('Startup')
    $script:Lists['Startup'] = $lv1
    $bar1 = New-ListToolbar -Lv $lv1
    [void]$top.Controls.Add($lv1)
    [void]$top.Controls.Add($bar1)
    $lv1.BringToFront()

    $bottom = New-Object System.Windows.Forms.Panel
    $bottom.Dock = 'Fill'
    $hdr = New-Object System.Windows.Forms.FlowLayoutPanel
    $hdr.Dock = 'Top'
    $hdr.Height = 44
    $hdr.Padding = New-Object System.Windows.Forms.Padding(8, 6, 0, 0)
    $hdr.BackColor = $script:C.Bg
    $l = New-Lbl 'Startup programs on this PC (tick = disable at next login, reversible):' 9 $true
    $l.Margin = New-Object System.Windows.Forms.Padding(0, 6, 12, 0)
    $rb = New-Btn 'Rescan' 90 28
    $rb.Add_Click({ Load-StartupItems })
    [void]$hdr.Controls.Add($l)
    [void]$hdr.Controls.Add($rb)

    $lv2 = New-BaseListView
    [void]$lv2.Columns.Add('Program', 230)
    [void]$lv2.Columns.Add('Where', 190)
    [void]$lv2.Columns.Add('Status', 90)
    [void]$lv2.Columns.Add('Command', 650)
    $lv2.Add_ItemCheck({
        param($s, $e)
        $o = $s.Items[$e.Index].Tag
        if ($o -and ($o.Protected -or -not $o.Enabled)) { $e.NewValue = $e.CurrentValue }
    })
    $script:LvStartup = $lv2
    [void]$bottom.Controls.Add($lv2)
    [void]$bottom.Controls.Add($hdr)
    $lv2.BringToFront()

    [void]$p.Controls.Add($bottom)
    [void]$p.Controls.Add($top)
    $bottom.BringToFront()
    return $p
}

function Load-StartupItems {
    $script:Form.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
    $lv = $script:LvStartup
    $script:Suspend = $true
    $lv.Items.Clear()
    foreach ($s in (Get-StartupItems)) {
        $it = New-Object System.Windows.Forms.ListViewItem($s.Name)
        [void]$it.SubItems.Add($s.Where)
        $status = 'Enabled'
        if (-not $s.Enabled) { $status = 'Disabled' }
        if ($s.Protected)    { $status = 'Protected' }
        [void]$it.SubItems.Add($status)
        [void]$it.SubItems.Add($s.Command)
        $it.Tag = $s
        if ($s.Protected)       { $it.ForeColor = $script:C.Warn }
        elseif (-not $s.Enabled) { $it.ForeColor = $script:C.Muted }
        [void]$lv.Items.Add($it)
    }
    $script:Suspend = $false
    Update-Count
    $script:Form.Cursor = [System.Windows.Forms.Cursors]::Default
    Write-GuiLog ("{0} startup entries found. 'Protected' = matches config\protect-list.txt (security / AMC / DSC / remote tools)." -f $lv.Items.Count)
}

function New-AppsPage {
    $p = New-Object System.Windows.Forms.Panel
    $p.Dock = 'Fill'
    $p.Visible = $false
    $bar = New-Object System.Windows.Forms.FlowLayoutPanel
    $bar.Dock = 'Top'; $bar.Height = 42
    $bar.Padding = New-Object System.Windows.Forms.Padding(8, 6, 0, 0)
    $bar.BackColor = $script:C.Bg
    $b1 = New-Btn 'Tick recommended' 140 28
    $b2 = New-Btn 'Untick all' 90 28
    $b1.Add_Click({
        $script:Suspend = $true
        foreach ($i in $script:LvApps.Items) { $i.Checked = ($i.SubItems[2].Text -eq 'Safe') }
        $script:Suspend = $false; Update-Count })
    $b2.Add_Click({
        $script:Suspend = $true
        foreach ($i in $script:LvApps.Items) { $i.Checked = $false }
        $script:Suspend = $false; Update-Count })
    $note = New-Lbl 'Only apps installed on this PC are listed. Removal cannot be undone from this tool (reinstall from Microsoft Store).' 9 $false $script:C.Muted
    $note.Margin = New-Object System.Windows.Forms.Padding(12, 6, 0, 0)
    [void]$bar.Controls.Add($b1); [void]$bar.Controls.Add($b2); [void]$bar.Controls.Add($note)

    $lv = New-BaseListView
    [void]$lv.Columns.Add('App', 330)
    [void]$lv.Columns.Add('Package', 360)
    [void]$lv.Columns.Add('Group', 90)
    $script:LvApps = $lv
    [void]$p.Controls.Add($lv)
    [void]$p.Controls.Add($bar)
    $lv.BringToFront()
    return $p
}

function Load-AppsList {
    $script:Form.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
    Write-GuiLog 'Reading installed apps ...'
    [System.Windows.Forms.Application]::DoEvents()
    $names = @()
    try { $names = @(Get-AppxPackage -AllUsers -ErrorAction SilentlyContinue | ForEach-Object { $_.Name }) } catch { }
    $script:Suspend = $true
    $script:LvApps.Items.Clear()
    foreach ($a in $script:AppCatalog) {
        $found = $false
        foreach ($n in $names) { if ($n -eq $a.Id -or $n -like ($a.Id + '.*')) { $found = $true; break } }
        if (-not $found) { continue }
        $it = New-Object System.Windows.Forms.ListViewItem($a.Name)
        [void]$it.SubItems.Add($a.Id)
        [void]$it.SubItems.Add($a.Group)
        $it.Tag = $a.Id
        if ($a.Group -eq 'Safe') { $it.ForeColor = $script:C.Good } else { $it.ForeColor = $script:C.Opt }
        [void]$script:LvApps.Items.Add($it)
    }
    $script:Suspend = $false
    Update-Count
    $script:AppsLoaded = $true
    $script:Form.Cursor = [System.Windows.Forms.Cursors]::Default
    Write-GuiLog ("{0} removable apps from the catalog are installed on this PC." -f $script:LvApps.Items.Count)
}

function New-BackupsPage {
    $p = New-Object System.Windows.Forms.Panel
    $p.Dock = 'Fill'
    $p.Visible = $false
    $bar = New-Object System.Windows.Forms.FlowLayoutPanel
    $bar.Dock = 'Top'; $bar.Height = 42
    $bar.Padding = New-Object System.Windows.Forms.Padding(8, 6, 0, 0)
    $bar.BackColor = $script:C.Bg
    $bu = New-Btn 'Undo selected' 130 28 -Primary
    $br = New-Btn 'Refresh' 90 28
    $bo = New-Btn 'Open folder' 110 28
    $bu.Add_Click({ Start-UndoSelected })
    $br.Add_Click({ Load-Backups })
    $bo.Add_Click({ Start-Process explorer.exe -ArgumentList ('"{0}"' -f $script:BackupDir) })
    [void]$bar.Controls.Add($bu); [void]$bar.Controls.Add($br); [void]$bar.Controls.Add($bo)
    $lv = New-Object System.Windows.Forms.ListView
    $lv.View = 'Details'; $lv.FullRowSelect = $true; $lv.HideSelection = $false; $lv.MultiSelect = $false
    $lv.BorderStyle = 'None'; $lv.Dock = 'Fill'
    $lv.BackColor = $script:C.Panel; $lv.ForeColor = $script:C.Text
    $lv.Font = New-Object System.Drawing.Font('Segoe UI', 9)
    [void]$lv.Columns.Add('Journal', 320)
    [void]$lv.Columns.Add('Date', 170)
    [void]$lv.Columns.Add('Preset / label', 150)
    [void]$lv.Columns.Add('Changes', 90)
    [void]$lv.Columns.Add('State', 100)
    $script:LvBackups = $lv
    [void]$p.Controls.Add($lv)
    [void]$p.Controls.Add($bar)
    $lv.BringToFront()
    return $p
}

function Load-Backups {
    $lv = $script:LvBackups
    $lv.Items.Clear()
    foreach ($j in (Get-JournalList)) {
        $it = New-Object System.Windows.Forms.ListViewItem($j.Name)
        [void]$it.SubItems.Add($j.When.ToString('yyyy-MM-dd HH:mm'))
        [void]$it.SubItems.Add($j.Label)
        [void]$it.SubItems.Add([string]$j.Items)
        $st = 'Active'
        if ($j.Undone) { $st = 'Undone'; $it.ForeColor = $script:C.Muted }
        [void]$it.SubItems.Add($st)
        $it.Tag = $j.File
        [void]$lv.Items.Add($it)
    }
}

# ------------------------------------------------------------------------------
#  dashboard
# ------------------------------------------------------------------------------
function Get-DashboardText {
    $s = $script:Sys
    $kind = 'Desktop'
    if ($s.IsLaptop) { $kind = 'Laptop' }
    $dom = 'No (workgroup)'
    if ($s.IsDomain) { $dom = 'Yes (group policy may override some tweaks)' }
    $l = @()
    $l += ('Computer       : {0}  ({1})' -f $s.Computer, $kind)
    $l += ('Windows        : {0}  build {1}' -f $s.OSName, $s.Build)
    $l += ('RAM            : {0} GB' -f $s.RamGB)
    $l += ('System drive   : {0}   {1} GB free of {2} GB' -f $s.Drive, $s.FreeGB, $s.TotalGB)
    $l += ('Disk health    : {0}' -f $s.DiskHealth)
    $l += ('Domain joined  : {0}' -f $dom)
    $l += ('Uptime         : {0} days' -f $s.UptimeDays)
    $l += ''
    $l += 'Top memory users:'
    foreach ($p in (Get-TopProcesses -Count 6)) { $l += ('   {0,-28} {1,6} MB' -f $p.Name, $p.MB) }
    $l += ''
    $l += 'Advice for this PC:'
    if ($s.Drive -eq 'HDD' -and $s.RamGB -le 8) { $l += '   * HDD + 8 GB RAM: biggest wins are SysMain off, startup cleanup, temp cleanup, visual effects.' }
    if ($s.Drive -eq 'HDD') { $l += '   * Real fix for a slow HDD PC is an SSD. Expect 30-40% from software tuning only.' }
    if ($s.UptimeDays -gt 7) { $l += ('   * PC has not been restarted for {0} days - restart first.' -f $s.UptimeDays) }
    if ($s.TotalGB -gt 0 -and ($s.FreeGB / $s.TotalGB) -lt 0.15) { $l += '   * Low free space on system drive - run Cleanup.' }
    if ($s.IsDomain) { $l += '   * Domain PC: start with the Office-Safe preset.' }
    if ($s.IsLaptop) { $l += '   * Laptop: power-plan and hibernate tweaks are skipped automatically.' }
    return ($l -join "`r`n")
}

function Set-Preset {
    param([string]$Preset)
    $lvl = Get-PresetLevel -Preset $Preset
    $script:Suspend = $true
    foreach ($lv in $script:Lists.Values) {
        foreach ($i in $lv.Items) {
            $t = Get-TweakById -Id ([string]$i.Tag)
            $i.Checked = ($t -and $t.Level -ge 1 -and $t.Level -le $lvl)
        }
    }
    if (-not $script:AppsLoaded) { Load-AppsList }
    foreach ($i in $script:LvApps.Items) { $i.Checked = ($lvl -ge 2 -and $i.SubItems[2].Text -eq 'Safe') }
    foreach ($i in $script:LvStartup.Items) {
        $o = $i.Tag
        $i.Checked = ($lvl -ge 3 -and $o.Enabled -and -not $o.Protected -and $o.Kind -ne 'Task')
    }
    $script:Suspend = $false
    Update-Count
    Write-GuiLog ("Preset '{0}' ticked. Open the pages on the left to review, then press 'Apply selected'." -f $Preset)
}

function Clear-AllSelections {
    $script:Suspend = $true
    foreach ($lv in $script:Lists.Values) { foreach ($i in $lv.Items) { $i.Checked = $false } }
    foreach ($i in $script:LvApps.Items) { $i.Checked = $false }
    foreach ($i in $script:LvStartup.Items) { $i.Checked = $false }
    $script:Suspend = $false
    Update-Count
}

function New-DashboardPage {
    $p = New-Object System.Windows.Forms.Panel
    $p.Dock = 'Fill'
    $p.Visible = $false
    $p.AutoScroll = $true
    $p.BackColor = $script:C.Bg

    $tb = New-Object System.Windows.Forms.TextBox
    $tb.Multiline = $true; $tb.ReadOnly = $true
    $tb.BorderStyle = 'None'
    $tb.BackColor = $script:C.Panel; $tb.ForeColor = $script:C.Text
    $tb.Font = New-Object System.Drawing.Font('Consolas', 10)
    $tb.Location = New-Object System.Drawing.Point(16, 16)
    $tb.Size = New-Object System.Drawing.Size(900, 300)
    $tb.Text = (Get-DashboardText)
    [void]$p.Controls.Add($tb)

    $lb = New-Lbl 'Quick presets  (they only TICK boxes - nothing changes until you press Apply selected)' 10 $true
    $lb.Location = New-Object System.Drawing.Point(16, 332)
    [void]$p.Controls.Add($lb)

    $defs = @(
        @{ N = 'Office-Safe';  P = 'OfficeSafe';  X = 16;  D = 'Only safe tweaks. No app removal,' + "`r`n" + 'no startup changes. Best for ministry PCs.' },
        @{ N = 'Performance';  P = 'Performance'; X = 316; D = 'Safe + moderate (SysMain, search index,' + "`r`n" + 'power plan) + removes consumer apps.' },
        @{ N = 'Aggressive';   P = 'Aggressive';  X = 616; D = 'Everything incl. defrag, DISM and startup' + "`r`n" + 'items. Review each page first.' }
    )
    foreach ($d in $defs) {
        $b = New-Btn $d.N 280 44 -Primary
        $b.Font = New-Object System.Drawing.Font('Segoe UI', 11, [System.Drawing.FontStyle]::Bold)
        $b.Location = New-Object System.Drawing.Point($d.X, 364)
        $b.Tag = $d.P
        $b.Add_Click({ Set-Preset -Preset ([string]$this.Tag) })
        [void]$p.Controls.Add($b)
        $dl = New-Lbl $d.D 9 $false $script:C.Muted
        $dl.Location = New-Object System.Drawing.Point($d.X, 414)
        [void]$p.Controls.Add($dl)
    }
    $bc = New-Btn 'Clear all ticks' 140 30
    $bc.Location = New-Object System.Drawing.Point(16, 470)
    $bc.Add_Click({ Clear-AllSelections })
    [void]$p.Controls.Add($bc)

    $legend = New-Lbl 'Risk colours:   Safe = green   Moderate = yellow   Aggressive = red   Optional = grey (personal preference, never auto-ticked)' 9 $false $script:C.Muted
    $legend.Location = New-Object System.Drawing.Point(16, 516)
    [void]$p.Controls.Add($legend)
    return $p
}

# ------------------------------------------------------------------------------
#  running the engine
# ------------------------------------------------------------------------------
function Write-GuiLog {
    param([string]$Text)
    if ($script:LogBox) { $script:LogBox.AppendText(("{0:HH:mm:ss} [GUI  ] {1}`r`n" -f (Get-Date), $Text)) }
}

function Start-Engine {
    param([string]$Arguments, [string]$LogPath)
    $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $main  = Join-Path $script:Root 'Optimizer.ps1'
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $psExe
    $psi.Arguments = ('-NoProfile -ExecutionPolicy Bypass -File "{0}" {1}' -f $main, $Arguments)
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $script:CurLog = $LogPath
    $script:LogPos = 0
    Set-Busy $true
    $script:Proc = [System.Diagnostics.Process]::Start($psi)
    $script:Timer.Start()
}

function Read-LogTail {
    if (-not $script:CurLog -or -not (Test-Path -LiteralPath $script:CurLog)) { return }
    try {
        $fs = [System.IO.File]::Open($script:CurLog, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        [void]$fs.Seek($script:LogPos, [System.IO.SeekOrigin]::Begin)
        $sr = New-Object System.IO.StreamReader($fs)
        $txt = $sr.ReadToEnd()
        $script:LogPos = $fs.Position
        $sr.Close()
        if ($txt) { $script:LogBox.AppendText($txt) }
    } catch { }
}

function Start-Apply {
    if ($script:Busy) { return }
    $ids = @(); $stup = @(); $apps = @(); $long = $false
    foreach ($lv in $script:Lists.Values) {
        foreach ($i in $lv.Items) {
            if ($i.Checked) {
                $ids += [string]$i.Tag
                $t = Get-TweakById -Id ([string]$i.Tag)
                if ($t -and $t.Long) { $long = $true }
            }
        }
    }
    foreach ($i in $script:LvStartup.Items) { if ($i.Checked) { $stup += $i.Tag } }
    foreach ($i in $script:LvApps.Items)    { if ($i.Checked) { $apps += [string]$i.Tag } }
    $total = $ids.Count + $stup.Count + $apps.Count
    if ($total -eq 0) {
        [void][System.Windows.Forms.MessageBox]::Show('Nothing is ticked. Pick a preset on the Dashboard or tick items on the pages.', 'PC Optimizer')
        return
    }
    $msg = ("Apply {0} selected item(s)?`r`n`r`nTweaks: {1}   Startup items: {2}   Apps to remove: {3}" -f $total, $ids.Count, $stup.Count, $apps.Count)
    if ($script:ChkDry.Checked) { $msg += "`r`n`r`nDRY RUN is ON - nothing will be changed, only reported." }
    else {
        if ($script:ChkRestore.Checked) { $msg += "`r`n`r`nA System Restore point will be attempted first." }
        $msg += "`r`nEvery change is journaled and can be reverted from the Backups page."
    }
    if ($long) { $msg += "`r`n`r`nWARNING: a long task (defrag / DISM / Disk Cleanup) is selected - this can take 30+ minutes." }
    $r = [System.Windows.Forms.MessageBox]::Show($msg, 'Confirm', 'YesNo', 'Question')
    if ($r -ne 'Yes') { return }

    Initialize-Folders
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $logPath  = Join-Path $script:LogDir ("run-{0}.log" -f $stamp)
    $planPath = Join-Path $script:LogDir ("plan-{0}.json" -f $stamp)
    $plan = [pscustomobject]@{
        Label = 'GUI'; DryRun = [bool]$script:ChkDry.Checked; RestorePoint = [bool]$script:ChkRestore.Checked
        LogFile = $logPath; Ids = $ids; Startup = $stup; Apps = $apps
    }
    $plan | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $planPath -Encoding UTF8
    $script:LogBox.Clear()
    Start-Engine -Arguments ('-Plan "{0}"' -f $planPath) -LogPath $logPath
}

function Start-UndoFile {
    param([string]$File)
    if ($script:Busy) { return }
    $r = [System.Windows.Forms.MessageBox]::Show(("Revert all changes recorded in`r`n{0} ?" -f (Split-Path -Leaf $File)), 'Undo', 'YesNo', 'Question')
    if ($r -ne 'Yes') { return }
    Initialize-Folders
    $logPath = Join-Path $script:LogDir ("undo-{0:yyyyMMdd-HHmmss}.log" -f (Get-Date))
    $script:LogBox.Clear()
    Start-Engine -Arguments ('-Undo "{0}" -LogFile "{1}"' -f $File, $logPath) -LogPath $logPath
}

function Start-UndoSelected {
    $lv = $script:LvBackups
    if ($lv.SelectedItems.Count -eq 0) { [void][System.Windows.Forms.MessageBox]::Show('Select a journal first.', 'PC Optimizer'); return }
    Start-UndoFile -File ([string]$lv.SelectedItems[0].Tag)
}

function Start-UndoLast {
    $j = Get-JournalList | Where-Object { -not $_.Undone } | Select-Object -First 1
    if (-not $j) { [void][System.Windows.Forms.MessageBox]::Show('No active journal found - nothing to undo.', 'PC Optimizer'); return }
    Start-UndoFile -File $j.File
}

# ------------------------------------------------------------------------------
#  navigation + main window
# ------------------------------------------------------------------------------
function Show-Page {
    param([string]$Key, [string]$Title, [string]$Sub)
    foreach ($k in $script:Pn.Keys) { $script:Pn[$k].Visible = ($k -eq $Key) }
    foreach ($k in $script:NavBtns.Keys) {
        if ($k -eq $Key) { $script:NavBtns[$k].BackColor = $script:C.Panel2 } else { $script:NavBtns[$k].BackColor = $script:C.Side }
    }
    $script:LblHeader.Text = $Title.Replace('&&', '&')
    $script:LblSub.Text = $Sub
    if ($Key -eq 'Apps' -and -not $script:AppsLoaded) { Load-AppsList }
    if ($Key -eq 'Backups') { Load-Backups }
}

function Show-MainWindow {
    [System.Windows.Forms.Application]::EnableVisualStyles()
    if (-not $script:Sys) { $script:Sys = Get-SystemProfile }

    $form = New-Object System.Windows.Forms.Form
    $script:Form = $form
    $form.Text = 'PC Optimizer  -  by Shitiz Rana (rana-utils)'
    $form.Size = New-Object System.Drawing.Size(1240, 800)
    $form.MinimumSize = New-Object System.Drawing.Size(1000, 640)
    $form.StartPosition = 'CenterScreen'
    $form.BackColor = $script:C.Bg
    $form.ForeColor = $script:C.Text
    $form.Font = New-Object System.Drawing.Font('Segoe UI', 9)

    # --- right side container
    $main = New-Object System.Windows.Forms.Panel
    $main.Dock = 'Fill'

    $header = New-Object System.Windows.Forms.Panel
    $header.Dock = 'Top'; $header.Height = 64; $header.BackColor = $script:C.Bg
    $script:LblHeader = New-Lbl 'Dashboard' 15 $true
    $script:LblHeader.Location = New-Object System.Drawing.Point(16, 8)
    $script:LblSub = New-Lbl '' 9 $false $script:C.Muted
    $script:LblSub.Location = New-Object System.Drawing.Point(18, 38)
    [void]$header.Controls.Add($script:LblHeader)
    [void]$header.Controls.Add($script:LblSub)

    $log = New-Object System.Windows.Forms.TextBox
    $log.Multiline = $true; $log.ReadOnly = $true; $log.ScrollBars = 'Vertical'
    $log.Dock = 'Bottom'; $log.Height = 170
    $log.BackColor = [System.Drawing.Color]::FromArgb(12, 13, 17)
    $log.ForeColor = [System.Drawing.Color]::FromArgb(190, 230, 190)
    $log.Font = New-Object System.Drawing.Font('Consolas', 9)
    $log.BorderStyle = 'None'
    $script:LogBox = $log

    $bar = New-Object System.Windows.Forms.FlowLayoutPanel
    $bar.Dock = 'Bottom'; $bar.Height = 54
    $bar.Padding = New-Object System.Windows.Forms.Padding(10, 10, 0, 0)
    $bar.BackColor = $script:C.Side
    $script:ChkDry = New-Object System.Windows.Forms.CheckBox
    $script:ChkDry.Text = 'Dry run (only report)'
    $script:ChkDry.AutoSize = $true; $script:ChkDry.ForeColor = $script:C.Text
    $script:ChkDry.Margin = New-Object System.Windows.Forms.Padding(0, 6, 14, 0)
    $script:ChkRestore = New-Object System.Windows.Forms.CheckBox
    $script:ChkRestore.Text = 'Create restore point'
    $script:ChkRestore.AutoSize = $true; $script:ChkRestore.Checked = $true; $script:ChkRestore.ForeColor = $script:C.Text
    $script:ChkRestore.Margin = New-Object System.Windows.Forms.Padding(0, 6, 14, 0)
    $script:LblCount = New-Lbl 'Selected: 0 item(s)' 10 $true $script:C.Accent
    $script:LblCount.Margin = New-Object System.Windows.Forms.Padding(0, 7, 20, 0)
    $script:BtnApply = New-Btn 'Apply selected' 150 32 -Primary
    $script:BtnApply.Add_Click({ Start-Apply })
    $script:BtnUndoLast = New-Btn 'Undo last change' 150 32
    $script:BtnUndoLast.Add_Click({ Start-UndoLast })
    foreach ($c in @($script:ChkDry, $script:ChkRestore, $script:LblCount, $script:BtnApply, $script:BtnUndoLast)) { [void]$bar.Controls.Add($c) }

    $pages = New-Object System.Windows.Forms.Panel
    $pages.Dock = 'Fill'

    # --- pages
    $script:Pn['Dash'] = New-DashboardPage
    foreach ($pg in $script:Pages) {
        if ($pg.Key -eq 'Startup') { $script:Pn['Startup'] = New-StartupPage }
        elseif ($pg.Key -eq 'Cleanup') { $script:Pn['Cleanup'] = New-TweakPage -Key 'Cleanup' -Cats $pg.Cats -WithSize }
        else { $script:Pn[$pg.Key] = New-TweakPage -Key $pg.Key -Cats $pg.Cats }
    }
    $script:Pn['Apps'] = New-AppsPage
    $script:Pn['Backups'] = New-BackupsPage
    foreach ($k in $script:Pn.Keys) { [void]$pages.Controls.Add($script:Pn[$k]) }

    [void]$main.Controls.Add($pages)
    [void]$main.Controls.Add($header)
    [void]$main.Controls.Add($bar)
    [void]$main.Controls.Add($log)
    $pages.BringToFront()

    # --- sidebar
    $side = New-Object System.Windows.Forms.Panel
    $side.Dock = 'Left'; $side.Width = 230; $side.BackColor = $script:C.Side
    $brand = New-Lbl 'PC Optimizer' 14 $true $script:C.Accent
    $brand.Location = New-Object System.Drawing.Point(16, 16)
    [void]$side.Controls.Add($brand)

    $nav = @(
        @{ K = 'Dash';     T = 'Dashboard';                       S = 'System overview and quick presets' },
        @{ K = 'Cleanup';  T = 'Cleanup (temp / junk)';           S = 'Free disk space. Use Scan sizes to preview.' },
        @{ K = 'Services'; T = 'Services';                        S = 'Background services that waste RAM and HDD time (biggest win for 8 GB + HDD)' },
        @{ K = 'Startup';  T = 'Startup && Background';           S = 'Programs and tasks that start with Windows' },
        @{ K = 'Visual';   T = 'Animations && Visual Effects';    S = 'Cheaper graphics = snappier old PC' },
        @{ K = 'Power';    T = 'Power && Disk';                   S = 'Power plan, HDD behaviour, hibernation, defrag' },
        @{ K = 'Privacy';  T = 'Privacy, AI && Gaming';           S = 'Telemetry, suggestions, Copilot / Recall, Game Bar' },
        @{ K = 'WinUI';    T = 'Windows UI';                      S = 'Taskbar, Start, Explorer, multitasking, update behaviour' },
        @{ K = 'Apps';     T = 'Debloat Apps';                    S = 'Remove preinstalled consumer apps' },
        @{ K = 'Backups';  T = 'Backups && Undo';                 S = 'Every applied run is journaled - revert any of them here' }
    )
    $y = 64
    foreach ($n in $nav) {
        $b = New-Object System.Windows.Forms.Button
        $b.Text = '   ' + $n.T
        $b.TextAlign = 'MiddleLeft'
        $b.FlatStyle = 'Flat'; $b.FlatAppearance.BorderSize = 0
        $b.Size = New-Object System.Drawing.Size(230, 42)
        $b.Location = New-Object System.Drawing.Point(0, $y)
        $b.BackColor = $script:C.Side; $b.ForeColor = $script:C.Text
        $b.Font = New-Object System.Drawing.Font('Segoe UI', 10)
        $b.Cursor = [System.Windows.Forms.Cursors]::Hand
        $b.Tag = @($n.K, $n.T, $n.S)
        $b.Add_Click({ Show-Page -Key $this.Tag[0] -Title $this.Tag[1] -Sub $this.Tag[2] })
        $script:NavBtns[$n.K] = $b
        [void]$side.Controls.Add($b)
        $y += 44
    }
    $script:RepoUrl  = 'https://github.com/rana-utils/PC-Optimizer'
    $script:OwnerUrl = 'https://github.com/rana-utils'

    $credit = New-Lbl 'Created by Shitiz Rana' 9 $true $script:C.Text
    $credit.Location = New-Object System.Drawing.Point(16, 640)
    $credit.Anchor = 'Bottom, Left'
    [void]$side.Controls.Add($credit)

    $lnk = New-Object System.Windows.Forms.LinkLabel
    $lnk.Text = 'github.com/rana-utils'
    $lnk.AutoSize = $true
    $lnk.UseMnemonic = $false
    $lnk.Font = New-Object System.Drawing.Font('Segoe UI', 9)
    $lnk.LinkColor = $script:C.Accent
    $lnk.ActiveLinkColor = [System.Drawing.Color]::White
    $lnk.VisitedLinkColor = $script:C.Accent
    $lnk.LinkBehavior = 'HoverUnderline'
    $lnk.Cursor = [System.Windows.Forms.Cursors]::Hand
    $lnk.Location = New-Object System.Drawing.Point(16, 662)
    $lnk.Anchor = 'Bottom, Left'
    $lnk.Add_Click({ try { Start-Process $script:OwnerUrl } catch { } })
    [void]$side.Controls.Add($lnk)

    $more = New-Lbl 'More tools by me' 8 $false $script:C.Muted
    $more.Location = New-Object System.Drawing.Point(16, 684)
    $more.Anchor = 'Bottom, Left'
    [void]$side.Controls.Add($more)

    $lnk2 = New-Object System.Windows.Forms.LinkLabel
    $lnk2.Text = 'Open this project on GitHub'
    $lnk2.AutoSize = $true
    $lnk2.UseMnemonic = $false
    $lnk2.Font = New-Object System.Drawing.Font('Segoe UI', 8)
    $lnk2.LinkColor = $script:C.Accent
    $lnk2.VisitedLinkColor = $script:C.Accent
    $lnk2.LinkBehavior = 'HoverUnderline'
    $lnk2.Cursor = [System.Windows.Forms.Cursors]::Hand
    $lnk2.Location = New-Object System.Drawing.Point(16, 702)
    $lnk2.Anchor = 'Bottom, Left'
    $lnk2.Add_Click({ try { Start-Process $script:RepoUrl } catch { } })
    [void]$side.Controls.Add($lnk2)

    $thanks = New-Lbl 'Inspired by Win11Debloat (MIT)' 8 $false $script:C.Muted
    $thanks.Location = New-Object System.Drawing.Point(16, 724)
    $thanks.Anchor = 'Bottom, Left'
    [void]$side.Controls.Add($thanks)

    [void]$form.Controls.Add($main)
    [void]$form.Controls.Add($side)
    $main.BringToFront()

    # --- timer that tails the engine log
    $script:Timer = New-Object System.Windows.Forms.Timer
    $script:Timer.Interval = 500
    $script:Timer.Add_Tick({
        Read-LogTail
        if ($script:Proc -and $script:Proc.HasExited) {
            $script:Timer.Stop()
            Read-LogTail
            Set-Busy $false
            if ($script:Pn['Backups'].Visible) { Load-Backups }
        }
    })

    $form.Add_FormClosing({
        param($s, $e)
        if ($script:Busy) {
            $r = [System.Windows.Forms.MessageBox]::Show('A run is still in progress. Close anyway? (the run continues in the background)', 'PC Optimizer', 'YesNo', 'Warning')
            if ($r -ne 'Yes') { $e.Cancel = $true }
        }
    })

    $form.Add_Shown({
        Load-StartupItems
        Show-Page -Key 'Dash' -Title 'Dashboard' -Sub 'System overview and quick presets'
        Update-Count
        if ($script:Sys.IsDomain) { Write-GuiLog 'Domain-joined PC detected - prefer the Office-Safe preset.' }
        if (-not (Test-IsAdmin)) { Write-GuiLog 'WARNING: not running as Administrator - most changes will fail. Use Run.bat.' }
    })

    [void]$form.ShowDialog()
}
