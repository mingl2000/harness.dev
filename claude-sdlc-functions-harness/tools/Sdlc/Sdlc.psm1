<#
    The AI-native SDLC loop as code: changes, their artifacts and stages, the gates the
    Guard-Sdlc hook and CI enforce, test locks, approval provenance, plan drift, flow metrics
    and the control bands the Maintain stage uses.

    A change is a folder changes/<id>-<slug>/ holding the artifacts each stage commits:
      intent.md  Plan    the problem and outcome, accepted by the product owner
      spec.md    Design  requirements + design, accepted (skipped for bugfix/incident kinds)
      plan.md    Build   files, order, risks, proof of completion, approved before code
    Each starts with front matter (--- key: value ---). Approval is a human act: status
    accepted/approved plus approved-by. Claude may draft, never approve.

    Pure functions where possible (tests call them directly); git is the only external tool.
#>
Set-StrictMode -Version Latest

$script:Artifacts = @('intent', 'spec', 'plan')
$script:DefaultConfig = [ordered]@{
    changesDir          = 'changes'
    branchPattern       = '^(change|feat|fix|incident|sec)/(?<id>\d{4})(-|$)'
    exemptBranchPattern = '^(chore|deps|docs|release)/'
    gatedPaths          = @('src/*', 'infra/*')
    testPaths           = @('tests/*')
    gateMode            = 'enforce'
    skipSpecForKinds    = @('bugfix', 'incident')
    approvedStatuses    = @('accepted', 'approved')
    agentMarkers        = @('Co-Authored-By: Claude', 'noreply@anthropic.com', 'claude[bot]', 'Claude-Session:')
    evals               = @{ passRate = 0.8; maxTurns = 40 }
}

function Get-SdlcConfig {
    <#
    .SYNOPSIS
        sdlc/config.json merged over the defaults (missing file: defaults).
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([string] $Root = $PWD.Path)
    $config = @{}
    foreach ($key in $script:DefaultConfig.Keys) { $config[$key] = $script:DefaultConfig[$key] }
    $path = Join-Path $Root 'sdlc/config.json'
    if (Test-Path -LiteralPath $path) {
        $file = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -AsHashtable
        foreach ($key in $file.Keys) { $config[$key] = $file[$key] }
    }
    $config['Root'] = $Root
    return $config
}

function ConvertFrom-SdlcFrontMatter {
    <#
    .SYNOPSIS
        Splits a Markdown artifact into its front matter (flat key: value pairs) and body.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Text)
    $meta = [ordered]@{}
    $body = $Text
    $match = [regex]::Match($Text, '^\uFEFF?---\r?\n(?<fm>.*?)\r?\n---\r?\n?(?<body>.*)$', 'Singleline')
    if ($match.Success) {
        foreach ($line in $match.Groups['fm'].Value -split '\r?\n') {
            $pair = [regex]::Match($line, '^\s*(?<key>[A-Za-z][\w-]*)\s*:\s*(?<value>.*?)\s*$')
            if ($pair.Success) {
                $meta[$pair.Groups['key'].Value.ToLowerInvariant()] = $pair.Groups['value'].Value.Trim('"', "'")
            }
        }
        $body = $match.Groups['body'].Value
    }
    return @{ Meta = $meta; Body = $body }
}

function Set-SdlcFrontMatterValue {
    <#
    .SYNOPSIS
        Returns the artifact text with one front matter key set (added if missing). Pure: it
        changes a string, not a file.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Pure string function')]
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)] [string] $Text,
        [Parameter(Mandatory)] [string] $Key,
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $Value
    )
    $match = [regex]::Match($Text, '^(?<open>\uFEFF?---\r?\n)(?<fm>.*?)(?<close>\r?\n---)', 'Singleline')
    if (-not $match.Success) { throw 'The artifact has no front matter (--- ... ---) at the top.' }
    $lines = [System.Collections.Generic.List[string]]::new()
    $found = $false
    foreach ($line in $match.Groups['fm'].Value -split '\r?\n') {
        if ($line -match "^\s*$([regex]::Escape($Key))\s*:") {
            $lines.Add("${Key}: $Value")
            $found = $true
        }
        else {
            $lines.Add($line)
        }
    }
    if (-not $found) { $lines.Add("${Key}: $Value") }
    return $match.Groups['open'].Value + ($lines -join "`n") + $match.Groups['close'].Value + $Text.Substring($match.Length)
}

