# Tests for tools/Sdlc: the SDLC loop as code. Pure functions are called directly; git-based
# functions run against a throwaway repository in $TestDrive.
BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '../../tools/Sdlc/Sdlc.psd1') -Force
    $script:Templates = Join-Path $PSScriptRoot '../../sdlc'

    function Initialize-TestRepo([string] $Name) {
        $root = Join-Path $TestDrive $Name
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        Copy-Item -LiteralPath $script:Templates -Destination $root -Recurse -Force
        & git -C $root init --quiet --initial-branch main
        & git -C $root config user.name 'Test Human'
        & git -C $root config user.email 'human@example.com'
        & git -C $root config commit.gpgsign false
        & git -C $root add -A
        & git -C $root commit --quiet -m 'init'
        $root
    }

    function Write-Artifact([string] $Root, [string] $Name, [string] $Status, [string] $Extra = '') {
        $dir = Join-Path $Root 'changes/0001-lookup'
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $dir "$Name.md") -Value "---`ntitle: Lookup`nkind: feature`nstatus: $Status`n$Extra---`n# $Name`n"
    }
}

Describe 'Front matter' {
    It 'parses keys case-insensitively and returns the body' {
        $parsed = ConvertFrom-SdlcFrontMatter -Text "---`nTitle: Hello`nstatus: 'accepted'`n---`n# Body`ntext"
        $parsed.Meta['title'] | Should -Be 'Hello'
        $parsed.Meta['status'] | Should -Be 'accepted'
        $parsed.Body | Should -Match '^# Body'
    }

    It 'treats text without front matter as all body' {
        (ConvertFrom-SdlcFrontMatter -Text '# Just text').Meta.Count | Should -Be 0
    }

    It 'sets an existing key and adds a missing one, keeping the body' {
        $text = Set-SdlcFrontMatterValue -Text "---`nstatus: draft`n---`nbody" -Key status -Value proposed
        $text = Set-SdlcFrontMatterValue -Text $text -Key 'approved-by' -Value 'Dana'
        $parsed = ConvertFrom-SdlcFrontMatter -Text $text
        $parsed.Meta['status'] | Should -Be 'proposed'
        $parsed.Meta['approved-by'] | Should -Be 'Dana'
        $parsed.Body | Should -Be 'body'
    }
}

Describe 'Stages' {
    BeforeAll { $script:Config = Get-SdlcConfig -Root $TestDrive }

    It 'walks plan -> design -> build -> maintain: <case>' -ForEach @(
        @{ case = 'no intent'; intent = $null; spec = $null; plan = $null; kind = 'feature'; stage = 'plan'; code = $false }
        @{ case = 'intent draft'; intent = 'draft'; spec = $null; plan = $null; kind = 'feature'; stage = 'plan'; code = $false }
        @{ case = 'intent accepted'; intent = 'accepted'; spec = $null; plan = $null; kind = 'feature'; stage = 'design'; code = $false }
        @{ case = 'spec proposed'; intent = 'accepted'; spec = 'proposed'; plan = $null; kind = 'feature'; stage = 'design'; code = $false }
        @{ case = 'spec accepted'; intent = 'accepted'; spec = 'accepted'; plan = $null; kind = 'feature'; stage = 'build'; code = $false }
        @{ case = 'plan proposed'; intent = 'accepted'; spec = 'accepted'; plan = 'proposed'; kind = 'feature'; stage = 'build'; code = $false }
        @{ case = 'plan approved'; intent = 'accepted'; spec = 'accepted'; plan = 'approved'; kind = 'feature'; stage = 'build'; code = $true }
        @{ case = 'bugfix skips spec'; intent = 'accepted'; spec = $null; plan = 'approved'; kind = 'bugfix'; stage = 'build'; code = $true }
        @{ case = 'shipped'; intent = 'accepted'; spec = 'accepted'; plan = 'done'; kind = 'feature'; stage = 'maintain'; code = $false }
    ) {
        $make = { param($s) if ($s) { [pscustomobject]@{ Status = $s } } }
        $change = [pscustomobject]@{ Id = '0001'; Kind = $kind; Intent = & $make $intent; Spec = & $make $spec; Plan = & $make $plan }
        $result = Get-SdlcStage -Change $change -Config $script:Config
        $result.Stage | Should -Be $stage
        $result.CodeAllowed | Should -Be $code
        $result.Next | Should -Not -BeNullOrEmpty
    }
}

