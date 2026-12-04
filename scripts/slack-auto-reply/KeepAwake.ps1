<#
.SYNOPSIS
  Keeps this PC from going to sleep while the Slack auto-reply or a Claude session has work in progress, and lets Windows
  sleep as usual once everything has been quiet for a while (UD-33595, Prompt 15 of the prompts file).

.DESCRIPTION
  Why: when Windows sleeps (Modern Standby on this laptop) every user process is frozen: the auto-reply cycle, a running
  `claude` job, a VS Code Claude session and its Remote Control link all stop until the PC wakes. Display-off alone stops nothing.
  This script is one small hidden process (started by Invoke-SlackAutoReply.ps1 each cycle if it is not running). Every poll
  (30 s) it asks "is there work?" and holds a Windows power request (SetThreadExecutionState) in three phases:
    WORKING  work in progress: PC held awake; the screen follows the Windows screen-off setting (Prompt 17; keepawake_display_while_working true keeps it on)
    GRACE    quiet for up to keepawake_grace_minutes (60): PC awake, the screen may turn off, everything stays live
    idle     released: the normal Windows power plan applies, so Windows sleep (which stops everything) happens by his own setting

  Work means any of: a job of the auto-reply queued/running, a live DM conversation, a runner cycle in progress, a Claude
  process (VS Code session, CLI, job) or one of its children that used CPU in the last `keepawake_hold_minutes`.
  Safety limits: it never holds longer than `keepawake_max_hours` in one stretch, and not when on battery below
  `keepawake_min_battery` percent. Closing the lid, the power button and "Sleep" from the Start menu are not blocked.

.PARAMETER Probe   One decision, printed as JSON, nothing held (two CPU samples a few seconds apart).
.PARAMETER Status  Show what the running holder is doing now.
.PARAMETER Stop    Stop the running holder (the runner starts a new one on its next cycle unless keepawake_enabled is false).
Test hook: SLACK_AR_KA_FAKE = JSON {jobs, convos, runner, claude_active, onbattery, pct} replaces the live readings.
#>
[CmdletBinding()]
param([switch]$Probe, [switch]$Status, [switch]$Stop, [string]$Store = (Join-Path $env:USERPROFILE '.claude\slack-auto-reply'))
$ErrorActionPreference = 'Continue'
$statusFile = Join-Path $Store 'keepawake.json'; $pidFile = Join-Path $Store 'keepawake.pid'