function Test-SdlcApproved {
    <#
    .SYNOPSIS
        True when an artifact's status is one of approvedStatuses (accepted/approved).
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([AllowNull()] [object] $Artifact, [hashtable] $Config = (Get-SdlcConfig))
    if (-not $Artifact) { return $false }
    return [bool] ($Config.approvedStatuses -contains ([string] $Artifact.Status).ToLowerInvariant())
}

function Read-SdlcArtifact([string] $Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $parsed = ConvertFrom-SdlcFrontMatter -Text (Get-Content -LiteralPath $Path -Raw)
    $meta = $parsed.Meta
    [pscustomobject]@{
        Path       = $Path
        Status     = if ($meta.Contains('status')) { $meta['status'] } else { 'draft' }
        ApprovedBy = if ($meta.Contains('approved-by')) { $meta['approved-by'] } else { '' }
        Meta       = $meta
        Body       = $parsed.Body
    }
}

function Get-SdlcStage {
    <#
    .SYNOPSIS
        Where a change is in the loop, what may happen now and what comes next.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)] [pscustomobject] $Change, [hashtable] $Config = (Get-SdlcConfig))
    $skipSpec = $Config.skipSpecForKinds -contains $Change.Kind
    $intentOk = Test-SdlcApproved $Change.Intent $Config
    $specOk = $skipSpec -or (Test-SdlcApproved $Change.Spec $Config)
    $planOk = Test-SdlcApproved $Change.Plan $Config
    $done = $Change.Plan -and $Change.Plan.Status -eq 'done'
    $result = if ($done) {
        @('maintain', 'Shipped. Watch the control bands; findings come back as a new intent.md.')
    }
    elseif (-not $Change.Intent) {
        @('plan', 'Write intent.md (/intent).')
    }
    elseif (-not $intentOk) {
        @('plan', "intent.md is '$($Change.Intent.Status)': the product owner accepts it (./sdlc.ps1 approve $($Change.Id) intent).")
    }
    elseif (-not $specOk -and -not $Change.Spec) {
        @('design', 'Write spec.md from the accepted intent (/spec).')
    }
    elseif (-not $specOk) {
        @('design', "spec.md is '$($Change.Spec.Status)': resolve flagged policy concerns, then the product owner accepts it.")
    }
    elseif (-not $Change.Plan) {
        @('build', 'Write plan.md in plan mode (/plan). No production code until it is approved.')
    }
    elseif (-not $planOk) {
        @('build', "plan.md is '$($Change.Plan.Status)': a human approves it (./sdlc.ps1 approve $($Change.Id) plan) before code.")
    }
    else {
        @('build', 'Plan approved: implement it (/build), prove it with tests (/test), open the PR (/review).')
    }
    [pscustomobject]@{ Stage = $result[0]; Next = $result[1]; CodeAllowed = [bool] ($intentOk -and $specOk -and $planOk -and -not $done) }
}