Describe 'Changes and the edit gate' {
    BeforeAll {
        $script:Root = Initialize-TestRepo 'gate'
        Write-Artifact -Root $script:Root -Name 'intent' -Status 'accepted' -Extra "approved-by: PO`n"
        Write-Artifact -Root $script:Root -Name 'spec' -Status 'accepted' -Extra "approved-by: PO`n"
        Write-Artifact -Root $script:Root -Name 'plan' -Status 'proposed'
    }

    It 'reads changes with title, kind and stage' {
        $change = Get-SdlcChange -Root $script:Root -Id 1
        $change.Id | Should -Be '0001'
        $change.Title | Should -Be 'Lookup'
        $change.Stage | Should -Be 'build'
        $change.CodeAllowed | Should -BeFalse
    }

    It 'finds the active change from the branch name or SDLC_CHANGE' {
        (Get-SdlcActiveChange -Root $script:Root -Branch 'change/0001-lookup').Id | Should -Be '0001'
        (Get-SdlcActiveChange -Root $script:Root -Branch 'fix/0001').Id | Should -Be '0001'
        Get-SdlcActiveChange -Root $script:Root -Branch 'feature/whatever' | Should -BeNullOrEmpty
        $env:SDLC_CHANGE = '1'
        try { (Get-SdlcActiveChange -Root $script:Root -Branch 'main').Id | Should -Be '0001' }
        finally { Remove-Item Env:SDLC_CHANGE }
    }

    It 'gates <path> on <branch>: <decision>' -ForEach @(
        @{ path = 'src/App.cs'; branch = 'change/0001-lookup'; decision = 'deny' }
        @{ path = 'src/App.cs'; branch = 'main'; decision = 'deny' }
        @{ path = 'src/App.cs'; branch = 'deps/bump'; decision = 'allow' }
        @{ path = 'tests/AppTests.cs'; branch = 'main'; decision = 'allow' }
        @{ path = 'README.md'; branch = 'main'; decision = 'allow' }
        @{ path = '../outside.cs'; branch = 'main'; decision = 'allow' }
    ) {
        (Test-SdlcEditAllowed -Path $path -Root $script:Root -Branch $branch).Decision | Should -Be $decision
    }

    It 'turns deny into ask in warn mode and allows everything when off' {
        $config = Get-SdlcConfig -Root $script:Root
        $config.gateMode = 'warn'
        (Test-SdlcEditAllowed -Path 'src/App.cs' -Root $script:Root -Branch 'main' -Config $config).Decision | Should -Be 'ask'
        $config.gateMode = 'off'
        (Test-SdlcEditAllowed -Path 'src/App.cs' -Root $script:Root -Branch 'main' -Config $config).Decision | Should -Be 'allow'
    }

    It 'creates a numbered change from the template' {
        $created = New-SdlcChange -Title 'Retry on 429 from the billing API!' -Kind bugfix -Author 'Dana' -External 'AB#42' -Root $script:Root
        $created.Id | Should -Be '0002'
        $created.Branch | Should -Be 'change/0002-retry-on-429-from-the-billing-api'
        $intent = Get-SdlcChange -Root $script:Root -Id 2
        $intent.Kind | Should -Be 'bugfix'
        $intent.External | Should -Be 'AB#42'
        $intent.Intent.Status | Should -Be 'draft'
        $intent.Intent.Body | Should -Match '## Problem'
    }

    It 'approves as a named human, then ships' {
        Approve-SdlcArtifact -Id 1 -Artifact plan -ApprovedBy 'Tech Lead' -Root $script:Root
        $change = Get-SdlcChange -Root $script:Root -Id 1
        $change.Plan.Status | Should -Be 'approved'
        $change.Plan.ApprovedBy | Should -Be 'Tech Lead'
        $change.CodeAllowed | Should -BeTrue
        Complete-SdlcChange -Id 1 -Version '1.4.0' -Root $script:Root
        $shipped = Get-SdlcChange -Root $script:Root -Id 1
        $shipped.Stage | Should -Be 'maintain'
        $shipped.Plan.Meta['shipped-in'] | Should -Be '1.4.0'
        (Test-SdlcEditAllowed -Path 'changes/0001-lookup/plan.md' -Root $script:Root -NewContent 'x').Decision | Should -Be 'deny'
    }
}

