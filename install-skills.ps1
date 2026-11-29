<#
.SYNOPSIS
    Installs this repo's skills into Claude Code. Runs on Windows PowerShell 5.1 and on
    PowerShell 7 on Windows, macOS, and Linux. install-skills.sh does the same thing for
    Bash. Keep the two in step.

.DESCRIPTION
    What gets installed:
      Top-level skills, the ones each upstream publishes for Claude Code:
        - Matt Pocock's skills listed in mattpocock-skills/.claude-plugin/plugin.json
        - pstack's Claude Code skills in pstack/harness/pstack/claude-code/skills
      Dependencies: other skills in this repo that the top-level skills need, listed in
      skill-dependencies.txt. Nothing else is installed.

    When two skills share a name, Matt Pocock's wins, then pstack's Claude Code build, then
    the rest in path order.

    By default each skill is linked (a junction on Windows, a symlink elsewhere), so `git pull`
    updates installed skills right away. Re-running syncs: skills this script installed earlier
    that are no longer selected are removed. Folders it did not install are never touched
    unless you pass -Force.

.PARAMETER Copy
    Copy skill folders instead of linking them.
.PARAMETER Target
    Skills directory to install into (default: $env:CLAUDE_CONFIG_DIR/skills, or ~/.claude/skills).
.PARAMETER Force
    Replace skill folders this script did not install.
.PARAMETER DryRun
    Show what would happen without changing anything.
.PARAMETER Uninstall
    Remove every skill this script installed.

.EXAMPLE
    ./install-skills.ps1
.EXAMPLE
    ./install-skills.ps1 -Copy -DryRun
.EXAMPLE
    ./install-skills.ps1 -Uninstall