function Get-SdlcChange {
    <#
    .SYNOPSIS
        The changes under changes/, with their artifacts and stage. -Id picks one ('0001' or 1).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([string] $Root = $PWD.Path, [string] $Id, [hashtable] $Config)
    if (-not $Config) { $Config = Get-SdlcConfig -Root $Root }
    $dir = Join-Path $Root $Config.changesDir
    if (-not (Test-Path -LiteralPath $dir)) { return }
    $wanted = if ($Id) { '{0:D4}' -f [int] $Id } else { $null }
    foreach ($folder in Get-ChildItem -LiteralPath $dir -Directory | Sort-Object Name) {
        $nameMatch = [regex]::Match($folder.Name, '^(?<id>\d{4})(-(?<slug>.+))?$')
        if (-not $nameMatch.Success) { continue }
        $changeId = $nameMatch.Groups['id'].Value
        if ($wanted -and $changeId -ne $wanted) { continue }
        $artifacts = @{}
        foreach ($name in $script:Artifacts) { $artifacts[$name] = Read-SdlcArtifact (Join-Path $folder.FullName "$name.md") }
        $first = @($artifacts['intent'], $artifacts['spec'], $artifacts['plan']) | Where-Object { $_ } | Select-Object -First 1
        $meta = if ($first) { $first.Meta } else { @{} }
        $change = [pscustomobject]@{
            Id       = $changeId
            Slug     = $nameMatch.Groups['slug'].Value
            Path     = $folder.FullName
            Title    = if ($meta.Contains('title')) { $meta['title'] } else { $nameMatch.Groups['slug'].Value }
            Kind     = if ($meta.Contains('kind')) { $meta['kind'] } else { 'feature' }
            External = if ($meta.Contains('external')) { $meta['external'] } else { '' }
            Intent   = $artifacts['intent']
            Spec     = $artifacts['spec']
            Plan     = $artifacts['plan']
        }
        $stage = Get-SdlcStage -Change $change -Config $Config
        $change | Add-Member -NotePropertyName Stage -NotePropertyValue $stage.Stage
        $change | Add-Member -NotePropertyName Next -NotePropertyValue $stage.Next
        $change | Add-Member -NotePropertyName CodeAllowed -NotePropertyValue $stage.CodeAllowed
        $change
    }
}

function Get-SdlcBranch([string] $Root) {
    if ($env:SDLC_BRANCH) { return $env:SDLC_BRANCH }
    $branch = & git -C $Root branch --show-current 2>$null
    if ($LASTEXITCODE -eq 0 -and $branch) { return ([string] $branch).Trim() }
    return ''
}

function Get-SdlcActiveChange {
    <#
    .SYNOPSIS
        The change this working tree is on: $env:SDLC_CHANGE, else the branch name
        (change/0001-..., fix/0002-...), else nothing.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([string] $Root = $PWD.Path, [string] $Branch, [hashtable] $Config)
    if (-not $Config) { $Config = Get-SdlcConfig -Root $Root }
    $id = $env:SDLC_CHANGE
    if (-not $id) {
        if (-not $Branch) { $Branch = Get-SdlcBranch $Root }
        $match = [regex]::Match($Branch, $Config.branchPattern)
        if ($match.Success) { $id = $match.Groups['id'].Value }
    }
    if (-not $id) { return $null }
    Get-SdlcChange -Root $Root -Id $id -Config $Config
}

