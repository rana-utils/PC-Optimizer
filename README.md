# PC Optimizer

[![GitHub Release](https://img.shields.io/github/v/release/rana-utils/PC-Optimizer?style=for-the-badge&label=Latest%20release)](https://github.com/rana-utils/PC-Optimizer/releases/latest)
[![Windows](https://img.shields.io/badge/Windows-10%20%7C%2011-0078D4?style=for-the-badge&logo=windows&logoColor=white)](#)
[![PowerShell](https://img.shields.io/badge/PowerShell-5.1+-5391FE?style=for-the-badge&logo=powershell&logoColor=white)](#)
[![License](https://img.shields.io/badge/License-MIT-2D9F2D?style=for-the-badge)](LICENSE)

PC Optimizer is a lightweight, easy to use PowerShell tool that speeds up slow **Windows 10 and Windows 11** PCs, especially office machines with **8 GB RAM and a hard disk (HDD)** that hang or run slowly. It cleans junk, trims services, removes startup load, turns off heavy animations and tunes power and disk settings, all from one dark window. No installation required!

Every change is saved in an undo journal, so you can revert it with one click. A dry run mode shows what would change before anything is touched. Safe for office use: security, antivirus, VPN, remote support and DSC token startup items are protected.

![PC Optimizer Menu](/Assets/Images/menu.png)<img width="1639" height="921" alt="menu" src="https://github.com/user-attachments/assets/4d3326ff-32c5-4d38-957f-1fbc6b1fe1d5" />


## Usage

> [!Warning]
> Great care went into making sure this tool does not unintentionally break any OS functionality, but use at your own risk! Test on one PC first and follow your office IT policy. If you run into any issues, please report them [here](https://github.com/rana-utils/PC-Optimizer/issues).

### Quick method

Download & run the tool automatically via PowerShell.

1. Open PowerShell or Terminal.
2. Copy and paste the command below into PowerShell:

```PowerShell
& ([scriptblock]::Create((irm "https://raw.githubusercontent.com/rana-utils/PC-Optimizer/main/Get.ps1")))
```

3. Accept the Windows UAC prompt, the tool needs administrator rights.
4. Wait for the tool to download and open, then follow the on-screen instructions.

This method supports command-line options, for example a preview that changes nothing:

```PowerShell
& ([scriptblock]::Create((irm "https://raw.githubusercontent.com/rana-utils/PC-Optimizer/main/Get.ps1"))) -Preset OfficeSafe -DryRun
```

### Traditional method

<details>
  <summary>Manually download & run the tool.</summary><br/>

  1. [Download the latest version](https://github.com/rana-utils/PC-Optimizer/releases/latest), and extract the .ZIP file to your desired location.
  2. Navigate to the PC-Optimizer folder.
  3. Double click the `Run.bat` file to start the tool. NOTE: If the window immediately closes and nothing happens, try the advanced method below.
  4. Accept the Windows UAC prompt to run the tool as administrator, this is required for it to function.
  5. On the Dashboard pick a preset, review the pages on the left, tick **Dry run** the first time, then press **Apply selected**.
</details>

### Advanced method

<details>
  <summary>Manually download the tool & run it via PowerShell. Recommended for advanced users.</summary><br/>

  1. [Download the latest version](https://github.com/rana-utils/PC-Optimizer/releases/latest), and extract the .ZIP file to your desired location.
  2. Open PowerShell or Terminal as an administrator.
  3. Temporarily enable PowerShell execution by entering the following command:

  ```PowerShell
  Set-ExecutionPolicy Bypass -Scope Process -Force
  ```

  4. In PowerShell, navigate to the directory where the files were extracted. Example: `cd c:\PC-Optimizer`
  5. Now run the tool by entering the following command:

  ```PowerShell
  .\Optimizer.ps1
  ```

  Command-line options:

  ```PowerShell
  .\Optimizer.ps1 -Diagnose                              # system report
  .\Optimizer.ps1 -Preset OfficeSafe -DryRun             # preview only
  .\Optimizer.ps1 -Preset Performance -Yes               # apply without the Y/N question
  .\Optimizer.ps1 -Preset Aggressive -WithStartup -Yes   # also disable unprotected startup items
  .\Optimizer.ps1 -Cli                                   # text menu
  .\Optimizer.ps1 -UndoLast                              # revert the newest run
  ```

  Extra switches: `-NoRestorePoint`, `-LogFile <path>`.
</details>

## Presets

| Preset | For | What it does |
|---|---|---|
| **Office-Safe** | Ministry / domain PCs | Only safe tweaks: user-level cleanup, SysMain off, telemetry service off, visual effects, NTFS last-access, startup delay removal, Widgets and Chat off. No app removal, no startup changes. |
| **Performance** | Slow HDD + 8 GB PCs | Office-Safe plus moderate tweaks: Windows Search indexing off, High Performance plan (desktops), hibernate off (desktops), telemetry tasks off, update-cache cleanup, and removal of consumer apps. |
| **Aggressive** | Home / lab PCs | Everything above plus defrag (HDD) or TRIM (SSD), DISM and Disk Cleanup, Distributed Link Tracking off, background-apps policy, and unprotected startup items. |

> [!Tip]
> Presets only tick boxes. Nothing changes until you press **Apply selected**. Items marked *Optional* are personal preferences and are never ticked by a preset.

## Features

Below is an overview of the key features offered by PC Optimizer.

> [!Tip]
> All changes are journaled in `backups\journal-*.json` and can be reverted from the **Backups & Undo** page or with `-UndoLast`.

#### Cleanup (temp / junk)

- Clear user temp, Windows temp, browser cache (Chrome, Edge, Firefox) without touching passwords or bookmarks.
- Clear crash dumps, error reports, thumbnail cache, Recycle Bin, Windows Update cache and Delivery Optimization cache.
- Remove Windows.old and old setup files, and run DISM component store cleanup.
- **Scan sizes** shows how much space each item will free before you delete anything.

#### Services (biggest win for HDD + 8 GB)

- Disable SysMain (Superfetch), the most common cause of 100% disk usage on HDD.
- Disable telemetry, Xbox services, Maps, Retail Demo, Fax, Remote Registry, error reporting and geolocation.
- Optionally disable Windows Search indexing, phone and wallet services and link tracking.

#### Startup & Background

- Remove the startup app delay and stop Store apps from running in the background.
- Disable telemetry scheduled tasks that hammer the HDD after boot.
- See **every startup program** (Run keys, Startup folders, logon tasks) and disable it with a reversible switch.
- Security, antivirus, VPN, remote support and DSC items are marked **Protected** and cannot be ticked. Edit `config\protect-list.txt` to add your own.

#### Animations & Visual Effects

- Best-performance visual effects that keep ClearType and thumbnails.
- Turn off transparency, enable instant menus and a faster shutdown timeout.

#### Power & Disk

- Make sure the pagefile is system managed, stop the HDD from spinning down, High Performance plan on desktops.
- Turn off hibernation, turn off NTFS last-access writes.
- Defrag (HDD) or TRIM (SSD), detected automatically. Read-only disk error scan.

#### Privacy, AI & Gaming

- Disable telemetry, activity history, tips, suggestions and ads across Windows, lock screen and Edge.
- Disable Copilot, Windows Recall, Click to Do, and AI features in Edge, Paint and Notepad.
- Disable Xbox Game DVR and Game Bar.

#### Windows UI

- Taskbar, Start menu, File Explorer, multitasking and Windows Update behaviour tweaks.
- Restore the classic Windows 10 context menu, show file extensions, and more.

#### App Removal

- Remove a wide catalog of about 120 preinstalled apps, including consumer apps and HP, Dell, Lenovo, ASUS, Acer and MSI OEM apps. Only apps installed on your PC are listed.

## What is deliberately NOT touched

Windows Update service, Defender and antivirus, Print Spooler, scanner service (WIA), BITS, RPC, DHCP and DNS, Remote Desktop, Event Log, firewall, and domain or GPO settings. The tool never clears event logs.

## Customising

- `config\protect-list.txt` lists startup items that must never be disabled. Add your office attendance, DSC or AMC software.
- `modules\Catalog.ps1` holds every tweak as one `Add-Tweak` block. Add your own and it appears in the GUI automatically.

## Folder layout

```
PC-Optimizer/
  Run.bat              launcher (elevates, hides console for GUI)
  Get.ps1              online launcher, downloads and installs from GitHub
  Optimizer.ps1        entry point: GUI / CLI / plan runner / undo
  modules/
    Core.ps1           logging, system detection
    Engine.ps1         tracked changes, cleanup, startup manager, undo
    Catalog.ps1        all tweaks and the app catalog
    Gui.ps1            dark WinForms interface
  config/protect-list.txt
  Assets/Images/menu.png
  logs/  backups/
```

## Honest expectations

Software tuning gives roughly 30 to 40 percent on a slow HDD machine. Replacing the HDD with an SSD is the single biggest fix, and 8 GB RAM is fine for Windows 10 and 11 office work.

## Author

Created by **Shitiz Rana** ([rana-utils](https://github.com/rana-utils)). More tools: [github.com/rana-utils](https://github.com/rana-utils?tab=repositories)

## License

Released under the [MIT license](LICENSE). Tweak list and app catalog compiled with reference to [Win11Debloat](https://github.com/Raphire/Win11Debloat) by Raphire (MIT), see [NOTICE.md](NOTICE.md).
