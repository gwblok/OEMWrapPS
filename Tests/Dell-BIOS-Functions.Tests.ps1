<#
.SYNOPSIS
    Tests Dell BIOS attribute retrieval and integer setting calls.
.DESCRIPTION
    Uses mocked CIM responses to test Dell BIOS functions without changing firmware.
.EXAMPLE
    Invoke-Pester .\Tests\Dell-BIOS-Functions.Tests.ps1
.NOTES
    Author: Copilot
    Created: 2026-12-07
    Change History:
    2026-12-07: Added integer attribute regression tests.
#>

. (Join-Path $PSScriptRoot '..\Public\Dell-BIOS-Functions.ps1')

Describe 'Dell BIOS integer attributes' {
    BeforeEach {
        Mock Test-DellBIOSWMISupport { $true }
        Mock Get-CimInstance {
            $settings = switch ($ClassName) {
                'EnumerationAttribute' {
                    [pscustomobject]@{
                        CimSystemProperties = @{ ClassName = 'EnumerationAttribute' }
                        AttributeName = 'AutoOn'; CurrentValue = 'Everyday'; DefaultValue = 'Disabled'
                        PossibleValue = @('Disabled', 'Everyday'); ReadOnly = 0
                    }
                }
                'StringAttribute' {
                    [pscustomobject]@{
                        CimSystemProperties = @{ ClassName = 'StringAttribute' }
                        AttributeName = 'Asset'; CurrentValue = '123'; DefaultValue = ''
                        MinLength = 0; MaxLength = 10; ReadOnly = 0
                    }
                }
                'IntegerAttribute' {
                    [pscustomobject]@{
                        CimSystemProperties = @{ ClassName = 'IntegerAttribute' }
                        AttributeName = 'AutoOnHr'; CurrentValue = 6; DefaultValue = 0
                        LowerBound = 0; UpperBound = 23; ScalarIncrement = 1; ReadOnly = 0
                        Modifiers = '[ReadOnlyIf:AutoOn=Disabled]'
                    }
                    [pscustomobject]@{
                        CimSystemProperties = @{ ClassName = 'IntegerAttribute' }
                        AttributeName = 'AutoOnMn'; CurrentValue = 47; DefaultValue = 0
                        LowerBound = 0; UpperBound = 59; ScalarIncrement = 1; ReadOnly = 1
                    }
                }
            }
            if ($Filter) {
                $name = $Filter -replace "^AttributeName='|'$", ''
                $settings | Where-Object { $_.AttributeName -eq $name }
            }
            else {
                $settings
            }
        }
    }

    It 'returns integer settings and numeric limits alongside existing types' {
        $settings = @(Get-DellBIOSSetting)
        $settings.Count | Should Be 4
        ($settings | Where-Object AttributeName -eq 'AutoOn').AttributeType | Should Be 'Enumeration'
        ($settings | Where-Object AttributeName -eq 'Asset').AttributeType | Should Be 'String'
        $hour = $settings | Where-Object AttributeName -eq 'AutoOnHr'
        $hour.AttributeType | Should Be 'Integer'
        $hour.CurrentValue | Should Be 6
        $hour.LowerBound | Should Be 0
        $hour.UpperBound | Should Be 23
        $hour.ScalarIncrement | Should Be 1
        $hour.Modifiers | Should Be '[ReadOnlyIf:AutoOn=Disabled]'
        ($settings | Where-Object AttributeName -eq 'AutoOnMn').ReadOnly | Should Be $true
        ($settings | Where-Object AttributeName -eq 'Asset').MaxLength | Should Be 10
    }

    It 'finds requested integer settings alongside another type' {
        $settings = @(Get-DellBIOSSetting -SettingName AutoOnHr, AutoOnMn, Asset)
        $settings.Count | Should Be 3
        ($settings | Where-Object AttributeName -eq 'AutoOnMn').UpperBound | Should Be 59
        ($settings | Where-Object AttributeName -eq 'Asset').AttributeType | Should Be 'String'
    }

    It 'warns about missing names without dropping found integer settings' {
        $warnings = @()
        $settings = @(Get-DellBIOSSetting -SettingName AutoOnHr, Missing -WarningVariable warnings -WarningAction SilentlyContinue)
        $settings.Count | Should Be 1
        $settings[0].AttributeName | Should Be 'AutoOnHr'
        $warnings | Should Match 'Missing'
    }

    It 'surfaces an integer class query failure' {
        Mock Get-CimInstance { throw 'Integer provider failed' } -ParameterFilter { $ClassName -eq 'IntegerAttribute' }
        $queryErrors = @()
        $settings = Get-DellBIOSSetting -ErrorVariable queryErrors -ErrorAction SilentlyContinue
        $settings | Should BeNullOrEmpty
        $queryErrors | Should Match 'Integer provider failed'
    }

    It 'passes an integer value to the existing BIOS setter as a string' {
        Mock Test-DellBIOSPassword { $false }
        Mock Get-CimInstance { New-CimInstance -ClassName $ClassName -ClientOnly }
        Mock Invoke-CimMethod { [pscustomobject]@{ Status = 0 } }
        Set-DellBIOSSetting -SettingName AutoOnHr -SettingValue '6' | Should Be $true
        Assert-MockCalled Invoke-CimMethod -Times 1 -ParameterFilter {
            $MethodName -eq 'SetAttribute' -and
            $Arguments.AttributeName -eq 'AutoOnHr' -and
            $Arguments.AttributeValue -ceq '6' -and
            $Arguments.AttributeValue -is [string]
        }
    }
}
