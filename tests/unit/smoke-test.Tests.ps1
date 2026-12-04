#Requires -Module Pester
<#
.SYNOPSIS
    Unit tests for smoke-test.ps1 — static analysis only (no Azure calls).
#>
Describe "smoke-test.ps1" {
    BeforeAll {
        $script:ScriptPath = "$PSScriptRoot/../../skills/smoke-testing/scripts/smoke-test.ps1"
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
        foreach ($param in @("ResourceGroup", "Environment", "FunctionAppName", "KeyVaultName")) {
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

    Context "Check coverage" {
        It "should test at least an HTTP endpoint check" {
            $script:Content | Should -Match "(http|health|Invoke-WebRequest|curl)"
        }

        It "should test Key Vault access" {
            $script:Content | Should -Match "keyvault|KeyVault"
        }
    }

    Context "Behaviour with stubbed az and Invoke-WebRequest" {
        BeforeAll {
            $script:Pwsh   = (Get-Process -Id $PID).Path
            $script:Work   = Join-Path $TestDrive 'work'
            $script:Log    = Join-Path $TestDrive 'requests.log'
            $script:Runner = Join-Path $TestDrive 'runner.ps1'
            New-Item -ItemType Directory -Path $script:Work -Force | Out-Null
            @'
param($Script, $Log, [string]$ExtraJson = '{}')
function az {
    $global:LASTEXITCODE = 0
    switch ("$($args[0]) $($args[1])") {
        'functionapp show'         { 'func.example.net' }
        'functionapp identity'     { 'principal-123' }
        'keyvault secret'          { 'secret-value' }
        'account get-access-token' { 'token-abc' }
    }
}
function Invoke-WebRequest {
    [CmdletBinding()]
    param($Method, $Uri, $Headers, $Body, $TimeoutSec,
          [switch]$UseBasicParsing, [switch]$SkipHttpErrorCheck, [switch]$SkipHeaderValidation)
    "$Method $Uri" | Add-Content $Log
    $code = 404; $content = '{}'
    switch -Wildcard ("$Method $Uri") {
        'GET https://func.example.net/api/health' { $code = [int]$env:HEALTH_CODE; $content = '{"status":"ok"}' }
        'GET https://apim.example.net/api/health' { $code = 200 }
        'GET https://acct.documents.azure.com/dbs/db/colls/coll' { $code = 200; $content = '{"partitionKey":{"paths":["/pk"]}}' }
        'POST https://acct.documents.azure.com/dbs/db/colls/coll/docs' { $code = [int]$env:COSMOS_CREATE_CODE }
        'GET https://acct.documents.azure.com/dbs/db/colls/coll/docs/*' { $code = 200 }
        'DELETE https://acct.documents.azure.com/dbs/db/colls/coll/docs/*' { $code = 204 }
        'POST https://sb.servicebus.windows.net/q/messages' { $code = [int]$env:SB_CODE }
    }
    [pscustomobject]@{ StatusCode = $code; Content = $content }
}
$base = @{ ResourceGroup = 'rg-orders-compute-dev-aue'; Environment = 'dev'; FunctionAppName = 'fa'; KeyVaultName = 'kv' }
$named = @{}
($ExtraJson | ConvertFrom-Json).psobject.Properties | ForEach-Object { $named[$_.Name] = $_.Value }
& $Script @base @named *> $null
exit $LASTEXITCODE
'@ | Set-Content $script:Runner

            function script:Invoke-Smoke {
                param([hashtable]$Extra = @{})
                Push-Location $script:Work
                try {
                    & $script:Pwsh -NoProfile -File $script:Runner -Script $script:ScriptPath -Log $script:Log -ExtraJson ($Extra | ConvertTo-Json -Compress)
                    $script:ExitCode = $LASTEXITCODE
                    $script:Report = Get-Content (Join-Path $script:Work 'outputs/deployment-validation/smoke-test-report.md') -Raw
                } finally { Pop-Location }
            }
        }

        BeforeEach {
            $env:HEALTH_CODE = '200'; $env:COSMOS_CREATE_CODE = '201'; $env:SB_CODE = '201'
            Set-Content $script:Log ''
        }

        AfterAll {
            Remove-Item Env:HEALTH_CODE, Env:COSMOS_CREATE_CODE, Env:SB_CODE -ErrorAction SilentlyContinue
        }

        It "fails when /api/health returns 404" {
            $env:HEALTH_CODE = '404'
            Invoke-Smoke
            $script:ExitCode | Should -Be 1
            $script:Report | Should -Match '## Status: FAILED'
        }

        It "checks the APIM gateway health URL" {
            Invoke-Smoke -Extra @{ ApimGatewayUrl = 'https://apim.example.net' }
            $script:ExitCode | Should -Be 0
            Get-Content $script:Log | Should -Contain 'GET https://apim.example.net/api/health'
        }

        It "runs a Cosmos DB data-plane write/read/delete and passes" {
            Invoke-Smoke -Extra @{ CosmosAccountName = 'acct'; CosmosDatabase = 'db'; CosmosContainer = 'coll' }
            $script:ExitCode | Should -Be 0
            $script:Report | Should -Match '\| Cosmos DB write/read/delete \| PASS \|'
            (Get-Content $script:Log) -join "`n" | Should -Match 'DELETE https://acct\.documents\.azure\.com/dbs/db/colls/coll/docs/smoke-test-'
        }

        It "fails the Cosmos DB check when the create is rejected" {
            $env:COSMOS_CREATE_CODE = '403'
            Invoke-Smoke -Extra @{ CosmosAccountName = 'acct'; CosmosDatabase = 'db'; CosmosContainer = 'coll' }
            $script:ExitCode | Should -Be 1
        }

        It "passes Service Bus only on HTTP 201" {
            Invoke-Smoke -Extra @{ ServiceBusNamespace = 'sb'; ServiceBusQueueName = 'q' }
            $script:ExitCode | Should -Be 0
            $env:SB_CODE = '401'
            Invoke-Smoke -Extra @{ ServiceBusNamespace = 'sb'; ServiceBusQueueName = 'q' }
            $script:ExitCode | Should -Be 1
            $script:Report | Should -Match '\| Service Bus message send \| FAIL \|'
        }

        It "never calls Cosmos documents through management.azure.com" {
            $script:Content | Should -Not -Match 'management\.azure\.com.*documents'
        }
    }
}
