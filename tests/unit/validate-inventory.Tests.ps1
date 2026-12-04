#Requires -Module Pester

Describe 'Inventory validation contract' {
    BeforeAll {
        $script:Validator = Join-Path $PSScriptRoot '../../skills/aws-inventory-scan/scripts/validate-inventory.ps1'
        $script:Pwsh = (Get-Process -Id $PID).Path
        $script:ValidJson = '{"discovery_timestamp":"2026-11-13T00:00:00Z","aws_account_id":"123456789012","aws_region":"us-east-1","aws_regions_scanned":["us-east-1","eu-west-1"],"scope":"single-account","iac_sources":[{"type":"sam","path":"template.yaml","migration_path":"automated"}],"coverage":{"tagging_api_resource_count":1,"inventoried_count":1,"excluded":[],"enumeration_gaps":[]},"services":{"lambda":{"service_type":"AWS::Lambda::Function","count":1,"resources":[{"name":"handler","arn":"arn:aws:lambda:us-east-1:123456789012:function:handler","region":"us-east-1","discovery_source":"cloudcontrol"}]}},"unmapped_resources":[]}'
        $script:Catalogue = Join-Path $TestDrive 'catalogue.json'
        '{"schema_version":1,"services":{"AWS::Lambda":{"tier":"full","discovery":"cloudcontrol"},"AWS::S3":{"tier":"full","discovery":"cloudcontrol"},"AWS::IoT":{"tier":"manual","discovery":"cloudcontrol"}}}' |
            Set-Content $script:Catalogue

        function script:Invoke-Validator {
            param([object]$Inventory, [string]$Name, [string]$CataloguePath = $script:Catalogue)
            $path = Join-Path $TestDrive "$Name.json"
            $Inventory | ConvertTo-Json -Depth 20 | Set-Content $path
            $output = & $script:Pwsh -NoProfile -File $script:Validator -InventoryPath $path -CataloguePath $CataloguePath 2>&1
            return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = ($output -join "`n") }
        }

        function script:New-Inventory {
            return $script:ValidJson | ConvertFrom-Json
        }

        function script:Add-TypedResource {
            param([object]$Inventory, [string]$Key, [string]$Type, [string]$Arn, [string]$Region)
            $resource = [pscustomobject]@{ name = $Key; arn = $Arn; region = $Region; resource_type = $Type }
            $Inventory.services | Add-Member -NotePropertyName $Key -NotePropertyValue ([pscustomobject]@{ service_type = $Type; count = 1; resources = @($resource) })
            $Inventory.coverage.tagging_api_resource_count++
            $Inventory.coverage.inventoried_count++
        }
    }

    It 'accepts a complete typed inventory' {
        (Invoke-Validator -Inventory (New-Inventory) -Name 'valid').ExitCode | Should -Be 0
    }

    It 'rejects count drift, invalid types, and malformed resources' {
        foreach ($case in @('count-drift', 'fraction', 'string-count', 'scalar-resource', 'boolean-name', 'blank-region', 'numeric-account', 'array-services', 'bad-discovery-source')) {
            $inventory = New-Inventory
            switch ($case) {
                'count-drift' { $inventory.services.lambda.count = 2 }
                'fraction' { $inventory.services.lambda.count = 1.5 }
                'string-count' { $inventory.services.lambda.count = '1' }
                'scalar-resource' { $inventory.services.lambda.resources = @(42) }
                'boolean-name' { $inventory.services.lambda.resources[0].name = $false }
                'blank-region' { $inventory.services.lambda.resources[0].region = ' ' }
                'numeric-account' { $inventory.aws_account_id = 123456789012 }
                'array-services' { $inventory.services = @() }
                'bad-discovery-source' { $inventory.services.lambda.resources[0].discovery_source = 'cli' }
            }
            (Invoke-Validator -Inventory $inventory -Name $case).ExitCode | Should -Be 1 -Because $case
        }
    }

    It 'enforces multi-region, scope, IaC source, and coverage fields' {
        foreach ($case in @('no-regions', 'empty-regions', 'primary-not-scanned', 'unscanned-resource-region', 'bad-scope', 'org-without-id', 'no-iac', 'terraform-automated', 'unknown-iac', 'no-coverage', 'gaps', 'coverage-mismatch')) {
            $inventory = New-Inventory
            switch ($case) {
                'no-regions' { $inventory.PSObject.Properties.Remove('aws_regions_scanned') }
                'empty-regions' { $inventory.aws_regions_scanned = @() }
                'primary-not-scanned' { $inventory.aws_regions_scanned = @('eu-west-1') }
                'unscanned-resource-region' { $inventory.services.lambda.resources[0].region = 'ap-south-1' }
                'bad-scope' { $inventory.scope = 'org' }
                'org-without-id' { $inventory.scope = 'organization' }
                'no-iac' { $inventory.PSObject.Properties.Remove('iac_sources') }
                'terraform-automated' { $inventory.iac_sources = @([pscustomobject]@{ type = 'terraform'; path = 'main.tf'; migration_path = 'automated' }) }
                'unknown-iac' { $inventory.iac_sources = @([pscustomobject]@{ type = 'pulumi'; migration_path = 'manual' }) }
                'no-coverage' { $inventory.PSObject.Properties.Remove('coverage') }
                'gaps' { $inventory.coverage.enumeration_gaps = @('elasticache eu-west-1 throttled') }
                'coverage-mismatch' { $inventory.coverage.tagging_api_resource_count = 5 }
            }
            (Invoke-Validator -Inventory $inventory -Name $case).ExitCode | Should -Be 1 -Because $case
        }
    }

    It 'accepts global resources, organization scope, and excluded tagging ARNs' {
        $inventory = New-Inventory
        $inventory.scope = 'organization'
        $inventory | Add-Member -NotePropertyName organization_id -NotePropertyValue 'o-abc123'
        $inventory.iac_sources += [pscustomobject]@{ type = 'console'; path = ''; migration_path = 'manual' }
        $inventory.services.lambda.resources[0].region = 'global'
        $inventory.coverage.tagging_api_resource_count = 2
        $inventory.coverage.excluded = @([pscustomobject]@{ arn = 'arn:aws:cloudformation:us-east-1:123456789012:stack/CDKToolkit/x'; reason = 'CDK bootstrap stack' })
        (Invoke-Validator -Inventory $inventory -Name 'org-global').ExitCode | Should -Be 0
    }

    It 'accepts unknown and manual-tier types only when listed in unmapped_resources' {
        $inventory = New-Inventory
        Add-TypedResource -Inventory $inventory -Key 'msk' -Type 'AWS::MSK::Cluster' -Arn 'arn:aws:kafka:us-east-1:123456789012:cluster/c1' -Region 'us-east-1'
        $result = Invoke-Validator -Inventory $inventory -Name 'msk'
        $result.ExitCode | Should -Be 1
        $result.Output | Should -Match 'not-in-catalogue'

        $inventory.unmapped_resources = @([pscustomobject]@{ resource_type = 'AWS::MSK::Cluster'; arn = 'arn:aws:kafka:us-east-1:123456789012:cluster/c1'; region = 'us-east-1'; reason = 'not-in-catalogue'; manual_checklist = 'skills/migration-assessment/references/manual-migration-checklist.md' })
        (Invoke-Validator -Inventory $inventory -Name 'msk-listed').ExitCode | Should -Be 0

        Add-TypedResource -Inventory $inventory -Key 'iot' -Type 'AWS::IoT::Thing' -Arn 'arn:aws:iot:eu-west-1:123456789012:thing/t1' -Region 'eu-west-1'
        $result = Invoke-Validator -Inventory $inventory -Name 'iot'
        $result.ExitCode | Should -Be 1
        $result.Output | Should -Match 'tier-manual'
    }

    It 'requires complete unmapped entries that exist in services' {
        $entries = @(
            [pscustomobject]@{ resource_type = 'AWS::MSK::Cluster'; arn = 'arn:aws:kafka:us-east-1:1:cluster/missing'; region = 'us-east-1'; reason = 'not-in-catalogue'; manual_checklist = 'x' },
            [pscustomobject]@{ resource_type = 'AWS::Lambda::Function'; arn = 'arn:aws:lambda:us-east-1:123456789012:function:handler'; region = 'us-east-1'; reason = 'other'; manual_checklist = 'x' },
            [pscustomobject]@{ resource_type = 'AWS::Lambda::Function'; arn = 'arn:aws:lambda:us-east-1:123456789012:function:handler'; region = 'us-east-1'; reason = 'no-azure-equivalent' }
        )
        $index = 0
        foreach ($entry in $entries) {
            $inventory = New-Inventory
            $inventory.unmapped_resources = @($entry)
            (Invoke-Validator -Inventory $inventory -Name "unmapped-$index").ExitCode | Should -Be 1 -Because "entry $index"
            $index++
        }
        $inventory = New-Inventory
        $inventory.PSObject.Properties.Remove('unmapped_resources')
        (Invoke-Validator -Inventory $inventory -Name 'no-unmapped').ExitCode | Should -Be 1
    }

    It 'skips the routing check with a warning when the catalogue is absent' {
        $inventory = New-Inventory
        Add-TypedResource -Inventory $inventory -Key 'msk' -Type 'AWS::MSK::Cluster' -Arn 'arn:aws:kafka:us-east-1:123456789012:cluster/c1' -Region 'us-east-1'
        $result = Invoke-Validator -Inventory $inventory -Name 'no-catalogue' -CataloguePath (Join-Path $TestDrive 'absent.json')
        $result.ExitCode | Should -Be 0
        $result.Output | Should -Match 'skipping catalogue routing check'
    }

    It 'accepts the documented inventory example' {
        $content = Get-Content (Join-Path $PSScriptRoot '../../skills/aws-inventory-scan/references/output-schemas.md') -Raw
        $example = [regex]::Match($content, '(?s)```json\r?\n(.*?)\r?\n```').Groups[1].Value
        $path = Join-Path $TestDrive 'example.json'
        $example | Set-Content $path
        & $script:Pwsh -NoProfile -File $script:Validator -InventoryPath $path
        $LASTEXITCODE | Should -Be 0
        & $script:Pwsh -NoProfile -File $script:Validator -InventoryPath $path -CataloguePath $script:Catalogue
        $LASTEXITCODE | Should -Be 0
    }
}
