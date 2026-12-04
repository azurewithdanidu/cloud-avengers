#Requires -Module Pester
<#
.SYNOPSIS
    Unit tests for resolve-avm-version.ps1. Invoke-RestMethod is mocked; no network access.
#>
Describe 'resolve-avm-version.ps1' {
    BeforeAll {
        $script:ScriptPath = (Resolve-Path "$PSScriptRoot/../../skills/module-organization/scripts/resolve-avm-version.ps1").Path
        $script:Pwsh = (Get-Process -Id $PID).Path
        $script:Runner = Join-Path $TestDrive 'runner.ps1'
        $script:UrlLog = Join-Path $TestDrive 'urls.log'
        @(
            'param($Script, $ModulePath, $Body, [switch]$Fail, $UrlLog)'
            'function Invoke-RestMethod {'
            '    param($Uri, [switch]$UseBasicParsing)'
            '    Add-Content -Path $UrlLog -Value $Uri'
            '    if ($Fail) { throw "404 Not Found" }'
            '    $Body'
            '}'
            'if ($null -eq $ModulePath) { & $Script } else { & $Script -ModulePath $ModulePath }'
            'exit $LASTEXITCODE'
        ) | Set-Content $script:Runner

        function Invoke-Resolver {
            param($ModulePath, $Body = "# Changelog`n`n## Unreleased`n`n## 0.33.3`r`n`n- fix`n`n## 0.33.2 (2026-10-01)`n", [switch]$Fail)
            $runnerArgs = @('-NoProfile', '-NonInteractive', '-File', $script:Runner, '-Script', $script:ScriptPath, '-Body', $Body, '-UrlLog', $script:UrlLog)
            if ($null -ne $ModulePath) { $runnerArgs += @('-ModulePath', $ModulePath) }
            if ($Fail) { $runnerArgs += '-Fail' }
            $out = & $script:Pwsh @runnerArgs 2>&1
            [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = ($out | Out-String) }
        }
    }

    BeforeEach {
        Remove-Item $script:UrlLog -ErrorAction SilentlyContinue
    }

    It 'exists and parses without errors' {
        $script:ScriptPath | Should -Exist
        $errors = @()
        $null = [System.Management.Automation.Language.Parser]::ParseFile($script:ScriptPath, [ref]$null, [ref]$errors)
        $errors.Count | Should -Be 0
    }

    It 'returns exit 2 when the module path is missing' {
        $r = Invoke-Resolver
        $r.ExitCode | Should -Be 2
        $r.Output | Should -Match 'Usage'
    }

    It 'rejects an invalid module path before any network call' {
        $r = Invoke-Resolver -ModulePath 'Storage/../etc'
        $r.ExitCode | Should -Be 2
        $script:UrlLog | Should -Not -Exist
    }

    It 'prints the first released version and skips Unreleased' {
        $r = Invoke-Resolver -ModulePath 'storage/storage-account'
        $r.ExitCode | Should -Be 0
        $r.Output.Trim() | Should -Be '0.33.3'
        Get-Content $script:UrlLog | Should -Match '/main/avm/res/storage/storage-account/CHANGELOG\.md$'
    }

    It 'honours pattern and full avm paths' {
        (Invoke-Resolver -ModulePath 'ptn/authorization/resource-role-assignment').ExitCode | Should -Be 0
        (Invoke-Resolver -ModulePath 'avm/res/api-management/service').ExitCode | Should -Be 0
        $urls = Get-Content $script:UrlLog
        $urls[0] | Should -Match '/main/avm/ptn/authorization/resource-role-assignment/CHANGELOG\.md$'
        $urls[1] | Should -Match '/main/avm/res/api-management/service/CHANGELOG\.md$'
    }

    It 'returns exit 1 when the fetch fails' {
        $r = Invoke-Resolver -ModulePath 'web/site' -Fail
        $r.ExitCode | Should -Be 1
        $r.Output | Should -Match 'Could not fetch'
    }

    It 'returns exit 1 when no version heading exists' {
        $r = Invoke-Resolver -ModulePath 'web/site' -Body "# Changelog`n`n## Unreleased`n"
        $r.ExitCode | Should -Be 1
        $r.Output | Should -Match 'No version heading'
    }
}