function Read-Json($p) { try { if (Test-Path $p) { return (Get-Content $p -Raw -ErrorAction Stop | ConvertFrom-Json) } } catch { }; $null }
function Cfg($name, $default) { $c = Read-Json (Join-Path $Store 'config.json'); if ($c -and $null -ne $c.$name) { return $c.$name }; $default }
function Alive($procId) { $procId -gt 0 -and [bool](Get-Process -Id $procId -ErrorAction SilentlyContinue) }
function KLog($m) { try { New-Item -ItemType Directory -Force (Join-Path $Store 'logs') | Out-Null; ("[{0}] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) | Out-File (Join-Path $Store ("logs\keepawake_{0}.log" -f (Get-Date -Format 'yyyy-MM-dd'))) -Append -Encoding utf8 } catch { } }

if ($Status) {
  $s = Read-Json $statusFile
  if (-not $s -or -not (Alive ([int]$s.pid))) { Write-Host 'keep-awake: not running (the runner starts it on its next cycle)'; exit 0 }
  $why = if ($s.reasons) { 'because: ' + ($s.reasons -join ', ') } elseif ($s.phase -eq 'grace') { 'quiet now, in the grace time (PC awake, screen may turn off)' } else { 'nothing in progress, normal sleep rules apply' }
  Write-Host ("keep-awake: running (pid {0}) | holding the PC awake: {1} | phase: {2} | {3} | since {4} | updated {5}" -f $s.pid, $s.holding, $s.phase, $why, $s.since, $s.updated)
  exit 0
}
if ($Stop) {
  $p = 0; if (Test-Path $pidFile) { $p = [int]((Get-Content $pidFile -ErrorAction SilentlyContinue | Select-Object -First 1) -as [int]) }
  if (Alive $p) { Stop-Process -Id $p -Force; Remove-Item $pidFile, $statusFile -ErrorAction SilentlyContinue; Write-Host "stopped keep-awake (pid $p)" } else { Write-Host 'keep-awake was not running' }
  exit 0
}

# --- readings -----------------------------------------------------------------------------------
# CPU seconds used by every claude.exe process and all its descendants (MCP servers, builds, PowerShell tools).
function Get-ClaudeCpu {
  try {
    $all = @(Get-CimInstance Win32_Process -ErrorAction Stop | Select-Object ProcessId, ParentProcessId, Name)
    $ids = [System.Collections.Generic.HashSet[int]]::new()
    foreach ($r in @($all | Where-Object { $_.Name -ieq 'claude.exe' })) { [void]$ids.Add([int]$r.ProcessId) }
    for ($i = 0; $i -lt 6; $i++) { $n = 0; foreach ($p in $all) { if (-not $ids.Contains([int]$p.ProcessId) -and $ids.Contains([int]$p.ParentProcessId)) { [void]$ids.Add([int]$p.ProcessId); $n++ } }; if (-not $n) { break } }
    $sum = 0.0
    foreach ($id in $ids) { $pr = Get-Process -Id $id -ErrorAction SilentlyContinue; if ($pr) { try { $sum += $pr.TotalProcessorTime.TotalSeconds } catch { } } }
    return @{ cpu = $sum; count = $ids.Count }
  } catch { return @{ cpu = 0.0; count = 0 } }
}
function Get-Battery {
  try { $b = Get-CimInstance Win32_Battery -ErrorAction Stop | Select-Object -First 1; if ($b) { return @{ onbattery = ([int]$b.BatteryStatus -eq 1); pct = [int]$b.EstimatedChargeRemaining } } } catch { }
  @{ onbattery = $false; pct = 100 }
}
$script:lastCpu = $null; $script:lastCpuAt = $null; $script:lastClaudeActive = [datetime]::MinValue
# The reasons the PC should stay awake right now (empty = nothing in progress).
function Get-Reasons {
  $fake = $null; if ($env:SLACK_AR_KA_FAKE) { try { $fake = $env:SLACK_AR_KA_FAKE | ConvertFrom-Json } catch { } }
  $reasons = @(); $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
  $jobs = 0; $convos = 0; $runner = $false
  if ($fake) { $jobs = [int]$fake.jobs; $convos = [int]$fake.convos; $runner = [bool]$fake.runner }
  else {
    $st = Read-Json (Join-Path $Store 'state.json')
    if ($st) {
      if ($st.jobs) { $jobs = @($st.jobs.PSObject.Properties.Value | Where-Object { $_.status -in 'queued', 'running' }).Count }
      if ($st.convos) { $convos = @($st.convos.PSObject.Properties.Value | Where-Object { ($now - [long]$_.at) -lt 60 * [int](Cfg 'convo_active_minutes' 10) }).Count }
    }
    $lp = 0; $lf = Join-Path $Store 'run.lock'; if (Test-Path $lf) { $lp = [int]((Get-Content $lf -ErrorAction SilentlyContinue | Select-Object -First 1) -as [int]) }
    $runner = Alive $lp
  }
  if ($jobs) { $reasons += "$jobs auto-reply job(s) queued or running" }
  if ($convos) { $reasons += "$convos live DM conversation(s)" }
  if ($runner) { $reasons += 'auto-reply cycle in progress' }
  # Claude activity: CPU used since the last poll, remembered for keepawake_hold_minutes (a model call or a build that is quiet for a
  # minute is still "working").
  $active = $false
  if ($fake -and $null -ne $fake.claude_active) { $active = [bool]$fake.claude_active }
  else {
    $c = Get-ClaudeCpu; $t = Get-Date
    if ($null -ne $script:lastCpu) {
      $secs = [Math]::Max(1.0, ($t - $script:lastCpuAt).TotalSeconds)
      $rate = ($c.cpu - $script:lastCpu) / $secs      # CPU-seconds per second (1.0 = one core fully used)
      # measured: 3 idle VS Code claude.exe sessions use about 0.04 CPU-s/s together
      if ($rate -ge [double](Cfg 'keepawake_cpu_rate' 0.08)) { $script:lastClaudeActive = $t }
    }
    $script:lastCpu = $c.cpu; $script:lastCpuAt = $t
    $active = (($t - $script:lastClaudeActive).TotalMinutes -lt [double](Cfg 'keepawake_hold_minutes' 10))
  }
  if ($active) { $reasons += "a Claude session or job was working in the last $(Cfg 'keepawake_hold_minutes' 10) min" }
  $reasons
}
function Get-BatteryBlock {
  $b = if ($env:SLACK_AR_KA_FAKE -and ($env:SLACK_AR_KA_FAKE | ConvertFrom-Json).pct) { $f = $env:SLACK_AR_KA_FAKE | ConvertFrom-Json; @{ onbattery = [bool]$f.onbattery; pct = [int]$f.pct } } else { Get-Battery }
  if ($b.onbattery -and $b.pct -lt [int](Cfg 'keepawake_min_battery' 20)) { return "on battery at $($b.pct)% (below $(Cfg 'keepawake_min_battery' 20)%)" }
  $null
}

if ($Probe) {
  [void](Get-Reasons); Start-Sleep -Seconds 6
  $r = @(Get-Reasons); $bb = Get-BatteryBlock
  [pscustomobject]@{ hold = ($r.Count -gt 0 -and -not $bb); reasons = $r; blocked_by = $bb } | ConvertTo-Json -Compress
  exit 0
}

# --- holder -------------------------------------------------------------------------------------
$old = 0; if (Test-Path $pidFile) { $old = [int]((Get-Content $pidFile -ErrorAction SilentlyContinue | Select-Object -First 1) -as [int]) }
if ($old -gt 0 -and $old -ne $PID -and (Alive $old)) { exit 0 }     # one holder only
Set-Content $pidFile $PID
if (-not ('Ar.Power' -as [type])) { Add-Type -Namespace Ar -Name Power -MemberDefinition '[DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint f);' }
$ES_CONTINUOUS = [uint32]2147483648; $ES_SYSTEM = [uint32]1; $ES_DISPLAY = [uint32]2
$holding = $false; $since = $null; $capped = $false; $lastWork = [datetime]::MinValue; $phase = 'idle'
KLog "keep-awake started (pid $PID)"
try {
  while ($true) {
    if (-not [bool](Cfg 'keepawake_enabled' $true)) { KLog 'keepawake_enabled is false: exiting'; break }
    if (-not (Test-Path $Store)) { break }
    $reasons = @(Get-Reasons); $block = Get-BatteryBlock
    # Phases (Krishna, Prompt 16): WORKING = PC awake and the screen kept on (display request) -> GRACE = PC awake, screen may turn off,
    # for keepawake_grace_minutes (60) after the last work -> then released, and the Windows sleep setting applies (sleep stops everything).
    if ($reasons.Count) { $lastWork = Get-Date }
    $inGrace = (-not $reasons.Count) -and (((Get-Date) - $lastWork).TotalMinutes -lt [double](Cfg 'keepawake_grace_minutes' 60))
    $want = ($reasons.Count -gt 0 -or $inGrace) -and -not $block
    if ($holding -and $since -and ((Get-Date) - $since).TotalHours -ge [double](Cfg 'keepawake_max_hours' 4) + [double](Cfg 'keepawake_grace_minutes' 60) / 60) { $want = $false; $capped = $true; $block = "held for the safety limit in a row" }
    if (-not $reasons.Count -and -not $inGrace) { $capped = $false }
    if ($capped) { $want = $false; $block = 'safety limit reached, waiting for a quiet moment' }
    $phase = if (-not $want) { 'idle' } elseif ($reasons.Count) { 'working' } else { 'grace' }
    $wantDisplay = ($phase -eq 'working' -and [bool](Cfg 'keepawake_display_while_working' $false)) -or [bool](Cfg 'keepawake_display' $false)
    $flags = $ES_CONTINUOUS -bor $ES_SYSTEM; if ($wantDisplay) { $flags = $flags -bor $ES_DISPLAY }
    if ($want -and -not $holding) {
      $prev = [Ar.Power]::SetThreadExecutionState($flags)
      if ($prev -eq 0) { KLog 'SetThreadExecutionState failed; will retry' } else { $holding = $true; $since = Get-Date; KLog ("holding the PC awake ($phase, screen " + $(if ($wantDisplay) { 'kept on' } else { 'may turn off' }) + "): " + ($reasons -join '; ')) }
    }
    elseif (-not $want -and $holding) {
      [void][Ar.Power]::SetThreadExecutionState($ES_CONTINUOUS)
      $holding = $false; $since = $null
      KLog ("released, normal sleep rules apply again" + $(if ($block) { " ($block)" } else { ' (quiet for the grace time)' }))
    }
    elseif ($want -and $holding) {
      if ($phase -ne $script:lastPhase) { KLog "phase: $phase (screen $(if ($wantDisplay) { 'kept on' } else { 'may turn off' }))" }
      [void][Ar.Power]::SetThreadExecutionState($flags)
    }
    $script:lastPhase = $phase
    [pscustomobject]@{ pid = $PID; holding = $holding; phase = $phase; reasons = $reasons; blocked_by = $block; since = $(if ($since) { $since.ToString('s') } else { $null }); updated = (Get-Date).ToString('s') } | ConvertTo-Json -Compress | Set-Content $statusFile -Encoding utf8
    Start-Sleep -Seconds ([int](Cfg 'keepawake_poll_seconds' 30))
  }
}
finally {
  [void][Ar.Power]::SetThreadExecutionState($ES_CONTINUOUS)
  Remove-Item $pidFile, $statusFile -ErrorAction SilentlyContinue
  KLog 'keep-awake stopped'
}