function ConvertTo-SdlcRelativePath([string] $Path, [string] $Root) {
    $full = if ([IO.Path]::IsPathRooted($Path)) { $Path } else { Join-Path $Root $Path }
    $relative = [IO.Path]::GetRelativePath([IO.Path]::GetFullPath($Root), [IO.Path]::GetFullPath($full))
    if ($relative.StartsWith('..') -or [IO.Path]::IsPathRooted($relative)) { return $null }
    return $relative.Replace('\', '/')
}

function Test-SdlcPathMatch([string] $Relative, [object[]] $Patterns) {
    foreach ($pattern in $Patterns) { if ($Relative -like $pattern) { return $true } }
    return $false
}

function Get-SdlcTestLock {
    <#
    .SYNOPSIS
        The test lock (.sdlc/test-lock) or $null. While it exists, tests are read-only for Claude.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([string] $Root = $PWD.Path)
    $path = Join-Path $Root '.sdlc/test-lock'
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    try { Get-Content -LiteralPath $path -Raw | ConvertFrom-Json }
    catch { [pscustomobject]@{ change = ''; commit = ''; reason = 'unreadable lock file' } }
}

function Test-SdlcEditAllowed {
    <#
    .SYNOPSIS
        The stage gate for one file edit: {Decision = allow|deny|ask; Reason}.
    .DESCRIPTION
        - Approved artifacts are frozen; drafts may not be marked approved (humans approve).
        - .sdlc/test-lock is changed only by ./sdlc.ps1 lock-tests / unlock-tests.
        - While a test lock exists, testPaths are read-only (bug fixes: the failing test stays).
        - gatedPaths (production code, infra) need an active change whose plan is approved,
          unless the branch is exempt (chore/, deps/, docs/, release/).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)] [string] $Path,
        [string] $Root = $PWD.Path,
        [AllowEmptyString()] [string] $NewContent = '',
        [string] $Branch,
        [hashtable] $Config
    )
    if (-not $Config) { $Config = Get-SdlcConfig -Root $Root }
    $allow = [pscustomobject]@{ Decision = 'allow'; Reason = '' }
    $relative = ConvertTo-SdlcRelativePath $Path $Root
    if (-not $relative) { return $allow }

    $artifactPattern = "^$([regex]::Escape($Config.changesDir))/\d{4}[^/]*/(intent|spec|plan)\.md$"
    if ($relative -match $artifactPattern) {
        $current = Read-SdlcArtifact (Join-Path $Root $relative)
        if ($current -and ((Test-SdlcApproved $current $Config) -or $current.Status -eq 'done')) {
            return [pscustomobject]@{ Decision = 'deny'; Reason = "$relative is $($current.Status) by $($current.ApprovedBy) and frozen. To change it, ask a human to reopen it (set status: draft), or record the change in the next artifact." }
        }
        $statuses = ($Config.approvedStatuses | ForEach-Object { [regex]::Escape($_) }) -join '|'
        if ($NewContent -match "(?im)^\s*(status\s*:\s*[`"']?($statuses)\b|approved-by\s*:\s*\S)") {
            return [pscustomobject]@{ Decision = 'deny'; Reason = "Approving $relative is a human decision (separation of duties). Leave status: proposed and ask the approver to run ./sdlc.ps1 approve." }
        }
        return $allow
    }
    if ($relative -eq '.sdlc/test-lock') {
        return [pscustomobject]@{ Decision = 'deny'; Reason = 'The test lock changes only through ./sdlc.ps1 lock-tests (you) and ./sdlc.ps1 unlock-tests (a human).' }
    }
    $lock = Get-SdlcTestLock -Root $Root
    if ($lock -and (Test-SdlcPathMatch $relative $Config.testPaths)) {
        return [pscustomobject]@{ Decision = 'deny'; Reason = "Tests are locked for change $($lock.change) at $($lock.commit): make the failing test pass without editing it. If the test itself is wrong, stop and ask a human to run ./sdlc.ps1 unlock-tests." }
    }
    if ($Config.gateMode -eq 'off' -or -not (Test-SdlcPathMatch $relative $Config.gatedPaths)) { return $allow }

    if (-not $Branch) { $Branch = Get-SdlcBranch $Root }
    if ($Branch -and $Config.exemptBranchPattern -and $Branch -match $Config.exemptBranchPattern) { return $allow }
    $decision = if ($Config.gateMode -eq 'warn') { 'ask' } else { 'deny' }
    $change = Get-SdlcActiveChange -Root $Root -Branch $Branch -Config $Config
    if (-not $change) {
        return [pscustomobject]@{ Decision = $decision; Reason = "No change in flight on branch '$Branch', so $relative (production code) is gated. Start one with /intent (or /bugfix), work on a change/<id>-<slug> branch, or use a chore/ branch for trivial maintenance." }
    }
    if (-not $change.CodeAllowed) {
        return [pscustomobject]@{ Decision = $decision; Reason = "Change $($change.Id) is in the $($change.Stage) stage: $($change.Next)" }
    }
    return $allow
}

function Get-SdlcNextId {
    <#
    .SYNOPSIS
        The next free change id (0001, 0002, ...).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([string] $Root = $PWD.Path, [hashtable] $Config)
    if (-not $Config) { $Config = Get-SdlcConfig -Root $Root }
    $ids = @(Get-SdlcChange -Root $Root -Config $Config | ForEach-Object { [int] $_.Id })
    $next = if ($ids.Count) { [int] ($ids | Measure-Object -Maximum).Maximum + 1 } else { 1 }
    return '{0:D4}' -f $next
}

