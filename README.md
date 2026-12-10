# OEMWrapPS

PowerShell module wrapping OEM hardware management functions for Dell and HP devices.

## Overview

OEMWrapPS consolidates commonly used OEM hardware management functions into a single PowerShell module. It includes functions for Dell BIOS management, Dell Command Update (DCU), native Dell model-catalog update scanning and installation, Dell warranty retrieval, and HP Image Assistant (HPIA) platform support.

## Installation

```powershell
# Install from PowerShell Gallery
Install-Module -Name OEMWrapPS -Repository PSGallery
Import-Module OEMWrapPS

# Or clone this repository and import the local module
Import-Module .\OEMWrapPS.psd1
```

## Included Functions

### Dell – BIOS (via WMI/CIM)

Source: [Public/Dell-BIOS-Functions.ps1](https://github.com/gwblok/OEMWrapPS/blob/main/Public/Dell-BIOS-Functions.ps1)

| Function | Description |
|---|---|
| `Test-DellBIOSWMISupport` | Verifies if the device supports Dell BIOS WMI management |
| `Test-DellBIOSPassword` | Checks if a BIOS Admin or System password is currently set |
| `Get-DellBIOSSetting` | Retrieves BIOS settings from the device |
| `Set-DellBIOSSetting` | Modifies BIOS settings on the device |
| `Set-DellBIOSAdminPassword` | Simplified function to set, change, or remove BIOS Admin password |

`Get-DellBIOSSetting` includes enumeration, string, and integer attributes.
Integer attributes expose `LowerBound`, `UpperBound`, and `ScalarIncrement`:

```powershell
Get-DellBIOSSetting -SettingName AutoOnHr, AutoOnMn |
    Format-Table AttributeName, CurrentValue, LowerBound, UpperBound, ScalarIncrement
```

Integer settings can be passed to `Set-DellBIOSSetting` as strings. The BIOS
controls whether a setting is writable; for example, an Auto On time may be
read-only when Auto On is disabled.

### Dell – Command Update (DCU)

Source: [Public/Dell.DCU](Public/Dell.DCU)

| Function | Description |
|---|---|
| `Get-DellSupportedModels` | Retrieves supported Dell models from the DCU XML catalog |
| `Get-DellDriverPackXML` | Downloads and parses the Dell Driver Pack catalog XML |
| `Get-DCUVersion` | Returns the installed Dell Command Update version |
| `Get-DCUInstallDetails` | Returns DCU install details (version, app type, path) |
| `Get-DCUAppUpdates` | Retrieves available app updates from DCU |
| `Set-DCUSettings` | Configures DCU settings via dcu-cli.exe, including schedules, deferrals, delay days, and update filters |
| `Get-DCUSettings` | Lists current DCU settings from the registry |
| `Invoke-DCU` | Invokes DCU actions (scan, apply updates, etc.) |
| `Get-DCUUpdateList` | Retrieves the list of available updates from DCU |
| `Get-DellDeviceDetails` | Retrieves Dell device details (model, system ID) |
| `Get-DellDeviceDriverPack` | Retrieves the driver pack for a Dell device |
| `Get-DellBIOSUpdates` | Retrieves BIOS updates; `-Details` returns BIOS status, and `-Flash` installs the latest update with Dell DUP exit-code and log details |

`Get-DCUExitInfo` and `Get-DUPExitInfo` remain internal helpers used by the Dell DCU and BIOS update commands.

`Set-DCUSettings` supports hard-coded or scripted configuration for:

- Installation and restart deferrals.
- Schedule mode, daily time, weekly day/time, and monthly week/day/time.
- Delay days for excluding recently released updates.
- Device category filters such as audio, video, network, chipset, storage, input, and others.
- Severity filters such as security, critical, recommended, and optional.
- Update type filters such as BIOS, firmware, driver, application, utility, and others.

Use `-Classic` to restrict `Get-DCUAppUpdates` to the classic (non-Universal)
Dell Command Update package:

```powershell
Get-DCUAppUpdates -SystemSKUNumber 0C08 -Classic -Latest
Get-DCUAppUpdates -Classic -DownloadPath C:\Downloads\DCU
Get-DCUAppUpdates -Classic -Install
```

The switch applies to listing, downloads, and installation. Without it, only
Windows Universal packages are selected, regardless of catalog order or
whether a newer classic version exists. Versions are sorted numerically;
release date breaks version ties. An unavailable requested edition or invalid
catalog version throws instead of silently choosing another edition.
The function does not uninstall or convert an existing installation; the installed-version check still
skips installation when the installed version is equal or newer.

Downloads report BITS failures before retrying with `Invoke-WebRequest`.
Failed HTTP downloads and missing or empty installers throw rather than
returning a download path or attempting installation.

`Get-DCUAppUpdates -Install` installs the latest catalog-listed Dell Command
Update package when it is newer than the installed version. The Dell Update
Package is run with `/s /l="<log>"`; the `IGNOREOOBE` property is not passed on
the command line because the Dell Update Package wrapper does not accept it.
For DCU 5.7.1 and later, after a successful install (including an automatic
prerequisite retry) the function sets and verifies
`HKLM\SOFTWARE\DELL\UpdateService\Service\UpdateScheduler\IgnoreOOBE` as a
DWORD with value `1`, which is what allows Dell Command Update to run while
Windows OOBE is active. Dell documents this registry method in [How to Allow
Dell Command Update to Run During the Windows Out-of-Box
Experience](https://www.dell.com/support/kbdoc/en-us/000497911/how-to-allow-dell-command-update-to-run-during-the-windows-out-of-box-experience?lang=en).

On success, `Get-DCUAppUpdates -Install` returns an object containing `Version`,
`ExitCode`, `CodeName`, `Description`, `LogPath`, `Success`, and
`RebootRequired`. Dell DUP exit codes `0` and `2` are treated as success, where
`2` means a reboot is required. Any other exit code throws a terminating error
so calling scripts and task sequences fail instead of reporting success.

Use `Get-DellBIOSUpdates -Details` to return a status object with:

- `CurrentBIOSVersion` and `CurrentBIOSReleaseDate`
- `LatestBIOSVersion` and `LatestBIOSReleaseDate`
- `UpdateAvailable`
- `BIOSIsCurrent`
- `ReleasesSinceCurrent`, the count of distinct BIOS releases newer than the installed version

For example, a system running BIOS 1.37 with BIOS 1.38 available returns
`ReleasesSinceCurrent` as `1`.

#### BIOS Flash Results

Use `Get-DellBIOSUpdates -Flash` to download and silently run the latest Dell
BIOS update. The function returns an object containing `ExitCode`, `CodeName`,
`Description`, `LogPath`, `Success`, and `RebootRequired`. Dell DUP exit code 2
is treated as a successful update that requires a reboot. The description and code name are
updated from the Dell installer log when it contains `Error:` or `Exit Code =`
entries; otherwise, the documented Dell DUP exit-code information is used.

Dell's BIOS DUP exit codes are documented in [Using DUP BIOS Updates With
Administrator Options](https://www.dell.com/support/kbdoc/en-us/000148745/dup-bios-updates).

### Dell – Client Updates (model catalog)

These commands evaluate Dell's model-specific update catalog against Windows device and driver inventory. They do not require Dell Command Update for scanning; installation requires an elevated session. Payloads are verified against the catalog SHA-256 digest and Dell Authenticode signature before installation.

`Install-DellUpdate` displays BITS download progress, clearly separates download and installation phases, and emits a completion summary with each update's status, exit code, and reboot requirement. Catalog matching evaluates the installed driver version branch so superseded INFs in the driver store do not create false pending updates.

Source: [Public/Dell.Client.Update](Public/Dell.Client.Update)

| Function | Description |
|---|---|
| `Get-DellUpdate` | Finds the newest applicable catalog package for each detected component; supports installed-state checks and Dell Command Update policy filters |
| `Install-DellUpdate` | Downloads, validates, and installs selected update objects; supports WhatIf, logging, registry/WMI reporting, and JSON history |
| `Get-DellUpdateHist` | Reads and filters local Dell update installation history |

### Dell – DCU Prerequisites

Source: [Public/Get-DCUPreReqDOTNet.ps1](https://github.com/gwblok/OEMWrapPS/blob/main/Public/Get-DCUPreReqDOTNet.ps1)

| Function | Description |
|---|---|
| `Test-UrlExists` | Tests whether a URL returns a successful response |
| `Get-LatestDotNetVersion` | Finds the latest available .NET runtime version for a major and minor version |
| `Install-DCUPreReqDOTNet` | Downloads and installs the required .NET Desktop Runtime prerequisite |

### Dell – Warranty

Source: [Public/Dell-Warranty-Functions.ps1](https://github.com/gwblok/OEMWrapPS/blob/main/Public/Dell-Warranty-Functions.ps1)

| Function | Description |
|---|---|
| `Get-DellWarrantyInfo` | Retrieves Dell warranty information using Dell Command Integration Suite |

### HP – Image Assistant (HPIA)

Source: [Public/HP.HPIA](Public/HP.HPIA)

| Function | Description |
|---|---|
| `Test-HPIASupport` | Tests if a given HP platform ID is supported by HPIA |
| `Get-HPDriverPackLatest` | Returns the latest driver pack available for an HP platform |
| `Install-HPIA` | Downloads and extracts the current HPIA release |
| `Invoke-HPIA` | Runs HPIA analysis, download, extract, or install operations |

### HP – Client Updates (native catalog)

These commands evaluate HP's platform-specific recommendation API against local Windows device, package, BIOS, and UWP state. They do not require HP Client Management Script Library (HP CMSL). Installation requires an elevated session.

Source: [Public/HP.Client.Update](Public/HP.Client.Update)

| Function | Description |
|---|---|
| `Get-HPUpdate` | Finds applicable HP SoftPaq updates. Supports `-Type` (`All`, `BIOS`, `Drivers`, `Software`, `Firmware`, `Accessories`) and `-ReleaseType` (`All`, `Critical`, `Recommended`, `Routine`) filters. |
| `Install-HPUpdate` | Downloads, validates, and silently installs selected HP SoftPaq update objects; supports WhatIf and JSON history. |
| `Get-HPUpdateHist` | Reads and filters local HP update installation history. |

When the running Windows release has no HP catalog yet, `Get-HPUpdate` uses the newest available supported release and works backward until it finds an HP catalog.

```powershell
Get-HPUpdate
Get-HPUpdate -Type Drivers
Get-HPUpdate | Install-HPUpdate -WhatIf
```

## File Locations

All downloads, working files, and logs are written under
`C:\ProgramData\OEMWrapPS`:

| Path | Contents |
| --- | --- |
| `DellCabDownloads` | Dell catalog cab downloads and extracted catalog XML |
| `DellBIOSUpdates` | Dell BIOS update packages downloaded by `Get-DellBIOSUpdates -Flash` |
| `Dell` | Dell warranty export and service tag files |
| `.NETInstallers` | .NET Desktop Runtime prerequisite installers |
| `HP`, `Catalogs\HPIA` | HP platform list, HPIA catalog cab/XML files, and HPIA release metadata |
| `Downloads\HPIA`, `Downloads\HPDriverPacks` | HPIA installation payloads and downloaded HP driver packs |
| `HPIA`, `Reports\HPIA` | Extracted HPIA executable and HPIA operation reports |
| `Catalogs`, `Downloads`, `History` | Dell and HP client update catalogs, payloads, and installation history |
| `Logs` | Dell Command Update CLI logs, Dell and HP update install logs, and HPIA offline sync logs |

## Requirements

- PowerShell 5.1 or higher
- For Dell BIOS functions: Dell device with WMI BIOS support (manufactured 2018 or newer), administrative privileges
- For Dell DCU functions: Dell Command Update installed
- For Dell Client Update functions: Windows on a Dell device for catalog scanning; elevated PowerShell for installation
- For HP Client Update functions: Windows on an HP device for catalog scanning; elevated PowerShell for installation
- For Dell Warranty functions: Dell Command Integration Suite (auto-downloaded if not present)
- For HP HPIA functions: HP device and internet access; HP Client Management Script Library (HP CMSL) is not required
- BIOS flashing may require administrative privileges, BitLocker suspension, a charged battery, and a restart.

## Changelog

Version history and release details are tracked in [CHANGELOG.md](CHANGELOG.md).

## Credits

- Gary Blok ([@gwblok](https://github.com/gwblok)) – GARYTOWN.COM
- Sven Riebe ([@SvenRiebe](https://github.com/svenriebedell)) – Original Dell BIOS WMI implementation
