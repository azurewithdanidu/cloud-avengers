#Requires -Module Pester

Describe 'score-complexity defaults' {
    BeforeAll {
        $script:Scorer = Join-Path $PSScriptRoot '../../skills/migration-assessment/scripts/score-complexity.ps1'
        $script:Pwsh = (Get-Process -Id $PID).Path
        $script:InventoryJson = '{"services":{"lambda":{"service_type":"AWS::Lambda::Function","count":2,"resources":[{"name":"a","arn":"arn:a"},{"name":"b","arn":"arn:b"}]},"AWS::EKS::Cluster":{"service_type":"AWS::EKS::Cluster","count":1,"resources":[{"name":"eks","arn":"arn:eks"}]},"msk":{"service_type":"AWS::MSK::Cluster","count":1,"resources":[{"name":"kafka","arn":"arn:kafka"}]},"s3":{"service_type":"AWS::S3::Bucket","count":1,"resources":[{"name":"bucket","arn":"arn:bucket"}]}},"unmapped_resources":[]}'

        function script:Invoke-Scorer {
            param([string]$Json, [string]$AssessmentMarkdown)
            $directory = Join-Path $TestDrive ([guid]::NewGuid().ToString())
            New-Item -ItemType Directory -Path $directory | Out-Null
            $path = Join-Path $directory 'aws-inventory.json'
            $Json | Set-Content $path
            if ($AssessmentMarkdown) {
                $AssessmentMarkdown | Set-Content (Join-Path $directory 'assessment-report.md')
            }
            $errorFile = Join-Path $directory 'stderr.txt'
            $stdout = & $script:Pwsh -NoProfile -File $script:Scorer -InventoryPath $path 2> $errorFile
            return [pscustomobject]@{
                ExitCode = $LASTEXITCODE
                Output   = ($stdout -join "`n")
                Stderr   = (Get-Content $errorFile -Raw)
            }
        }

        function script:Get-Row {
            param([string]$Output, [string]$Service)
            return ($Output -split "`n" | Where-Object { $_ -like "| $Service |*" } | Select-Object -First 1)
        }
    }

    It 'scores Lambda as Medium, never Low' {
        $result = Invoke-Scorer -Json $script:InventoryJson
        $result.ExitCode | Should -Be 0
        Get-Row $result.Output 'Lambda' | Should -BeLike '*| Medium |*'
    }

    It 'normalises CloudFormation-typed service keys to the service segment' {
        $result = Invoke-Scorer -Json $script:InventoryJson
        Get-Row $result.Output 'AWS::EKS::Cluster' | Should -BeLike '*| High |*'
        $result.Stderr | Should -Not -Match 'UNMAPPED: AWS::EKS::Cluster'
    }

    It 'scores unknown services High and prints UNMAPPED to stderr' {
        $result = Invoke-Scorer -Json $script:InventoryJson
        Get-Row $result.Output 'AWS::MSK::Cluster' | Should -BeLike '*| High |*'
        $result.Stderr | Should -Match 'UNMAPPED: msk \(AWS::MSK::Cluster\)'
        $result.Stderr | Should -Not -Match 'UNMAPPED: lambda'
    }

    It 'scores services with resources in unmapped_resources High' {
        $inventory = $script:InventoryJson | ConvertFrom-Json
        $inventory.unmapped_resources = @([pscustomobject]@{ resource_type = 'AWS::S3::Bucket'; arn = 'arn:bucket'; region = 'us-east-1'; reason = 'no-azure-equivalent'; manual_checklist = 'x' })
        $result = Invoke-Scorer -Json ($inventory | ConvertTo-Json -Depth 10)
        Get-Row $result.Output 'S3' | Should -BeLike '*| High |*'
        $result.Stderr | Should -Match 'UNMAPPED: s3'
    }

    It 'prefers the Service Complexity Matrix in assessment-report.md' {
        $markdown = @'
## Service Complexity Matrix

| Service | Logical ID | Count | Complexity | Effort (Days) | Risk Flags | Azure Equivalent | Notes |
|---|---|---|---|---|---|---|---|
| Lambda | Fn | 2 | High | 3-5 | Layers | Azure Functions | Rewrite |

## Risk Register
'@
        $result = Invoke-Scorer -Json $script:InventoryJson -AssessmentMarkdown $markdown
        $result.Output | Should -Match 'Parsing Service Complexity Matrix'
        Get-Row $result.Output 'Lambda' | Should -BeLike '*| High | 4 |*'
    }

    It 'exits 1 when the inventory is missing' {
        & $script:Pwsh -NoProfile -File $script:Scorer -InventoryPath (Join-Path $TestDrive 'absent.json') 2>$null | Out-Null
        $LASTEXITCODE | Should -Be 1
    }
}
