# The dev tools add-ons' master copy (this folder) and the projects that use them.
#   .\dev_tools.ps1 status <project> [addon]   which files differ, and which side is newer
#   .\dev_tools.ps1 push <project> [addon]     master -> project (and turns the add-on on in
#                                              project.godot if it isn't: close that project
#                                              in the Godot editor first)
#   .\dev_tools.ps1 pull <project> [addon]     project -> master (after fixing it in a project)
# Without [addon]: every add-on in the table below. With it: only that one, so a
# pull doesn't sweep in another add-on's unfinished edits.
param(
	[Parameter(Mandatory = $true)][ValidateSet("status", "push", "pull")][string]$Command,
	[Parameter(Mandatory = $true)][string]$Project,
	[string]$Addon = ""
)
$ErrorActionPreference = "Stop"
$master = Join-Path $PSScriptRoot "addons"
# name -> its autoloads (name, script; none for an editor-only add-on) and the
# add-ons it needs. A one-autoload list needs the leading comma: @(,@(...)).
$addons = [ordered]@{
	"dev_state"  = @{ autoloads = @(,@("DevState", "res://addons/dev_state/dev_state.gd")); needs = @() }
	"dev_tools"  = @{ autoloads = @(,@("DevTools", "res://addons/dev_tools/dev_tools.gd")); needs = @() }
	"cinema"     = @{ autoloads = @(,@("Cinema", "res://addons/cinema/cinema.gd")); needs = @() }
	"photo_mode" = @{ autoloads = @(,@("PhotoMode", "res://addons/photo_mode/photo_mode.gd")); needs = @() }
	"bug_report" = @{ autoloads = @(,@("BugReport", "res://addons/bug_report/bug_report.gd")); needs = @("dev_state") }
	"play_here"  = @{ autoloads = @(); needs = @("dev_state") } # editor-only
	"hand_tests" = @{ autoloads = @(,@("HandTests", "res://addons/hand_tests/hand_tests.gd")); needs = @("dev_state") }
	"test_runner" = @{ autoloads = @(); needs = @() } # editor-only
	"frame_budget" = @{ autoloads = @(,@("BudgetOverlay", "res://addons/frame_budget/frame_budget.gd")); needs = @() } # markers: the static class FrameBudget
	"asset_audit" = @{ autoloads = @(); needs = @() } # editor-only
	"planet_place" = @{ autoloads = @(); needs = @() } # editor-only
	"input_replay" = @{ autoloads = @(,@("InputReplay", "res://addons/input_replay/input_replay.gd")); needs = @("dev_state") }
}
if ($Addon -ne "" -and -not $addons.Contains($Addon)) {
	throw "No add-on '$Addon' in the table (have: $($addons.Keys -join ', '))"
}
$names = if ($Addon -ne "") { @($Addon) } else { @($addons.Keys) }
$Project = (Resolve-Path $Project).Path
if (-not (Test-Path (Join-Path $Project "project.godot"))) { throw "$Project has no project.godot" }

function Get-Files([string]$root) {
	$h = @{}
	if (Test-Path $root) {
		Get-ChildItem $root -Recurse -File | Where-Object { $_.Extension -ne ".import" } | ForEach-Object {
			$h[$_.FullName.Substring($root.Length).TrimStart('\')] = $_
		}
	}
	return $h
}

if ($Command -eq "push") {
	# An add-on that needs another: that one must be in the project or pushed now.
	foreach ($name in $names) {
		if (-not (Test-Path (Join-Path $master $name))) { continue }
		foreach ($need in $addons[$name].needs) {
			if (-not ($names -contains $need) -and -not (Test-Path (Join-Path (Join-Path $Project "addons") $need))) {
				throw "$name needs the $need add-on: push it too (.\dev_tools.ps1 push <project> $need)"
			}
		}
	}
}

foreach ($name in $names) {
	$item = [pscustomobject]@{ Name = $name; FullName = (Join-Path $master $name) }
	$src = $item.FullName
	$dst = Join-Path (Join-Path $Project "addons") $item.Name
	if ($Command -ne "pull" -and -not (Test-Path $src)) {
		if ($Command -eq "status") { "${name}: not in the master yet (pull it from a project)" }
		continue
	}
	if ($Command -eq "status") {
		$a = Get-Files $src; $b = Get-Files $dst
		$same = 0
		foreach ($k in ($a.Keys + $b.Keys | Sort-Object -Unique)) {
			if (-not $b.ContainsKey($k)) { "  only in master:  $($item.Name)\$k" }
			elseif (-not $a.ContainsKey($k)) { "  only in project: $($item.Name)\$k" }
			elseif ((Get-FileHash $a[$k].FullName).Hash -ne (Get-FileHash $b[$k].FullName).Hash) {
				$newer = if ($a[$k].LastWriteTime -gt $b[$k].LastWriteTime) { "master newer" } else { "project newer" }
				"  differs ($newer): $($item.Name)\$k"
			} else { $same++ }
		}
		"$($item.Name): $same files the same"
	} elseif ($Command -eq "push") {
		robocopy $src $dst /MIR /XF *.import /XD build /NJH /NJS /NDL /NP | Out-Null
		if ($LASTEXITCODE -ge 8) { throw "robocopy failed ($LASTEXITCODE)" }
		"pushed $($item.Name) -> $dst"
	} else {
		if (-not (Test-Path $dst)) { "  $($item.Name): not in that project"; continue }
		robocopy $dst $src /MIR /XF *.import /XD build /NJH /NJS /NDL /NP | Out-Null
		if ($LASTEXITCODE -ge 8) { throw "robocopy failed ($LASTEXITCODE)" }
		"pulled $($item.Name) <- $dst"
	}
}

if ($Command -eq "push") {
	# Turn each add-on on: its autoload and the plugin entry.
	$pg = Join-Path $Project "project.godot"
	$text = [IO.File]::ReadAllText($pg)
	$changed = @()
	foreach ($name in $names) {
		if (-not (Test-Path (Join-Path $master $name))) { continue }
		foreach ($pair in $addons[$name].autoloads) {
			$al = $pair[0]; $script = $pair[1]
			$line = "$al=`"*$script`""
			if (-not $text.Contains($line)) {
				if ($text -match '(?m)^\[autoload\]\r?\n') {
					$text = $text -replace '(?m)^\[autoload\]\r?\n\r?\n?', "[autoload]`n`n$line`n"
				} else { $text = $text.TrimEnd() + "`n`n[autoload]`n`n$line`n" }
				$changed += $name
			}
		}
		$cfg = "res://addons/$name/plugin.cfg"
		if (-not $text.Contains($cfg)) {
			if ($text -match '(?m)^enabled=PackedStringArray\((.*)\)') {
				$inner = $Matches[1]
				$new = if ($inner.Trim() -eq "") { "`"$cfg`"" } else { "$inner, `"$cfg`"" }
				$text = $text -replace '(?m)^enabled=PackedStringArray\(.*\)', "enabled=PackedStringArray($new)"
			} else { $text = $text.TrimEnd() + "`n`n[editor_plugins]`n`nenabled=PackedStringArray(`"$cfg`")`n" }
			$changed += $name
		}
	}
	if ($changed.Count -gt 0) {
		[IO.File]::WriteAllText($pg, $text)
		"turned on in project.godot: $(($changed | Sort-Object -Unique) -join ', ') (reopen the project in the editor if it was open)"
	}
}