function New-SdlcChange {
    <#
    .SYNOPSIS
        Creates changes/<id>-<slug>/intent.md from sdlc/templates/intent.md.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)] [string] $Title,
        [ValidateSet('feature', 'bugfix', 'incident', 'security', 'chore')] [string] $Kind = 'feature',
        [string] $Author = '',
        [string] $External = '',
        [string] $Root = $PWD.Path
    )
    $config = Get-SdlcConfig -Root $Root
    $id = Get-SdlcNextId -Root $Root -Config $config
    $slug = ($Title.ToLowerInvariant() -replace '[^a-z0-9]+', '-').Trim('-')
    if ($slug.Length -gt 40) { $slug = $slug.Substring(0, 40).Trim('-') }
    $folder = Join-Path (Join-Path $Root $config.changesDir) "$id-$slug"
    $template = Join-Path $Root 'sdlc/templates/intent.md'
    $text = if (Test-Path -LiteralPath $template) { Get-Content -LiteralPath $template -Raw } else { "---`nstatus: draft`n---`n# Intent`n" }
    foreach ($pair in @(@('change', $id), @('title', $Title), @('kind', $Kind), @('author', $Author), @('external', $External), @('status', 'draft'), @('created', (Get-Date -Format 'yyyy-MM-dd')))) {
        $text = Set-SdlcFrontMatterValue -Text $text -Key $pair[0] -Value $pair[1]
    }
    $text = $text.Replace('<short title>', $Title)
    if ($PSCmdlet.ShouldProcess($folder, 'Create change')) {
        New-Item -ItemType Directory -Path $folder -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $folder 'intent.md') -Value $text -NoNewline -Encoding utf8NoBOM
    }
    [pscustomobject]@{ Id = $id; Path = $folder; Branch = "change/$id-$slug" }
}

function Approve-SdlcArtifact {
    <#
    .SYNOPSIS
        HUMANS ONLY. Marks an artifact accepted (intent, spec) or approved (plan) with your name.
        The Guard-Sdlc hook denies this to Claude, and CI rejects approvals in agent commits.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)] [string] $Id,
        [Parameter(Mandatory)] [ValidateSet('intent', 'spec', 'plan')] [string] $Artifact,
        [Parameter(Mandatory)] [string] $ApprovedBy,
        [string] $Root = $PWD.Path
    )
    $change = Get-SdlcChange -Root $Root -Id $Id
    if (-not $change) { throw "No change $Id under changes/." }
    $target = $change.$Artifact
    if (-not $target) { throw "Change $Id has no $Artifact.md yet." }
    $status = if ($Artifact -eq 'plan') { 'approved' } else { 'accepted' }
    $text = Get-Content -LiteralPath $target.Path -Raw
    $text = Set-SdlcFrontMatterValue -Text $text -Key 'status' -Value $status
    $text = Set-SdlcFrontMatterValue -Text $text -Key 'approved-by' -Value $ApprovedBy
    $text = Set-SdlcFrontMatterValue -Text $text -Key 'approved-on' -Value (Get-Date -Format 'yyyy-MM-dd')
    if ($PSCmdlet.ShouldProcess($target.Path, "Mark $status by $ApprovedBy")) {
        Set-Content -LiteralPath $target.Path -Value $text -NoNewline -Encoding utf8NoBOM
    }
}

