#Requires -Module Pester
<#
.SYNOPSIS
    Unit tests for scan-aws-sdk.ps1 using offline fixtures.
#>
Describe 'scan-aws-sdk.ps1' {
    BeforeAll {
        $script:ScriptPath = Join-Path $PSScriptRoot '../../skills/sdk-migration/scripts/scan-aws-sdk.ps1'
        $script:Pwsh = (Get-Process -Id $PID).Path

        function Invoke-Scan {
            param([string[]]$Arguments)
            $output = & $script:Pwsh -NoLogo -NoProfile -File $script:ScriptPath @Arguments 2>&1
            [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = ($output -join "`n") }
        }
    }

    BeforeEach {
        $script:Clean = Join-Path $TestDrive "clean-$([guid]::NewGuid())"
        $script:Dirty = Join-Path $TestDrive "dirty-$([guid]::NewGuid())"
        New-Item -ItemType Directory -Path $script:Clean, $script:Dirty | Out-Null
        Set-Content -Path (Join-Path $script:Clean 'function_app.py') -Value 'import azure.functions as func'
        Set-Content -Path (Join-Path $script:Clean 'README.md') -Value 'boto3 is mentioned only in docs'
        Set-Content -Path (Join-Path $script:Dirty 'handler.py') -Value @('import boto3', 's3 = boto3.client("s3")')
        Set-Content -Path (Join-Path $script:Dirty 'index.js') -Value "const { S3Client } = require('@aws-sdk/client-s3');"
    }

    It 'parses without errors' {
        $errors = $null
        $null = [System.Management.Automation.Language.Parser]::ParseFile($script:ScriptPath, [ref]$null, [ref]$errors)
        $errors.Count | Should -Be 0
    }

    It 'exits 0 when no AWS SDK residue is present' {
        $result = Invoke-Scan -Arguments @('-ScanPath', $script:Clean)
        $result.ExitCode | Should -Be 0
        $result.Output | Should -Match 'No AWS SDK residue found'
    }

    It 'exits 1 and lists Python and JavaScript residue' {
        $result = Invoke-Scan -Arguments @('-ScanPath', $script:Dirty)
        $result.ExitCode | Should -Be 1
        $result.Output | Should -Match 'FOUND 3 AWS SDK reference'
        $result.Output | Should -Match 'handler\.py'
        $result.Output | Should -Match 'index\.js'
    }

    It 'detects Java SDK v2 imports' {
        Set-Content -Path (Join-Path $script:Clean 'App.java') -Value 'import software.amazon.awssdk.services.s3.S3Client;'
        $result = Invoke-Scan -Arguments @('-ScanPath', $script:Clean)
        $result.ExitCode | Should -Be 1
        $result.Output | Should -Match 'App\.java'
    }

    It 'exits 2 when the path does not exist' {
        $result = Invoke-Scan -Arguments @('-ScanPath', (Join-Path $TestDrive 'missing'))
        $result.ExitCode | Should -Be 2
    }

    It 'fails on an unknown parameter' {
        $result = Invoke-Scan -Arguments @('-Bogus', 'x')
        $result.ExitCode | Should -Not -Be 0
    }
}
