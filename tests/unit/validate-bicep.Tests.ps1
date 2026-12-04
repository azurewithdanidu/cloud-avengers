#Requires -Module Pester
<#
.SYNOPSIS
    Unit tests for validate-bicep.ps1 — static analysis only (no Azure calls).
#>
Describe "validate-bicep.ps1" {
    BeforeAll {
        $script:ScriptPath = "$PSScriptRoot/../../skills/module-organization/scripts/validate-bicep.ps1"
        $script:Content    = Get-Content $script:ScriptPath -Raw -ErrorAction SilentlyContinue
    }

    Context "File exists" {
        It "should exist at the expected path" {
            $script:ScriptPath | Should -Exist
        }
    }

    Context "Syntax check" {
        It "should parse without errors" {
            $errors = @()
            $null = [System.Management.Automation.Language.Parser]::ParseFile(
                $script:ScriptPath, [ref]$null, [ref]$errors)
            $errors.Count | Should -Be 0
        }
    }

    Context "Core behaviours" {
        It "should call az bicep build" {
            $script:Content | Should -Match "bicep build"
        }

        It "should call az bicep restore" {
            $script:Content | Should -Match "bicep restore"
        }

        It "should recurse over .bicep files" {
            $script:Content | Should -Match "\.bicep"
        }

        Context 'Fail-closed what-if validation' {
            BeforeAll {
                $script:Pwsh = (Get-Process -Id $PID).Path
                $script:Root = Join-Path $TestDrive 'bicep'
                New-Item -ItemType Directory -Path (Join-Path $script:Root 'parameters/dev') -Force | Out-Null
                "targetScope = 'subscription'" | Set-Content (Join-Path $script:Root 'main.compute.bicep')
                "using '../../main.compute.bicep'" | Set-Content (Join-Path $script:Root 'parameters/dev/compute.bicepparam')
                $script:Runner = Join-Path $TestDrive 'runner.ps1'
                @(
                    'param($Validator, $Root, $Json, [int]$ExitCode = 0)'
                    'function az {'
                    '    if ($args[0] -eq "deployment") {'
                    '        $global:LASTEXITCODE = $ExitCode'
                    '        $Json'
                    '    } else { $global:LASTEXITCODE = 0 }'
                    '}'
                    '& $Validator -BicepRoot $Root -Environment dev -Location eastus'
                    'exit $LASTEXITCODE'
                ) | Set-Content $script:Runner
            }

            It 'accepts valid results and rejects failed or malformed results' {
                foreach ($json in @('{"properties":{"changes":[]}}', 'not-json', '{}', '{"properties":{"changes":[{}]}}', '{"properties":{"changes":[{"changeType":"Delete","resourceId":"/storageAccounts/test"}]}}')) {
                    & $script:Pwsh -NoProfile -File $script:Runner -Validator $script:ScriptPath -Root $script:Root -Json $json
                    if ($json -eq '{"properties":{"changes":[]}}') {
                        $LASTEXITCODE | Should -Be 0
                    } else {
                        $LASTEXITCODE | Should -Not -Be 0 -Because $json
                    }
                }
                & $script:Pwsh -NoProfile -File $script:Runner -Validator $script:ScriptPath -Root $script:Root -Json '{"properties":{"changes":[]}}' -ExitCode 1
                $LASTEXITCODE | Should -Not -Be 0
            }

            It "accepts the CLI's top-level changes shape" {
                & $script:Pwsh -NoProfile -File $script:Runner -Validator $script:ScriptPath -Root $script:Root -Json '{"status":"Succeeded","changes":[]}'
                $LASTEXITCODE | Should -Be 0
                & $script:Pwsh -NoProfile -File $script:Runner -Validator $script:ScriptPath -Root $script:Root -Json '{"status":"Succeeded","changes":[{"changeType":"Delete","resourceId":"/storageAccounts/test"}]}'
                $LASTEXITCODE | Should -Not -Be 0
            }

            It 'rejects a group without parameters' {
                "targetScope = 'subscription'" | Set-Content (Join-Path $script:Root 'main.data.bicep')
                & $script:Pwsh -NoProfile -File $script:Runner -Validator $script:ScriptPath -Root $script:Root -Json '{"properties":{"changes":[]}}'
                $LASTEXITCODE | Should -Not -Be 0
            }
        }

        Context 'Standalone Bicep CLI fallback' {
            BeforeAll {
                $script:Pwsh = (Get-Process -Id $PID).Path
                $script:BicepRoot = Join-Path $TestDrive 'bicep-only'
                New-Item -ItemType Directory -Path $script:BicepRoot -Force | Out-Null
                "targetScope = 'subscription'" | Set-Content (Join-Path $script:BicepRoot 'main.compute.bicep')
                $script:BicepLog = Join-Path $TestDrive 'bicep.log'
                $script:BicepRunner = Join-Path $TestDrive 'bicep-runner.ps1'
                @(
                    'param($Validator, $Root, $Log, [int]$BuildExit = 0, [string]$Environment = "")'
                    '$env:PATH = ""'
                    'function bicep {'
                    '    Add-Content -Path $Log -Value ("bicep " + ($args -join " "))'
                    '    $global:LASTEXITCODE = if ($args[0] -eq "build") { $BuildExit } else { 0 }'
                    '}'
                    'if ($Environment) { & $Validator -BicepRoot $Root -Environment $Environment -Location eastus } else { & $Validator -BicepRoot $Root }'
                    'exit $LASTEXITCODE'
                ) | Set-Content $script:BicepRunner
            }

            It 'uses bicep restore and build when az is absent' {
                & $script:Pwsh -NoProfile -File $script:BicepRunner -Validator $script:ScriptPath -Root $script:BicepRoot -Log $script:BicepLog
                $LASTEXITCODE | Should -Be 0
                $log = Get-Content $script:BicepLog
                ($log -match '^bicep restore .*main\.compute\.bicep --force$').Count | Should -Be 1
                ($log -match '^bicep build .*main\.compute\.bicep --stdout$').Count | Should -Be 1
                & $script:Pwsh -NoProfile -File $script:BicepRunner -Validator $script:ScriptPath -Root $script:BicepRoot -Log $script:BicepLog -BuildExit 1
                $LASTEXITCODE | Should -Not -Be 0
            }

            It 'fails closed when what-if is requested without az' {
                & $script:Pwsh -NoProfile -File $script:BicepRunner -Validator $script:ScriptPath -Root $script:BicepRoot -Log $script:BicepLog -Environment dev
                $LASTEXITCODE | Should -Not -Be 0
            }
        }
    }
}
