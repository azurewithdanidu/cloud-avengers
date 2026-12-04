#Requires -Module Pester
# Mocked native az calls run outside the test scope, so recorded calls use global variables.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '')]
param()


Describe 'OIDC mutation safeguards' {
    BeforeAll {
        $script:ScriptPath = Join-Path $PSScriptRoot '../../skills/github-actions-oidc/scripts/setup-oidc.ps1'
        $script:Inputs = @{
            GitHubOrg = 'org'
            GitHubRepo = 'repo'
            Environment = 'dev'
            Subscription = 'subscription'
        }
        function az { throw 'Unexpected Azure call' }
    }

    BeforeEach {
        Mock az { throw 'Unexpected Azure call' }
        Mock Read-Host { 'DECLINE' }
    }

    It 'makes no Azure calls, confirmation reads, or summary writes for WhatIf' {
        Mock Out-File { throw 'Unexpected summary write' } -RemoveParameterType Encoding
        & $script:ScriptPath @script:Inputs -WhatIf
        Should -Invoke az -Times 0
        Should -Invoke Read-Host -Times 0
        Should -Invoke Out-File -Times 0
    }

    It 'denies mutation without explicit human confirmation' {
        { & $script:ScriptPath @script:Inputs } | Should -Throw '*confirmation*'
        Should -Invoke az -Times 0
    }

    It 'stops on failed app creation without creating a service principal' {
        Mock Read-Host { 'APPROVE' }
        Mock az { $global:LASTEXITCODE = 1 }
        { & $script:ScriptPath @script:Inputs } | Should -Throw '*App registration creation failed*'
        Should -Invoke az -Times 1 -Exactly
    }

    It 'assigns roles at subscription scope with a constrained RBAC administrator role' {
        $global:AzCalls = [System.Collections.Generic.List[string]]::new()
        Mock Read-Host { 'APPROVE' }
        Mock New-Item { }
        Mock Out-File { } -RemoveParameterType Encoding
        Mock az {
            $global:AzCalls.Add(($args -join ' ').Trim())
            $global:LASTEXITCODE = 0
            'id-value'
        }
        & $script:ScriptPath @script:Inputs | Out-Null
        $roleCalls = @($global:AzCalls | Where-Object { $_ -like 'role assignment create*' })
        $roleCalls.Count | Should -Be 2
        $roleCalls | ForEach-Object { $_ | Should -Match '--scope /subscriptions/subscription( |$)' }
        $roleCalls | ForEach-Object { $_ | Should -Not -Match 'resourceGroups' }
        $roleCalls[0] | Should -Match '--role Contributor'
        $roleCalls[1] | Should -Match '--role f58310d9-a9f6-439a-9e8d-f62e7b41a168'
        $roleCalls[1] | Should -Match '--condition-version 2.0'
        $roleCalls[1] | Should -Match 'ForAnyOfAnyValues:GuidEquals'
        $global:AzCalls | Where-Object { $_ -like '*User Access Administrator*' } | Should -BeNullOrEmpty
        Remove-Variable -Name AzCalls -Scope Global
    }

    It 'skips the RBAC administrator role when no assignable roles are given' {
        $global:AzCalls = [System.Collections.Generic.List[string]]::new()
        Mock Read-Host { 'APPROVE' }
        Mock New-Item { }
        Mock Out-File { } -RemoveParameterType Encoding
        Mock az {
            $global:AzCalls.Add(($args -join ' ').Trim())
            $global:LASTEXITCODE = 0
            'id-value'
        }
        & $script:ScriptPath @script:Inputs -AssignableRoleIds @() | Out-Null
        @($global:AzCalls | Where-Object { $_ -like 'role assignment create*' }).Count | Should -Be 1
        Remove-Variable -Name AzCalls -Scope Global
    }
}
