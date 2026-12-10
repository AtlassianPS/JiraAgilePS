#requires -modules @{ ModuleName = "Pester"; ModuleVersion = "6.3.0"; MaximumVersion = "6.999" }

Describe 'AtlassianPS.Standards release blueprint consistency' -Tag Unit {
    BeforeAll {
        . "$PSScriptRoot/../Helpers/TestTools.ps1"
        $script:projectRoot = Resolve-ProjectRoot

        $requirements = Import-PowerShellDataFile -Path (Join-Path $script:projectRoot 'Tools/build.requirements.psd1')
        $standardsRequirement = $requirements |
            Where-Object ModuleName -EQ 'AtlassianPS.Standards' |
            Select-Object -First 1
        $script:standardsVersion = [string]$standardsRequirement.RequiredVersion
        $script:workflowRoot = Join-Path $script:projectRoot '.github/workflows'
        $script:buildScript = Get-Content (Join-Path $script:projectRoot 'JiraAgilePS.build.ps1') -Raw
    }

    # Renovate moves the workflow pins and the build pin in one pull request,
    # but the GitHub tag and the Gallery release can clear the release-age wait on different days,
    # so a pull request can arrive with only one of them moved.
    It 'pins every Standards workflow dependency to one commit of the released build dependency' {
        $matches = foreach ($workflow in Get-ChildItem $script:workflowRoot -Filter '*.yml') {
            $content = Get-Content -LiteralPath $workflow.FullName -Raw
            [regex]::Matches(
                $content,
                'AtlassianPS/AtlassianPS\.Standards/[^\s@]+@(?<ref>\S+)(?:[^\S\r\n]+#[^\S\r\n]+v(?<version>\S+))?'
            )
        }

        @($matches).Count | Should -BeGreaterThan 0
        foreach ($match in $matches) {
            $match.Groups['ref'].Value | Should -Match '^[0-9a-f]{40}$' -Because $match.Value
            $match.Groups['version'].Value | Should -Be $script:standardsVersion -Because $match.Value
        }
        @($matches | ForEach-Object { $_.Groups['ref'].Value } | Select-Object -Unique) |
            Should -HaveCount 1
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

    It 'reads the Standards version from build.requirements in local tooling' {
        $setupScript = Get-Content (Join-Path $script:projectRoot 'Tools/setup.ps1') -Raw

        $setupScript | Should -Match '\$buildRequirements\s*=\s*Import-PowerShellDataFile'
        $setupScript | Should -Match '-RequiredVersion\s+\$standardsVersion'
        $script:buildScript | Should -Match '\$buildRequirements\s*=\s*Import-LocalizedData'
        $script:buildScript | Should -Match "Import-Module AtlassianPS\.Standards -RequiredVersion \(Get-BuildRequirementVersion -ModuleName 'AtlassianPS\.Standards'\)"
    }
}
