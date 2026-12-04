#Requires -Module Pester
<#
.SYNOPSIS
    Unit tests for run-what-if.ps1 — static analysis only (no Azure calls).
#>
Describe "run-what-if.ps1" {
    BeforeAll {
        $script:ScriptPath = "$PSScriptRoot/../../skills/what-if-validation/scripts/run-what-if.ps1"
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

    Context "Required parameters" {
        foreach ($param in @("ResourceGroup", "Environment")) {
            It "should declare -$param parameter" -TestCases @(@{ ParamName = $param }) {
                param($ParamName)
                $ast = [System.Management.Automation.Language.Parser]::ParseFile(
                    $script:ScriptPath, [ref]$null, [ref]$null)
                $params = $ast.FindAll(
                    { $args[0] -is [System.Management.Automation.Language.ParameterAst] }, $true)
                $paramNames = $params | ForEach-Object { $_.Name.VariablePath.UserPath }
                $paramNames | Should -Contain $ParamName
            }
        }
    }

    Context "Output directory" {
        It "should reference the outputs/deployment-validation path" {
            $script:Content | Should -Match "outputs[/\\]deployment-validation"
        }
    }

    Context "Behaviour with a stubbed az" {
        BeforeAll {
            $script:Pwsh = (Get-Process -Id $PID).Path
            $script:Root = Join-Path $TestDrive 'bicep'
            $script:Work = Join-Path $TestDrive 'work'
            $script:Log  = Join-Path $TestDrive 'az.log'
            New-Item -ItemType Directory -Path (Join-Path $script:Root 'parameters/dev'), $script:Work -Force | Out-Null
            "targetScope = 'subscription'" | Set-Content (Join-Path $script:Root 'main.compute.bicep')
            "using '../../main.compute.bicep'" | Set-Content (Join-Path $script:Root 'parameters/dev/compute.bicepparam')
            $script:Runner = Join-Path $TestDrive 'runner.ps1'
            @'
param($Script, $Root, $Log, $WhatIf, [int]$WhatIfExit = 0, $Locations, [string]$Extra = '')
function az {
    "$args" | Add-Content $Log
    $global:LASTEXITCODE = 0
    switch -Wildcard ("$args") {
        'deployment sub what-if*'   { $global:LASTEXITCODE = $WhatIfExit; $WhatIf }
        'provider show*'            { $Locations }
        'policy state summarize*'   { '{"results":{"nonCompliantResources":0}}' }
        'storage account list*'     { '3' }
    }
}
$extraArgs = @{}
foreach ($e in ($Extra -split ',' | Where-Object { $_ })) { if ($e -eq 'NoDefer') { $extraArgs['NoDefer'] = $true } elseif ($e -like 'Group=*') { $extraArgs['Group'] = $e.Substring(6) } }
& $Script -BicepRoot $Root -Environment dev -Location australiaeast -OutputDir out @extraArgs *> $null
exit $LASTEXITCODE
'@ | Set-Content $script:Runner
            $script:Create = '{"properties":{"changes":[{"changeType":"Create","resourceId":"/subscriptions/0/resourceGroups/rg-orders-compute-dev-aue/providers/Microsoft.Web/sites/func-orders-dev"}]}}'

            function script:Invoke-WhatIf {
                param($WhatIf = $script:Create, [int]$WhatIfExit = 0, $Locations = '["East US","Australia East"]', [string[]]$Extra = @())
                Set-Content $script:Log ''
                Push-Location $script:Work
                try {
                    & $script:Pwsh -NoProfile -File $script:Runner -Script $script:ScriptPath -Root $script:Root -Log $script:Log `
                        -WhatIf $WhatIf -WhatIfExit $WhatIfExit -Locations $Locations -Extra ("$($Extra -join ',')" + ',')
                    $script:ExitCode = $LASTEXITCODE
                } finally { Pop-Location }
            }
        }

        It "runs at subscription scope without -ResourceGroup" {
            Invoke-WhatIf
            $script:ExitCode | Should -Be 0
            $log = Get-Content $script:Log -Raw
            $log | Should -Match 'deployment sub what-if'
            $log | Should -Not -Match 'deployment group|policy state summarize.*--resource-group'
        }

        It "blocks resource types not available in the target region" {
            Invoke-WhatIf -Locations '["East US","West Europe"]'
            $script:ExitCode | Should -Be 1
        }

        It "fails closed when what-if errors or returns invalid JSON" {
            Invoke-WhatIf -WhatIfExit 1
            $script:ExitCode | Should -Be 1
            Invoke-WhatIf -WhatIf 'not-json'
            $script:ExitCode | Should -Be 1
        }

        It "defers groups whose dependencies are not deployed yet, and blocks them with -NoDefer" {
            $missing = 'ERROR: (ResourceGroupNotFound) Resource group rg-orders-data-dev-aue could not be found.'
            Invoke-WhatIf -WhatIf $missing -WhatIfExit 1
            $script:ExitCode | Should -Be 0
            (Get-Content (Join-Path $script:Work 'out/what-if-report.md') -Raw) | Should -Match 'DEFERRED'
            Invoke-WhatIf -WhatIf $missing -WhatIfExit 1 -Extra @('Group=compute', 'NoDefer')
            $script:ExitCode | Should -Be 1
            Test-Path (Join-Path $script:Work 'out/what-if-report-compute.md') | Should -BeTrue
            Invoke-WhatIf -WhatIf 'ERROR: (InvalidTemplate) bad template' -WhatIfExit 1
            $script:ExitCode | Should -Be 1
        }

        It "requests --no-pretty-print and accepts the CLI's top-level changes shape" {
            Invoke-WhatIf -WhatIf '{"status":"Succeeded","changes":[{"changeType":"Create","resourceId":"/subscriptions/0/resourceGroups/rg-orders-compute-dev-aue/providers/Microsoft.Web/sites/func-orders-dev"}]}'
            $script:ExitCode | Should -Be 0
            (Get-Content $script:Log -Raw) | Should -Match 'deployment sub what-if.*--no-pretty-print'
            Invoke-WhatIf -WhatIf '{"status":"Succeeded","changes":[{"changeType":"Delete","resourceId":"/subscriptions/0/resourceGroups/rg/providers/Microsoft.Storage/storageAccounts/st1"}]}'
            $script:ExitCode | Should -Be 1
        }
    }
}
