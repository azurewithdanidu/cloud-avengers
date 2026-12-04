#Requires -Module Pester

Describe 'Service catalogue lookup contract' {
    BeforeAll {
        $script:Lookup = Join-Path $PSScriptRoot '../../skills/aws-to-azure-mapping/scripts/lookup-service.ps1'
        $script:Pwsh = (Get-Process -Id $PID).Path
        $script:Catalogue = Join-Path $TestDrive 'catalogue.json'
        '{"schema_version":1,"services":{"AWS::SQS":{"name":"Amazon SQS","tier":"partial","azure_target":"Azure Service Bus queues","discovery":"cloudcontrol","owner_skill":"eventing-and-messaging","avm_modules":["avm/res/service-bus/namespace"],"resource_types":{"AWS::SQS::Queue":{"cloudcontrol_list":true,"discovery":"cloudcontrol","azure_target":"Service Bus queue"},"AWS::SQS::QueuePolicy":{"cloudcontrol_list":false,"discovery":"aws-api","discovery_api":"aws sqs get-queue-attributes","tier":"manual"}}}}}' |
            Set-Content $script:Catalogue

        function script:Invoke-Lookup {
            param([string[]]$Arguments)
            $output = & $script:Pwsh -NoProfile -File $script:Lookup @Arguments 2>&1
            return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = ($output -join "`n") }
        }
    }

    It 'merges service defaults with type overrides' {
        $result = Invoke-Lookup -Arguments @('-ResourceType', 'AWS::SQS::Queue', '-CataloguePath', $script:Catalogue)
        $result.ExitCode | Should -Be 0
        $json = $result.Output | ConvertFrom-Json
        $json.azure_target | Should -Be 'Service Bus queue'
        $json.tier | Should -Be 'partial'
        $json.owner_skill | Should -Be 'eventing-and-messaging'
        $json.resource_type | Should -Be 'AWS::SQS::Queue'
        $json.service_prefix | Should -Be 'AWS::SQS'
        $json.type_in_catalogue | Should -BeTrue
        $json.cloudcontrol_list | Should -BeTrue
        $json.PSObject.Properties.Name | Should -Not -Contain 'resource_types'
    }

    It 'applies per-type discovery and tier overrides' {
        $result = Invoke-Lookup -Arguments @('-ResourceType', 'AWS::SQS::QueuePolicy', '-CataloguePath', $script:Catalogue)
        $result.ExitCode | Should -Be 0
        $json = $result.Output | ConvertFrom-Json
        $json.discovery | Should -Be 'aws-api'
        $json.discovery_api | Should -Be 'aws sqs get-queue-attributes'
        $json.tier | Should -Be 'manual'
        $json.azure_target | Should -Be 'Azure Service Bus queues'
    }

    It 'treats an unlisted type of a known service as manual' {
        $result = Invoke-Lookup -Arguments @('-ResourceType', 'AWS::SQS::NewThing', '-CataloguePath', $script:Catalogue)
        $result.ExitCode | Should -Be 0
        $json = $result.Output | ConvertFrom-Json
        $json.type_in_catalogue | Should -BeFalse
        $json.tier | Should -Be 'manual'
    }

    It 'exits 3 for an unknown service prefix' {
        $result = Invoke-Lookup -Arguments @('-ResourceType', 'AWS::NotAService::Thing', '-CataloguePath', $script:Catalogue)
        $result.ExitCode | Should -Be 3
        $result.Output | Should -Match 'AWS::NotAService'
    }

    It 'exits 2 on usage errors' {
        foreach ($case in @(@(), @('-ResourceType', 'Lambda'), @('-ResourceType', 'AWS::Lambda'), @('-ResourceType', 'aws::lambda::function'))) {
            (Invoke-Lookup -Arguments $case).ExitCode | Should -Be 2 -Because ($case -join ' ')
        }
    }

    It 'resolves real catalogue entries' {
        $result = Invoke-Lookup -Arguments @('-ResourceType', 'AWS::ElastiCache::ReplicationGroup')
        $result.ExitCode | Should -Be 0
        $json = $result.Output | ConvertFrom-Json
        $json.azure_target | Should -Be 'Azure Managed Redis instance'
        $json.cloudcontrol_list | Should -BeFalse
        $json.discovery | Should -Be 'aws-api'
    }
}