#>
[CmdletBinding()]
param(
    [switch]$Copy,
    [string]$Target,
    [switch]$Force,
    [switch]$DryRun,
    [switch]$Uninstall
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$Marker = '.installed-by-skills-repo'
$MattManifest = 'mattpocock-skills/.claude-plugin/plugin.json'
$PstackSkills = 'pstack/harness/pstack/claude-code/skills'
$DepsFile = 'skill-dependencies.txt'

$OnWindows = $env:OS -eq 'Windows_NT'
$Mode = if ($Copy) { 'copy' } else { 'link' }
$RepoRoot = (Resolve-Path -LiteralPath $PSScriptRoot).Path.TrimEnd('\', '/')

if (-not $Target) {
    $configDir = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $HOME '.claude' }
    $Target = Join-Path $configDir 'skills'
}

function Join-Repo([string]$Rel) { Join-Path $RepoRoot ($Rel -replace '/', [IO.Path]::DirectorySeparatorChar) }

function Invoke-Step([string]$Description, [scriptblock]$Action) {
    if ($DryRun) { Write-Host "  [dry run] $Description" } else { & $Action }
}

function Test-IsLink([string]$Path) {
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    $null -ne $item -and [bool]($item.Attributes -band [IO.FileAttributes]::ReparsePoint)
}

# True when $Path is something this script installed: a link into this repo, or a copy with the marker.
function Test-OwnedByUs([string]$Path) {
    if (Test-IsLink $Path) {
        $linkTarget = @((Get-Item -LiteralPath $Path -Force).Target)[0]
        if (-not $linkTarget) { return $false }
        $full = [IO.Path]::GetFullPath($linkTarget).TrimEnd('\', '/')
        $cmp = if ($OnWindows) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal }
        return $full.Equals($RepoRoot, $cmp) -or
            $full.StartsWith($RepoRoot + [IO.Path]::DirectorySeparatorChar, $cmp)
    }
    Test-Path -LiteralPath (Join-Path $Path $Marker)
}

# Removes an installed skill. A link is removed with a non-recursive delete, which leaves its target alone.
function Remove-Skill([string]$Path) {
    if (Test-IsLink $Path) {
        Invoke-Step "remove link $Path" { [IO.Directory]::Delete($Path, $false) }
    } else {
        Invoke-Step "remove $Path" { Remove-Item -LiteralPath $Path -Recurse -Force }
    }
}

function Get-TargetEntries {
    if (Test-Path -LiteralPath $Target) { @(Get-ChildItem -LiteralPath $Target -Force | Where-Object { $_.PSIsContainer }) } else { @() }
}

# ---------------------------------------------------------------- uninstall
if ($Uninstall) {
    $removed = 0
    foreach ($entry in Get-TargetEntries) {
        if (Test-OwnedByUs $entry.FullName) { Remove-Skill $entry.FullName; $removed++ }
    }
    Write-Host "Removed $removed skill(s) from $Target"
    return
}

# ---------------------------------------------------------------- discover
$keys = New-Object 'System.Collections.Generic.List[string]'
foreach ($f in Get-ChildItem -LiteralPath $RepoRoot -Recurse -File -Filter 'SKILL.md' -Force -ErrorAction SilentlyContinue) {
    $rel = $f.DirectoryName.Substring($RepoRoot.Length).TrimStart('\', '/') -replace '\\', '/'
    if ($rel -match '(^|/)(\.git|node_modules)(/|$)') { continue }
    $p = if ($rel.StartsWith('mattpocock-skills/')) { 0 } elseif ($rel.StartsWith("$PstackSkills/")) { 1 } else { 2 }
    $keys.Add("$p`t$rel")
}
if ($keys.Count -eq 0) {
    Write-Error 'No skills found. If the submodules are empty, run: git submodule update --init'
}
$keys.Sort([StringComparer]::Ordinal)

# The one folder that provides each name.
$winners = @{}
foreach ($k in $keys) {
    $rel = $k.Split("`t")[1]
    $name = $rel.Split('/')[-1]
    if (-not $winners.ContainsKey($name)) { $winners[$name] = $rel }
}

# Top-level skill folders, in priority order.
$top = New-Object 'System.Collections.Generic.List[string]'
$mattPath = Join-Repo $MattManifest
if (Test-Path -LiteralPath $mattPath) {
    foreach ($s in (Get-Content -LiteralPath $mattPath -Raw | ConvertFrom-Json).skills) {
        $top.Add('mattpocock-skills/' + ($s -replace '^\./', ''))
    }
} else {
    Write-Warning "$MattManifest not found. Is the mattpocock-skills submodule checked out?"
}
$pstackPath = Join-Repo $PstackSkills
if (Test-Path -LiteralPath $pstackPath) {
    foreach ($d in Get-ChildItem -LiteralPath $pstackPath -Directory | Sort-Object Name) {
        if (Test-Path -LiteralPath (Join-Path $d.FullName 'SKILL.md')) { $top.Add("$PstackSkills/$($d.Name)") }
    }
} else {
    Write-Warning "$PstackSkills not found. Is the pstack submodule checked out?"
}

# ---------------------------------------------------------------- select
$selected = New-Object 'System.Collections.Specialized.OrderedDictionary'
$shadowed = @()

foreach ($rel in $top) {
    if (-not (Test-Path -LiteralPath (Join-Path (Join-Repo $rel) 'SKILL.md'))) { Write-Warning "listed skill not found: $rel"; continue }
    $name = $rel.Split('/')[-1]
    $winner = $winners[$name]
    if ($winner -ne $rel) { $shadowed += "  ${name}: using $winner instead of $rel" }
    if (-not $selected.Contains($name)) { $selected[$name] = [pscustomobject]@{ Rel = $winner; Reason = 'top-level' } }
}

# Dependencies listed in skill-dependencies.txt: a skill name or a repo-relative path per line.
$depsPath = Join-Repo $DepsFile
if (Test-Path -LiteralPath $depsPath) {
    foreach ($line in Get-Content -LiteralPath $depsPath) {
        $entry = ($line -replace '#.*$', '').Trim()
        if (-not $entry) { continue }
        if ($entry.Contains('/')) {
            $rel = ($entry -replace '/SKILL\.md$', '').TrimEnd('/')
            if (-not (Test-Path -LiteralPath (Join-Path (Join-Repo $rel) 'SKILL.md'))) { Write-Warning "${DepsFile}: no skill at $rel"; continue }
            $name = $rel.Split('/')[-1]
        } else {
            $name = $entry
            if (-not $winners.ContainsKey($name)) { Write-Warning "${DepsFile}: no skill named $name"; continue }
            $rel = $winners[$name]
        }
        if (-not $selected.Contains($name)) { $selected[$name] = [pscustomobject]@{ Rel = $rel; Reason = 'dependency' } }
    }
}

# ---------------------------------------------------------------- install
if (-not (Test-Path -LiteralPath $Target)) {
    Invoke-Step "create $Target" { New-Item -ItemType Directory -Path $Target -Force | Out-Null }
}

$installed = 0
$blocked = @()
foreach ($name in @($selected.Keys)) {
    $skill = $selected[$name]
    $src = Join-Repo $skill.Rel
    $dest = Join-Path $Target $name

    if ((Test-Path -LiteralPath $dest) -or (Test-IsLink $dest)) {
        if (-not (Test-OwnedByUs $dest) -and -not $Force) { $blocked += "  $name"; continue }
        Remove-Skill $dest
    }

    if ($Copy) {
        Invoke-Step "copy $src -> $dest" {
            Copy-Item -LiteralPath $src -Destination $dest -Recurse -Force
            [IO.File]::WriteAllText((Join-Path $dest $Marker), "source: $($skill.Rel)`n")
        }
    } else {
        $type = if ($OnWindows) { 'Junction' } else { 'SymbolicLink' }
        Invoke-Step "$($type.ToLower()) $dest -> $src" { New-Item -ItemType $type -Path $dest -Target $src | Out-Null }
    }
    $installed++
}

# Remove skills this script installed earlier that are no longer selected.
$pruned = 0
foreach ($entry in Get-TargetEntries) {
    if (-not $selected.Contains($entry.Name) -and (Test-OwnedByUs $entry.FullName)) {
        Remove-Skill $entry.FullName
        $pruned++
    }
}

# ---------------------------------------------------------------- report
$deps = @($selected.Keys | Where-Object { $selected[$_].Reason -eq 'dependency' })
$topCount = $selected.Count - $deps.Count
Write-Host ''
Write-Host "Installed $installed skill(s) into $Target by $Mode ($topCount top-level, $($deps.Count) dependencies)"
if ($deps.Count) {
    Write-Host ''
    Write-Host 'Dependencies:'
    foreach ($d in $deps) { Write-Host "  $d ($($selected[$d].Rel))" }
}
if ($shadowed) {
    Write-Host ''
    Write-Host 'Same-name skills resolved by priority:'
    $shadowed | ForEach-Object { Write-Host $_ }
}
if ($pruned) { Write-Host ''; Write-Host "Removed $pruned skill(s) that are no longer selected" }
if ($blocked) {
    Write-Host ''
    Write-Host 'Not installed, because a folder this script did not create is already there (use -Force to replace):'
    $blocked | ForEach-Object { Write-Host $_ }
}
Write-Host ''
Write-Host 'Start a new Claude Code session to pick up the changes.'
