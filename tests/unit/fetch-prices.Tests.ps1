#Requires -Module Pester
<#
.SYNOPSIS
    Unit tests for fetch-prices.ps1. Invoke-RestMethod is mocked; no network calls.
#>
Describe "fetch-prices.ps1" {
    BeforeAll {
        $script:ScriptPath = "$PSScriptRoot/../../skills/cost-estimator/scripts/fetch-prices.ps1"
    }

    Context "File and syntax" {
        It "should exist at the expected path" {
            $script:ScriptPath | Should -Exist
        }

        It "should parse without errors" {
            $errors = @()
            $null = [System.Management.Automation.Language.Parser]::ParseFile(
                $script:ScriptPath, [ref]$null, [ref]$errors)
            $errors.Count | Should -Be 0
        }

        It "should declare -<Name>" -TestCases @(
            @{ Name = 'ServiceName' }, @{ Name = 'ArmRegion' }, @{ Name = 'SkuName' }, @{ Name = 'Help' }
        ) {
            $ast = [System.Management.Automation.Language.Parser]::ParseFile(
                $script:ScriptPath, [ref]$null, [ref]$null)
            $params = $ast.FindAll(
                { $args[0] -is [System.Management.Automation.Language.ParameterAst] }, $true)
            ($params | ForEach-Object { $_.Name.VariablePath.UserPath }) | Should -Contain $Name
        }
    }

    Context "Argument validation" {
        BeforeEach {
            Mock Invoke-RestMethod { throw 'Unexpected network call' }
        }

        It "shows usage and exits 0 with -Help" {
            & $script:ScriptPath -Help 6>$null
            $LASTEXITCODE | Should -Be 0
            Should -Invoke Invoke-RestMethod -Times 0 -Exactly
        }

        It "fails when ServiceName is missing" {
            { & $script:ScriptPath 6>$null } | Should -Throw '*SERVICE_NAME is required*'
            Should -Invoke Invoke-RestMethod -Times 0 -Exactly
        }

        It "requires ArmRegion and has no default region" {
            { & $script:ScriptPath -ServiceName 'Functions' 6>$null } | Should -Throw '*ARM_REGION is required*'
            Should -Invoke Invoke-RestMethod -Times 0 -Exactly
        }
    }

    Context "Price lookup with mocked API" {
        It "follows NextPageLink, encodes the filter, and reports every meter" {
            Mock Invoke-RestMethod {
                if (([uri]$Uri).OriginalString -like '*page=2*') {
                    '{"Items":[{"skuName":"EP1","meterName":"Premium vCPU Duration","retailPrice":0.173,"unitOfMeasure":"1 Hour"}],"NextPageLink":null}' | ConvertFrom-Json
                } else {
                    '{"Items":[{"skuName":"EP2","meterName":"Premium Memory Duration","retailPrice":0.5,"unitOfMeasure":"1 Hour"},{"skuName":"Standard","meterName":"Total Executions","retailPrice":0.2,"unitOfMeasure":"10M"}],"NextPageLink":"https://prices.azure.com/api/retail/prices?page=2"}' | ConvertFrom-Json
                }
            }

            $output = & $script:ScriptPath -ServiceName 'Functions' -ArmRegion 'eastus' -SkuName 'EP1' 6>&1 | Out-String

            $LASTEXITCODE | Should -Be 0
            Should -Invoke Invoke-RestMethod -Times 2 -Exactly
            Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
                $requested = ([uri]$Uri).OriginalString
                $requested -like 'https://prices.azure.com/api/retail/prices?api-version=*' -and
                $requested -like '*serviceName%20eq%20%27Functions%27*' -and
                $requested -like '*armRegionName%20eq%20%27eastus%27*' -and
                $requested -like '*contains%28skuName%2C%27EP1%27%29*'
            }
            $output | Should -Match 'Retrieved 3 price meter\(s\)'
            $table = $output.Substring($output.IndexOf('Retail Price (USD)'))
            $table.IndexOf('EP1') | Should -BeLessThan $table.IndexOf('EP2')
            $table.IndexOf('Standard') | Should -BeLessThan $table.IndexOf('EP2')
        }

        It "escapes single quotes in OData literals" {
            Mock Invoke-RestMethod {
                '{"Items":[{"skuName":"S1","meterName":"Meter","retailPrice":1,"unitOfMeasure":"1 Hour"}],"NextPageLink":null}' | ConvertFrom-Json
            }

            & $script:ScriptPath -ServiceName "O'Brien" -ArmRegion 'eastus' 6>$null
            $LASTEXITCODE | Should -Be 0
            Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
                ([uri]$Uri).OriginalString -like '*O%27%27Brien*'
            }
        }

        It "retries without the Azure prefix when no rows match" {
            Mock Invoke-RestMethod {
                if (([uri]$Uri).OriginalString -like '*Azure%20Functions*') {
                    '{"Items":[],"NextPageLink":null}' | ConvertFrom-Json
                } else {
                    '{"Items":[{"skuName":"Standard","meterName":"Execution Time","retailPrice":0.000016,"unitOfMeasure":"1 GB Second"}],"NextPageLink":null}' | ConvertFrom-Json
                }
            }

            $output = & $script:ScriptPath -ServiceName 'Azure Functions' -ArmRegion 'eastus' 6>&1 | Out-String
            $LASTEXITCODE | Should -Be 0
            Should -Invoke Invoke-RestMethod -Times 2 -Exactly
            $output | Should -Match "Retrying with 'Functions'"
            $output | Should -Match 'Retrieved 1 price meter\(s\)'
        }

        It "fails when no pricing rows are returned" {
            Mock Invoke-RestMethod { '{"Items":[],"NextPageLink":null}' | ConvertFrom-Json }
            { & $script:ScriptPath -ServiceName 'Functions' -ArmRegion 'eastus' 6>$null } |
                Should -Throw '*No pricing results*'
        }

        It "fails when the API request fails" {
            Mock Invoke-RestMethod { throw 'HTTP 500' }
            { & $script:ScriptPath -ServiceName 'Functions' -ArmRegion 'eastus' 6>$null } |
                Should -Throw '*request failed*'
        }
    }
}