function Complete-SdlcChange {
    <#
    .SYNOPSIS
        Marks a released change as shipped (plan.md status: done, shipped-in: <version>). Not an
        approval: the release step runs it after the tag is cut.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)] [string] $Id, [Parameter(Mandatory)] [string] $Version, [string] $Root = $PWD.Path)
    $change = Get-SdlcChange -Root $Root -Id $Id
    if (-not $change -or -not $change.Plan) { throw "Change $Id has no plan.md." }
    if (-not (Test-SdlcApproved $change.Plan)) { throw "Change $Id's plan is '$($change.Plan.Status)', not approved: it cannot have shipped." }
    $text = Get-Content -LiteralPath $change.Plan.Path -Raw
    $text = Set-SdlcFrontMatterValue -Text $text -Key 'status' -Value 'done'
    $text = Set-SdlcFrontMatterValue -Text $text -Key 'shipped-in' -Value $Version
    if ($PSCmdlet.ShouldProcess($change.Plan.Path, "Mark shipped in $Version")) {
        Set-Content -LiteralPath $change.Plan.Path -Value $text -NoNewline -Encoding utf8NoBOM
    }
}

function Set-SdlcTestLock {
    <#
    .SYNOPSIS
        Locks tests after the failing test is committed (bug fixes). Unlock is for humans.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)] [string] $Id, [string] $Root = $PWD.Path, [switch] $Unlock)
    $path = Join-Path $Root '.sdlc/test-lock'
    if ($Unlock) {
        if ($PSCmdlet.ShouldProcess($path, 'Remove test lock')) { Remove-Item -LiteralPath $path -ErrorAction SilentlyContinue }
        return
    }
    $status = & git -C $Root status --porcelain -- $script:DefaultConfig.testPaths.ForEach({ $_.TrimEnd('*') }) 2>$null
    if ($status) { throw "Commit the failing test first (uncommitted test changes):`n$($status -join "`n")" }
    $commit = (& git -C $Root rev-parse --short HEAD 2>$null) -join ''
    $lock = [ordered]@{ change = '{0:D4}' -f [int] $Id; commit = $commit; lockedAt = (Get-Date).ToString('o'); reason = 'failing test committed; fix without editing tests' }
    if ($PSCmdlet.ShouldProcess($path, 'Create test lock')) {
        New-Item -ItemType Directory -Path (Split-Path $path) -Force | Out-Null
        $lock | ConvertTo-Json | Set-Content -LiteralPath $path -Encoding utf8NoBOM
    }
}

function Get-SdlcPlannedFile {
    <#
    .SYNOPSIS
        Paths listed in plan.md's "## Files" section (backticked paths at the start of bullets).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $PlanText)
    $section = [regex]::Match($PlanText, '(?ms)^##\s+Files[^\n]*\n(?<s>.*?)(?=^##\s|\z)')
    if (-not $section.Success) { return }
    [regex]::Matches($section.Groups['s'].Value, '(?m)^\s*[-*]\s+`(?<p>[^`]+)`') | ForEach-Object { $_.Groups['p'].Value.Trim().Replace('\', '/') }
}

function Compare-SdlcPlan {
    <#
    .SYNOPSIS
        Plan drift: files the plan named vs files the diff changed (a Build-stage lagging metric).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $Planned, [Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $Changed, [string[]] $Ignore = @('changes/*', 'docs/*', '*.md', '*/packages.lock.json'))
    $code = @($Changed | Where-Object { -not (Test-SdlcPathMatch $_ $Ignore) })
    $planned = @($Planned | Where-Object { -not (Test-SdlcPathMatch $_ $Ignore) })
    $unplanned = @($code | Where-Object { $file = $_; -not ($planned | Where-Object { $file -like $_ }) })
    $untouched = @($planned | Where-Object { $p = $_; -not ($code | Where-Object { $_ -like $p }) })
    $match = if ($code.Count + $untouched.Count -eq 0) { 1.0 } else { [math]::Round(($code.Count - $unplanned.Count) / ($code.Count + $untouched.Count), 2) }
    [pscustomobject]@{ Unplanned = $unplanned; Untouched = $untouched; MatchRatio = $match }
}

function Test-SdlcApprovalProvenance {
    <#
    .SYNOPSIS
        Commits in Base..Head that add an approval (status: accepted/approved, approved-by) to a
        change artifact while carrying an agent marker. Separation of duties: the agent that
        writes cannot approve. Returns violations (empty = fine).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)] [string] $Base, [string] $Head = 'HEAD', [string] $Root = $PWD.Path)
    $config = Get-SdlcConfig -Root $Root
    $statuses = ($config.approvedStatuses | ForEach-Object { [regex]::Escape($_) }) -join '|'
    $commits = @(& git -C $Root rev-list "$Base..$Head" -- $config.changesDir 2>$null)
    foreach ($sha in $commits) {
        $message = (& git -C $Root show -s --format='%an <%ae>%n%cn <%ce>%n%B' $sha) -join "`n"
        $marker = $config.agentMarkers | Where-Object { $message.Contains($_) } | Select-Object -First 1
        if (-not $marker) { continue }
        $diff = (& git -C $Root show --format= --unified=0 $sha -- $config.changesDir) -join "`n"
        if ($diff -match "(?im)^\+\s*(status\s*:\s*($statuses)\b|approved-by\s*:\s*\S)") {
            [pscustomobject]@{ Commit = $sha; Marker = $marker; Reason = 'adds an approval in a commit made by or with the agent' }
        }
    }
}

