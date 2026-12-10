<#
.SYNOPSIS
    Tests Dell Command Update edition selection and download failures.
.DESCRIPTION
    Mocks catalog access, downloads, and installation without installing software.
.EXAMPLE
    Invoke-Pester .\Tests\Get-DCUAppUpdates.Tests.ps1
.NOTES
    Author: Copilot
    Created: 2026-12-10
    Change History:
    2026-12-10: Added classic package selection regression tests.
    2026-12-10: Covered Universal defaults, numeric ordering, and transfer failures.
#>

. (Join-Path $PSScriptRoot '..\Public\Dell.DCU\Public\Get-DCUAppUpdates.ps1')
. (Join-Path $PSScriptRoot '..\Public\Dell.DCU\Public\Get-DCUUpdateList.ps1')
. (Join-Path $PSScriptRoot '..\Public\Dell.DCU\Public\Get-DCUVersion.ps1')
. (Join-Path $PSScriptRoot '..\Public\Dell.DCU\Private\Get-DUPExitInfo.ps1')

Describe 'Dell Command Update package selection' {
    BeforeEach {
        Mock Get-CimInstance { [pscustomobject]@{ Manufacturer = 'Dell Inc.'; SystemSKUNumber = '0C08' } }
        Mock Get-DCUUpdateList {
            [pscustomobject]@{ PackageID = 'UNIVERSAL'; Name = 'Dell Command | Update Windows Universal Application'; VendorVersion = '5.7.0'; Path = 'https://downloads.dell.com/universal.exe' }
            [pscustomobject]@{ PackageID = 'OLD'; Name = 'Dell Command | Update'; VendorVersion = '5.6.0'; Path = 'https://downloads.dell.com/classic-old.exe' }
            [pscustomobject]@{ PackageID = 'CLASSIC'; Name = 'Dell Command | Update'; VendorVersion = '5.7.0'; Path = 'https://downloads.dell.com/classic.exe' }
        }
        Mock Invoke-WebRequest { Set-Content -LiteralPath $OutFile -Value 'mock installer' }
        Mock Start-Process { [pscustomobject]@{ ExitCode = 0 } }
        Mock Get-DCUVersion { $false }
        Mock New-Item {} -ParameterFilter { $Path -like '*\DellCabExtract' }
    }

    It 'excludes Universal packages from the classic list' {
        $packages = @(Get-DCUAppUpdates -SystemSKUNumber 0C08 -Classic)
        $packages.Count | Should Be 2
        @($packages | Where-Object { $_.PackageID -eq 'UNIVERSAL' }).Count | Should Be 0
    }

    It 'selects the latest classic package' {
        (Get-DCUAppUpdates -SystemSKUNumber 0C08 -Classic -Latest).PackageID | Should Be 'CLASSIC'
    }

    It 'defaults to Universal even when classic is last with the same version' {
        @(Get-DCUAppUpdates -SystemSKUNumber 0C08).Count | Should Be 1
        (Get-DCUAppUpdates -SystemSKUNumber 0C08 -Latest).PackageID | Should Be 'UNIVERSAL'
    }

    It 'selects Universal even when a classic version is newer' {
        Mock Get-DCUUpdateList {
            [pscustomobject]@{ PackageID = 'UNIVERSAL'; Name = 'Dell Command | Update Windows Universal Application'; VendorVersion = '5.7.0' }
            [pscustomobject]@{ PackageID = 'CLASSIC'; Name = 'Dell Command | Update'; VendorVersion = '5.8.0' }
        }
        (Get-DCUAppUpdates -SystemSKUNumber 0C08 -Latest).PackageID | Should Be 'UNIVERSAL'
    }

    It 'orders selected versions numerically rather than alphabetically' {
        Mock Get-DCUUpdateList {
            [pscustomobject]@{ PackageID = 'NEW'; Name = 'Dell Command | Update Windows Universal Application'; VendorVersion = '5.10.0' }
            [pscustomobject]@{ PackageID = 'OLD'; Name = 'Dell Command | Update Windows Universal Application'; VendorVersion = '5.9.0' }
        }
        (Get-DCUAppUpdates -SystemSKUNumber 0C08 -Latest).PackageID | Should Be 'NEW'
    }

    It 'uses the release date to break version ties regardless of catalog order' {
        Mock Get-DCUUpdateList {
            [pscustomobject]@{ PackageID = 'NEW'; Name = 'Dell Command | Update Windows Universal Application'; VendorVersion = '5.7.0'; ReleaseDate = [datetime]'2026-12-10' }
            [pscustomobject]@{ PackageID = 'OLD'; Name = 'Dell Command | Update Windows Universal Application'; VendorVersion = '5.7.0'; ReleaseDate = [datetime]'2026-09-11' }
        }
        (Get-DCUAppUpdates -SystemSKUNumber 0C08 -Latest).PackageID | Should Be 'NEW'
    }

    It 'rejects an invalid selected catalog version' {
        Mock Get-DCUUpdateList {
            [pscustomobject]@{ Name = 'Dell Command | Update Windows Universal Application'; VendorVersion = 'invalid' }
        }
        { Get-DCUAppUpdates -Latest } | Should Throw 'Invalid Dell Command Update version'
    }

    It 'fails explicitly when Universal is unavailable instead of using classic' {
        Mock Get-DCUUpdateList {
            [pscustomobject]@{ Name = 'Dell Command | Update'; VendorVersion = '5.7.0' }
        }
        { Get-DCUAppUpdates -Latest } | Should Throw 'No Universal Dell Command Update package found'
    }

    It 'downloads only the selected classic package' {
        $destination = Join-Path $TestDrive 'Download'
        Get-DCUAppUpdates -Classic -DownloadPath $destination -UseWebRequest | Should Be (Join-Path $destination 'classic.exe')
        Assert-MockCalled Invoke-WebRequest -Times 1 -Exactly -Scope It -ParameterFilter { $Uri -eq 'https://downloads.dell.com/classic.exe' }
        Assert-MockCalled Start-Process -Times 0 -Exactly -Scope It
    }

    It 'installs only the selected classic package' {
        $destination = Join-Path $TestDrive 'Install'
        $result = Get-DCUAppUpdates -Classic -Install -DownloadPath $destination -UseWebRequest
        ($result | Where-Object { $_.Success -eq $true }).Version | Should Be ([version]'5.7.0')
        Assert-MockCalled Start-Process -Times 1 -Exactly -Scope It -ParameterFilter { $FilePath -eq (Join-Path $destination 'classic.exe') }
    }

    It 'downloads Universal by default regardless of catalog order' {
        $destination = Join-Path $TestDrive 'UniversalDownload'
        Get-DCUAppUpdates -DownloadPath $destination -UseWebRequest | Should Be (Join-Path $destination 'universal.exe')
        Assert-MockCalled Invoke-WebRequest -Times 1 -Exactly -Scope It -ParameterFilter { $Uri -eq 'https://downloads.dell.com/universal.exe' }
    }

    It 'installs Universal by default regardless of catalog order' {
        $destination = Join-Path $TestDrive 'UniversalInstall'
        $result = Get-DCUAppUpdates -Install -DownloadPath $destination -UseWebRequest
        ($result | Where-Object { $_.Success -eq $true }).Version | Should Be ([version]'5.7.0')
        Assert-MockCalled Start-Process -Times 1 -Exactly -Scope It -ParameterFilter { $FilePath -eq (Join-Path $destination 'universal.exe') }
    }

    It 'reports BITS failure and retries with WebRequest' {
        Mock Start-BitsTransfer { throw 'BITS unavailable' }
        $warnings = @()
        $destination = Join-Path $TestDrive 'Fallback'
        Get-DCUAppUpdates -DownloadPath $destination -WarningVariable warnings -WarningAction SilentlyContinue | Should Be (Join-Path $destination 'universal.exe')
        $warnings | Should Match 'BITS download failed'
        Assert-MockCalled Invoke-WebRequest -Times 1 -Exactly -Scope It
    }

    It 'terminates on a nonterminating download error without launching an installer' {
        Mock Invoke-WebRequest { Write-Error 'Download failed' }
        { Get-DCUAppUpdates -Install -DownloadPath (Join-Path $TestDrive 'Failed') -UseWebRequest } | Should Throw 'Download failed'
        Assert-MockCalled Start-Process -Times 0 -Exactly -Scope It
    }

    It 'rejects an empty downloaded installer' {
        Mock Invoke-WebRequest { [System.IO.File]::WriteAllBytes($OutFile, [byte[]]@()) }
        { Get-DCUAppUpdates -DownloadPath (Join-Path $TestDrive 'Empty') -UseWebRequest } | Should Throw 'Failed to download'
        Assert-MockCalled Start-Process -Times 0 -Exactly -Scope It
    }

    It 'does not launch an empty downloaded installer' {
        Mock Invoke-WebRequest { [System.IO.File]::WriteAllBytes($OutFile, [byte[]]@()) }
        { Get-DCUAppUpdates -Install -DownloadPath (Join-Path $TestDrive 'EmptyInstall') -UseWebRequest } | Should Throw 'Failed to download'
        Assert-MockCalled Start-Process -Times 0 -Exactly -Scope It
    }

    It 'terminates on an installer launch error rather than reporting completion' {
        Mock Start-Process { Write-Error 'Installer launch failed' }
        { Get-DCUAppUpdates -Install -DownloadPath (Join-Path $TestDrive 'LaunchFailure') -UseWebRequest } | Should Throw 'Installer launch failed'
    }

    It 'fails explicitly instead of falling back to Universal' {
        Mock Get-DCUUpdateList {
            [pscustomobject]@{ Name = 'Dell Command | Update Windows Universal Application'; VendorVersion = '5.8.0' }
        }
        { Get-DCUAppUpdates -SystemSKUNumber 0C08 -Classic -Latest } | Should Throw 'No classic Dell Command Update package found'
        Assert-MockCalled Invoke-WebRequest -Times 0 -Exactly -Scope It
        Assert-MockCalled Start-Process -Times 0 -Exactly -Scope It
    }
}