Describe 'Test lock' {
    It 'refuses to lock while test changes are uncommitted, then locks at HEAD and unlocks' {
        $root = Initialize-TestRepo 'lock'
        New-Item -ItemType Directory -Path (Join-Path $root 'tests') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $root 'tests/BugTests.cs') -Value 'failing test'
        { Set-SdlcTestLock -Id 3 -Root $root } | Should -Throw '*Commit the failing test first*'
        & git -C $root add -A
        & git -C $root commit --quiet -m '[0003] failing test'
        Set-SdlcTestLock -Id 3 -Root $root
        $lock = Get-SdlcTestLock -Root $root
        $lock.change | Should -Be '0003'
        $lock.commit | Should -Be ((& git -C $root rev-parse --short HEAD) -join '')
        (Test-SdlcEditAllowed -Path 'tests/BugTests.cs' -Root $root).Decision | Should -Be 'deny'
        Set-SdlcTestLock -Id 3 -Root $root -Unlock
        Get-SdlcTestLock -Root $root | Should -BeNullOrEmpty
    }
}

Describe 'Approval provenance' {
    It 'flags approvals committed with an agent marker and accepts human ones' {
        $root = Initialize-TestRepo 'provenance'
        Write-Artifact -Root $root -Name 'intent' -Status 'proposed'
        & git -C $root add -A
        & git -C $root commit --quiet -m 'intent'
        $base = (& git -C $root rev-parse HEAD) -join ''

        Write-Artifact -Root $root -Name 'intent' -Status 'accepted' -Extra "approved-by: PO`n"
        & git -C $root commit --quiet -am 'approve intent'
        @(Test-SdlcApprovalProvenance -Base $base -Root $root).Count | Should -Be 0

        Write-Artifact -Root $root -Name 'spec' -Status 'accepted'
        & git -C $root add -A
        & git -C $root commit --quiet -m "spec`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
        $violations = @(Test-SdlcApprovalProvenance -Base $base -Root $root)
        $violations.Count | Should -Be 1
        $violations[0].Marker | Should -Be 'Co-Authored-By: Claude'
    }
}

Describe 'Plan drift' {
    It 'reads the Files section' {
        $plan = "# Plan`n## Files`n- ``src/A.cs`` - why`n* ``tests/ATests.cs```n- not a path`n## Order of work`n- ``src/Other.cs``"
        Get-SdlcPlannedFile -PlanText $plan | Should -Be @('src/A.cs', 'tests/ATests.cs')
    }

    It 'reports unplanned and untouched files, ignoring artifacts and docs' {
        $drift = Compare-SdlcPlan -Planned @('src/A.cs', 'src/B/*', 'tests/ATests.cs') -Changed @('src/A.cs', 'src/B/x.cs', 'src/C.cs', 'changes/0001-x/plan.md', 'README.md')
        $drift.Unplanned | Should -Be @('src/C.cs')
        $drift.Untouched | Should -Be @('tests/ATests.cs')
        $drift.MatchRatio | Should -Be 0.5
    }
}