function Get-SdlcCommitTime([string] $Root, [string] $Path, [switch] $Last) {
    $times = @(& git -C $Root log --format='%aI' -- $Path 2>$null)
    if (-not $times) { return $null }
    $pick = if ($Last) { $times[0] } else { $times[-1] }
    [datetimeoffset]::Parse($pick, [Globalization.CultureInfo]::InvariantCulture)
}

function Get-SdlcMetric {
    <#
    .SYNOPSIS
        Flow metrics per change from git history (the playbook's leading indicators):
        intent -> spec -> plan -> plan approved -> first code commit, and rework signals
        (spec/intent commits after code started). Code commits are those whose subject starts
        with the change id in brackets: "[0001] ...".
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([string] $Root = $PWD.Path)
    $config = Get-SdlcConfig -Root $Root
    foreach ($change in Get-SdlcChange -Root $Root -Config $config) {
        $rel = { param($a) if ($a) { ConvertTo-SdlcRelativePath $a.Path $Root } }
        $intentAt = if ($change.Intent) { Get-SdlcCommitTime $Root (& $rel $change.Intent) } else { $null }
        $specAt = if ($change.Spec) { Get-SdlcCommitTime $Root (& $rel $change.Spec) } else { $null }
        $planAt = if ($change.Plan) { Get-SdlcCommitTime $Root (& $rel $change.Plan) } else { $null }
        $planChangedAt = if ($change.Plan) { Get-SdlcCommitTime $Root (& $rel $change.Plan) -Last } else { $null }
        $code = @(& git -C $Root log --format='%aI' --fixed-strings --grep="[$($change.Id)]" -- $config.gatedPaths.ForEach({ $_.TrimEnd('*') }) 2>$null)
        $codeAt = if ($code) { [datetimeoffset]::Parse($code[-1], [Globalization.CultureInfo]::InvariantCulture) } else { $null }
        $reworkSpec = 0
        if ($codeAt -and $change.Spec) {
            $reworkSpec = @(& git -C $Root log --format='%aI' -- (& $rel $change.Spec) 2>$null |
                    Where-Object { [datetimeoffset]::Parse($_, [Globalization.CultureInfo]::InvariantCulture) -gt $codeAt }).Count
        }
        $hours = { param($from, $to) if ($from -and $to) { [math]::Round(($to - $from).TotalHours, 1) } else { $null } }
        [pscustomobject]@{
            Id                   = $change.Id
            Title                = $change.Title
            Stage                = $change.Stage
            IntentToSpecHours    = & $hours $intentAt $specAt
            SpecToPlanHours      = & $hours $(if ($specAt) { $specAt } else { $intentAt }) $planAt
            PlanToCodeHours      = & $hours $planChangedAt $codeAt
            SpecCommitsAfterCode = $reworkSpec
        }
    }
}

function Get-ControlBandResult {
    <#
    .SYNOPSIS
        Deterministic drift detection (no model): a baseline from the older points, Western
        Electric rules on the recent points, and the tier the Maintain stage acts on.
    .DESCRIPTION
        Values are oldest first. The last -RecentCount points are tested against the mean and
        standard deviation of the points before them.
          rule 1: one point beyond 3 sigma            -> tier 3 (propose: PR into review or runbook)
          rule 2: 2 of 3 beyond 2 sigma, same side    -> tier 2 (diagnose: read-only Claude)
          rule 3: 4 of 5 beyond 1 sigma, same side    -> tier 1 (log)
          rule 4: 8 in a row on one side of the mean  -> tier 1 (log)
        -Direction Up counts only rises (failure rate, latency); Down only falls (throughput).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)] [double[]] $Values,
        [ValidateRange(3, 100)] [int] $RecentCount = 8,
        [ValidateSet('Up', 'Down', 'Both')] [string] $Direction = 'Up',
        [string] $Metric = 'metric',
        [double] $MinimumSigma = 0.0
    )
    if ($Values.Count -lt $RecentCount + 5) { throw "Need at least $($RecentCount + 5) points for a baseline; got $($Values.Count)." }
    $baseline = $Values[0..($Values.Count - $RecentCount - 1)]
    $recent = $Values[($Values.Count - $RecentCount)..($Values.Count - 1)]
    $mean = ($baseline | Measure-Object -Average).Average
    $variance = ($baseline | ForEach-Object { [math]::Pow($_ - $mean, 2) } | Measure-Object -Sum).Sum / [math]::Max(1, $baseline.Count - 1)
    $sigma = [math]::Max([math]::Sqrt($variance), $MinimumSigma)
    if ($sigma -eq 0) { $sigma = [double]::Epsilon }
    $z = @($recent | ForEach-Object { ($_ - $mean) / $sigma })
    $sides = switch ($Direction) { 'Up' { @(1) } 'Down' { @(-1) } default { @(1, -1) } }
    $rules = [System.Collections.Generic.List[string]]::new()
    foreach ($side in $sides) {
        $s = @($z | ForEach-Object { $_ * $side })
        $n = $s.Count
        if ($s[-1] -gt 3) { $rules.Add('1: latest point beyond 3 sigma') }
        if (@($s[($n - 3)..($n - 1)] | Where-Object { $_ -gt 2 }).Count -ge 2) { $rules.Add('2: 2 of the last 3 beyond 2 sigma') }
        if (@($s[($n - 5)..($n - 1)] | Where-Object { $_ -gt 1 }).Count -ge 4) { $rules.Add('3: 4 of the last 5 beyond 1 sigma') }
        if ($n -ge 8 -and @($s[($n - 8)..($n - 1)] | Where-Object { $_ -gt 0 }).Count -eq 8) { $rules.Add('4: 8 in a row above the mean') }
    }
    $tier = 0
    if ($rules | Where-Object { $_ -like '3:*' -or $_ -like '4:*' }) { $tier = 1 }
    if ($rules | Where-Object { $_ -like '2:*' }) { $tier = 2 }
    if ($rules | Where-Object { $_ -like '1:*' }) { $tier = 3 }
    $action = @('none', 'log', 'diagnose (read-only Claude)', 'propose (PR into review, or a pre-approved runbook)')[$tier]
    [pscustomobject]@{
        Metric = $Metric; Latest = $recent[-1]; Mean = [math]::Round($mean, 4); Sigma = [math]::Round($sigma, 4)
        LatestSigma = [math]::Round($z[-1], 2); Rules = @($rules); Tier = $tier; Action = $action
    }
}

Export-ModuleMember -Function Get-SdlcConfig, ConvertFrom-SdlcFrontMatter, Set-SdlcFrontMatterValue, Test-SdlcApproved,
Get-SdlcStage, Get-SdlcChange, Get-SdlcActiveChange, Get-SdlcTestLock, Test-SdlcEditAllowed, Get-SdlcNextId,
New-SdlcChange, Approve-SdlcArtifact, Complete-SdlcChange, Set-SdlcTestLock, Get-SdlcPlannedFile, Compare-SdlcPlan,
Test-SdlcApprovalProvenance, Get-SdlcMetric, Get-ControlBandResult
