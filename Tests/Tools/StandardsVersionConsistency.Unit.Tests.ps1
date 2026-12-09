#requires -modules @{ ModuleName = "Pester"; ModuleVersion = "6.2.0"; MaximumVersion = "6.999" }

Describe 'AtlassianPS.Standards release blueprint consistency' -Tag Unit {
    BeforeAll {
        . "$PSScriptRoot/../Helpers/TestTools.ps1"
        $script:projectRoot = Resolve-ProjectRoot
        $script:standardsActionSha = '7efc986344a4e8c4ffb108d5e3b69f45ef3857c4'

        $requirements = Import-PowerShellDataFile -Path (Join-Path $script:projectRoot 'Tools/build.requirements.psd1')
        $standardsRequirement = $requirements |
            Where-Object ModuleName -EQ 'AtlassianPS.Standards' |
            Select-Object -First 1
        $script:standardsVersion = [string]$standardsRequirement.RequiredVersion
        $script:workflowRoot = Join-Path $script:projectRoot '.github/workflows'
        $script:buildScript = Get-Content (Join-Path $script:projectRoot 'JiraAgilePS.build.ps1') -Raw
    }

    It 'pins every Standards workflow dependency to the released build dependency' {
        $matches = foreach ($workflow in Get-ChildItem $script:workflowRoot -Filter '*.yml') {
            $content = Get-Content -LiteralPath $workflow.FullName -Raw
            [regex]::Matches(
                $content,
                'AtlassianPS/AtlassianPS\.Standards/\.github/(?:actions/[^\s@]+|workflows/module_release\.yml)@(?<sha>[0-9a-f]{40})\s+#\s+v(?<version>\d+\.\d+\.\d+)'
            )
        }

        @($matches).Count | Should -BeGreaterThan 0
        @($matches | ForEach-Object { $_.Groups['sha'].Value } | Select-Object -Unique) |
            Should -Be @($script:standardsActionSha)
        @($matches | ForEach-Object { $_.Groups['version'].Value } | Select-Object -Unique) |
            Should -Be @($script:standardsVersion)
    }

    It 'uses a safe pull request release intent workflow' {
        $content = Get-Content (Join-Path $script:workflowRoot 'release_intent.yml') -Raw

        $content | Should -Match 'pull_request:'
        $content | Should -Match 'pull-requests:\s+read'
        $content | Should -Match 'issues:\s+write'
        $content | Should -Match 'validate-release-intent@[0-9a-f]{40}'
        $content | Should -Not -Match 'actions/checkout|\brun:'
    }

    It 'uses the shared continuous release workflow' {
        $content = Get-Content (Join-Path $script:workflowRoot 'continuous_release.yml') -Raw

        $content | Should -Match 'workflow_run:'
        $content | Should -Match 'workflows:\s*\[CI\]'
        $content | Should -Match 'workflows/module_release\.yml@[0-9a-f]{40}'
        $content | Should -Match 'module-name:\s*JiraAgilePS'
        $content | Should -Match 'prerelease_branch:'
        $content | Should -Match 'prerelease-branch: \$\{\{ inputs.prerelease_branch \}\}'
        $content | Should -Match 'issues:\s+read'
    }

    It 'delegates CI to the immutable Standards workflow' {
        $content = Get-Content (Join-Path $script:workflowRoot 'ci.yml') -Raw

        $content | Should -Match 'AtlassianPS/AtlassianPS\.Standards/\.github/workflows/module_ci\.yml@[0-9a-f]{40}\s+#\s+v\d+\.\d+\.\d+'
        $content | Should -Match 'smoke-profile:\s+jira'
        $content | Should -Match '(?ms)ci-required:.*?name:\s+CI Result.*?needs:\s+module-ci'
        $content | Should -Not -Match 'actions/checkout@|Invoke-Build|upload-artifact@'
    }

    It 'does not retain the legacy tag release workflow or build publish task' {
        Join-Path $script:workflowRoot 'release.yml' | Should -Not -Exist
        $script:buildScript | Should -Not -Match 'Task Publish\b|PSGalleryAPIKey|Publish-Module'
    }

    It 'keeps source release notes empty until release preparation' {
        $manifest = Import-PowerShellDataFile (Join-Path $script:projectRoot 'JiraAgilePS/JiraAgilePS.psd1')

        $manifest.PrivateData.PSData.ReleaseNotes | Should -BeNullOrEmpty
        $script:buildScript | Should -Match 'Task SetSourceVersion'
        $script:buildScript | Should -Match 'Get-AtlassianPSReleaseNotesFromChangelog[\s\S]+-ReleaseNotes\s+\$releaseNotes'
    }

    It 'keeps GitHub Actions dependency updates non-releasing' {
        $content = Get-Content (Join-Path $script:projectRoot '.github/dependabot.yml') -Raw

        $content | Should -Match 'package-ecosystem:\s*"github-actions"[\s\S]+labels:[\s\S]+- dependencies[\s\S]+- github_actions[\s\S]+- "release:none"'
        $content | Should -Match 'ignore:[\s\S]+dependency-name:\s*"AtlassianPS/AtlassianPS\.Standards\*"'
    }

    It 'reads the Standards version from build.requirements in local tooling' {
        $setupScript = Get-Content (Join-Path $script:projectRoot 'Tools/setup.ps1') -Raw

        $setupScript | Should -Match '\$buildRequirements\s*=\s*Import-PowerShellDataFile'
        $setupScript | Should -Match '-RequiredVersion\s+\$standardsVersion'
        $script:buildScript | Should -Match '\$buildRequirements\s*=\s*Import-LocalizedData'
        $script:buildScript | Should -Match "Import-Module AtlassianPS\.Standards -RequiredVersion \(Get-BuildRequirementVersion -ModuleName 'AtlassianPS\.Standards'\)"
    }
}