Describe 'Flow metrics' {
    It 'measures intent -> spec -> plan -> code and spec rework from git history' {
        $root = Initialize-TestRepo 'metrics'
        $env:GIT_AUTHOR_DATE = $env:GIT_COMMITTER_DATE = '2026-12-01T09:00:00Z'
        Write-Artifact -Root $root -Name 'intent' -Status 'accepted'
        & git -C $root add -A; & git -C $root commit --quiet -m '[0001] intent'
        $env:GIT_AUTHOR_DATE = $env:GIT_COMMITTER_DATE = '2026-12-01T15:00:00Z'
        Write-Artifact -Root $root -Name 'spec' -Status 'accepted'
        & git -C $root add -A; & git -C $root commit --quiet -m '[0001] spec'
        $env:GIT_AUTHOR_DATE = $env:GIT_COMMITTER_DATE = '2026-12-02T09:00:00Z'
        Write-Artifact -Root $root -Name 'plan' -Status 'approved'
        & git -C $root add -A; & git -C $root commit --quiet -m '[0001] plan'
        $env:GIT_AUTHOR_DATE = $env:GIT_COMMITTER_DATE = '2026-12-02T11:00:00Z'
        New-Item -ItemType Directory -Path (Join-Path $root 'src') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $root 'src/A.cs') -Value 'code'
        & git -C $root add -A; & git -C $root commit --quiet -m '[0001] add lookup'
        $env:GIT_AUTHOR_DATE = $env:GIT_COMMITTER_DATE = '2026-12-02T12:00:00Z'
        Write-Artifact -Root $root -Name 'spec' -Status 'accepted' -Extra "note: changed after build`n"
        & git -C $root add -A; & git -C $root commit --quiet -m '[0001] spec fix'
        Remove-Item Env:GIT_AUTHOR_DATE, Env:GIT_COMMITTER_DATE

        $metric = Get-SdlcMetric -Root $root | Where-Object Id -EQ '0001'
        $metric.IntentToSpecHours | Should -Be 6
        $metric.SpecToPlanHours | Should -Be 18
        $metric.PlanToCodeHours | Should -Be 2
        $metric.SpecCommitsAfterCode | Should -Be 1
    }
}

Describe 'Control bands' {
    BeforeAll {
        # A steady baseline around 2% with small noise.
        $script:Baseline = [double[]] @(0.020, 0.021, 0.019, 0.020, 0.022, 0.018, 0.020, 0.021, 0.019, 0.020, 0.021, 0.020, 0.019, 0.022, 0.018, 0.020, 0.021, 0.019, 0.020, 0.020)
    }

    It 'stays at tier 0 for normal noise' {
        $result = Get-ControlBandResult -Values ($script:Baseline + [double[]] @(0.020, 0.021, 0.019, 0.020, 0.019, 0.021, 0.020, 0.020))
        $result.Tier | Should -Be 0
        $result.Action | Should -Be 'none'
    }

    It 'goes to tier 3 (propose) for a spike beyond 3 sigma' {
        $result = Get-ControlBandResult -Values ($script:Baseline + [double[]] @(0.020, 0.021, 0.019, 0.020, 0.019, 0.021, 0.020, 0.080)) -Metric 'failure-rate'
        $result.Tier | Should -Be 3
        $result.Rules | Should -Contain '1: latest point beyond 3 sigma'
        $result.Metric | Should -Be 'failure-rate'
    }

    It 'goes to tier 2 (diagnose) for 2 of 3 beyond 2 sigma' {
        $sigma = 0.00112
        $high = 0.020 + 2.5 * $sigma
        $result = Get-ControlBandResult -Values ($script:Baseline + [double[]] @(0.020, 0.021, 0.019, 0.020, 0.019, $high, 0.020, $high))
        $result.Tier | Should -Be 2
    }

    It 'goes to tier 1 (log) for a slow drift: 8 in a row above the mean' {
        $result = Get-ControlBandResult -Values ($script:Baseline + [double[]] @(0.0205, 0.0206, 0.0205, 0.0207, 0.0205, 0.0206, 0.0205, 0.0206))
        $result.Tier | Should -Be 1
        $result.Rules | Should -Contain '4: 8 in a row above the mean'
    }

    It 'ignores drops for Direction Up and catches them for Down' {
        $values = $script:Baseline + [double[]] @(0.020, 0.021, 0.019, 0.020, 0.019, 0.021, 0.020, 0.001)
        (Get-ControlBandResult -Values $values -Direction Up).Tier | Should -Be 0
        (Get-ControlBandResult -Values $values -Direction Down).Tier | Should -Be 3
    }

    It 'needs enough points for a baseline' {
        { Get-ControlBandResult -Values ([double[]] @(1, 2, 3, 4, 5, 6, 7, 8, 9)) } | Should -Throw '*Need at least*'
    }
}
