<#
.SYNOPSIS
  Sets up the Slack auto-reply runner on Krishna's VM (192.168.0.141) so replies keep going while the laptop sleeps
  (UD-33595, Prompt 17 of the prompts file). Run from the laptop; it talks to the VM over WinRM with RDP_UN / RDP_PWD.
  No secret value is ever printed.

.DESCRIPTION
  -Step Check     read-only: what the VM has and what is missing (default)
  -Step Install   PowerShell 7, the Claude CLI, "never sleep" power settings on the VM
  -Step Deploy    copy the runner and Krishna's private rules, set SLACK_BOT_TOKEN / SLACK_USER_TOKEN as VM user variables,
                  write the VM config, register the "Slack Auto-Reply (VM)" task. The VM runner STANDS BY while the laptop runner is
                  alive (its heartbeat in AR-STATE is fresh), so nothing is sent twice.
  -Step Workspace git, the same C:\WG-Agentic folders and repo clones as the laptop, KrishnaAiGen plugins, Claude settings and the env vars the jobs need;
                  the VM task then runs the runner from the KrishnaAiGen clone and PR-review / wd-context / fix jobs are on
  -Step Cutover   stop the laptop task, copy state.json to the VM and let the VM take over (laptop stays configured, only disabled)
  -Step Rollback  disable the VM task, enable the laptop task again

  One thing only Krishna can do: log the Claude CLI in on the VM once (RDP, run `claude`, sign in, or `claude setup-token`).
  Check shows "claude login: NOT done" until then, and the VM runner answers nothing that needs the reasoner.
#>
param(
  [ValidateSet('Check', 'Install', 'Deploy', 'Workspace', 'Cutover', 'Rollback')] [string]$Step = 'Check',
  [string]$VmIp = '192.168.0.141'
)
$ErrorActionPreference = 'Stop'
$un = [Environment]::GetEnvironmentVariable('RDP_UN', 'User'); $pw = [Environment]::GetEnvironmentVariable('RDP_PWD', 'User')
if (-not $un -or -not $pw) { throw 'RDP_UN / RDP_PWD are not set' }
$cred = New-Object PSCredential($un, (ConvertTo-SecureString $pw -AsPlainText -Force))
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)               # KrishnaAiGen repo root
$local = Join-Path $env:USERPROFILE '.claude\slack-auto-reply'
$vmRoot = 'C:\KrishnaAiGen'; $vmStoreRel = '.claude\slack-auto-reply'
$s = New-PSSession -ComputerName $VmIp -Credential $cred

function On-Vm([scriptblock]$sb, $args2 = @()) { Invoke-Command -Session $s -ScriptBlock $sb -ArgumentList $args2 }

switch ($Step) {
  'Check' {
    On-Vm {
      $claude = "$env:USERPROFILE\.local\bin\claude.exe"
      [pscustomobject]@{
        host = $env:COMPUTERNAME; user = $env:USERNAME; ramGB = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB, 1)
        pwsh7 = (Test-Path 'C:\Program Files\PowerShell\7\pwsh.exe'); claudeCli = (Test-Path $claude)
        claudeLogin = $(if (Test-Path $claude) { ((& $claude auth status 2>&1 | Out-String) -match '(?i)logged in|email') } else { $false })
        slackBot = [bool][Environment]::GetEnvironmentVariable('SLACK_BOT_TOKEN', 'User'); slackUser = [bool][Environment]::GetEnvironmentVariable('SLACK_USER_TOKEN', 'User')
        runnerFiles = (Test-Path 'C:\KrishnaAiGen\scripts\slack-auto-reply\Invoke-SlackAutoReply.ps1')
        task = [bool](Get-ScheduledTask -TaskName 'Slack Auto-Reply (VM)' -ErrorAction SilentlyContinue)
        standbyAcMinutes = [int](([regex]::Match((powercfg /query SCHEME_CURRENT SUB_SLEEP STANDBYIDLE | Out-String), 'Current AC Power Setting Index: 0x([0-9a-f]+)').Groups[1].Value | ForEach-Object { [Convert]::ToInt32($_, 16) }) / 60)
      } | Format-List | Out-String
    }
  }
  'Install' {
    On-Vm {
      $ProgressPreference = 'SilentlyContinue'
      $d = "$env:TEMP\ar-setup"; New-Item -ItemType Directory -Force $d | Out-Null
      if (-not (Test-Path 'C:\Program Files\PowerShell\7\pwsh.exe')) {
        Invoke-WebRequest 'https://github.com/PowerShell/PowerShell/releases/download/v7.4.6/PowerShell-7.4.6-win-x64.msi' -OutFile "$d\pwsh.msi" -UseBasicParsing
        $p = Start-Process msiexec.exe -ArgumentList "/i `"$d\pwsh.msi`" /qn /norestart ADD_PATH=1 ENABLE_MU=0 USE_MU=0" -Wait -PassThru
        "PowerShell 7 installed (msi exit $($p.ExitCode))"
      } else { 'PowerShell 7 already there' }
      if (-not (Test-Path "$env:USERPROFILE\.local\bin\claude.exe")) {
        Invoke-RestMethod https://claude.ai/install.ps1 | Invoke-Expression
        'Claude CLI installed'
      } else { 'Claude CLI already there' }
      # the VM must never sleep or hibernate: it is the always-on host
      powercfg /change standby-timeout-ac 0; powercfg /change standby-timeout-dc 0; powercfg /change hibernate-timeout-ac 0; powercfg /hibernate off
      'VM power: never sleeps'
    }
  }
  'Deploy' {
    foreach ($t in 'SLACK_BOT_TOKEN', 'SLACK_USER_TOKEN') { if (-not [Environment]::GetEnvironmentVariable($t, 'User')) { throw "$t is not set on this PC" } }
    $tok = @{ bot = [Environment]::GetEnvironmentVariable('SLACK_BOT_TOKEN', 'User'); user = [Environment]::GetEnvironmentVariable('SLACK_USER_TOKEN', 'User')
              jemail = [Environment]::GetEnvironmentVariable('JIRA_EMAIL', 'User'); jtok = [Environment]::GetEnvironmentVariable('JIRA_API_TOKEN', 'User') }
    On-Vm { param($r) New-Item -ItemType Directory -Force "$r\scripts", "$r\plugins\krishna-core\skills", "$env:USERPROFILE\.claude\slack-auto-reply" | Out-Null } @($vmRoot)
    foreach ($pair in @(@('scripts\slack-auto-reply', 'scripts'), @('plugins\krishna-core\skills\slack-auto-reply', 'plugins\krishna-core\skills'))) {
      On-Vm { param($d) if (Test-Path $d) { Remove-Item $d -Recurse -Force } } @("$vmRoot\$($pair[0])")
      Copy-Item -Path (Join-Path $root $pair[0]) -Destination "$vmRoot\$($pair[1])" -ToSession $s -Recurse -Force
    }
    foreach ($f in 'persona.md', 'exceptions.md', 'feedback.md') { if (Test-Path "$local\$f") { Copy-Item "$local\$f" -Destination "C:\Users\$($cred.UserName.Split('\')[-1])\$vmStoreRel\$f" -ToSession $s -Force } }
    # VM config: the laptop's, minus everything that needs the laptop's repos and tools
    $cfg = Get-Content "$local\config.json" -Raw | ConvertFrom-Json
    $cfg.PSObject.Properties.Remove('wd_context_dir'); $cfg.PSObject.Properties.Remove('unify_repo')
    foreach ($k in 'auto_jobs_enabled', 'analysis_enabled', 'research_enabled', 'research_connectors', 'keepawake_enabled') { $cfg | Add-Member -NotePropertyName $k -NotePropertyValue $false -Force }
    $cfg | Add-Member -NotePropertyName ignore_before_ts -NotePropertyValue ([double]((Get-Date).ToUniversalTime() - [datetime]'1970-01-01').TotalSeconds) -Force
    On-Vm {
      param($json, $t)
      $store = "$env:USERPROFILE\.claude\slack-auto-reply"
      $c = $json | ConvertFrom-Json; $c | Add-Member -NotePropertyName claude_path -NotePropertyValue "$env:USERPROFILE\.local\bin\claude.exe" -Force
      $c | ConvertTo-Json -Depth 6 | Set-Content "$store\config.json" -Encoding UTF8
      [Environment]::SetEnvironmentVariable('SLACK_BOT_TOKEN', $t.bot, 'User'); [Environment]::SetEnvironmentVariable('SLACK_USER_TOKEN', $t.user, 'User')
      if ($t.jemail) { [Environment]::SetEnvironmentVariable('JIRA_EMAIL', $t.jemail, 'User') }
      if ($t.jtok) { [Environment]::SetEnvironmentVariable('JIRA_API_TOKEN', $t.jtok, 'User') }
      $pwsh = 'C:\Program Files\PowerShell\7\pwsh.exe'; $dir = 'C:\KrishnaAiGen\scripts\slack-auto-reply'
      $act = New-ScheduledTaskAction -Execute 'wscript.exe' -Argument "//B //Nologo `"$dir\Run-Hidden.vbs`" `"$pwsh`" -NoProfile -ExecutionPolicy Bypass -File `"$dir\Invoke-SlackAutoReply.ps1`" -Runner vm"
      $trg = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 2)
      $set = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Minutes 45) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
      Register-ScheduledTask -TaskName 'Slack Auto-Reply (VM)' -Action $act -Trigger $trg -Settings $set -User $env:USERNAME -Password $t.pw -RunLevel Limited -Force | Out-Null
      'VM files, config, tokens and task are in place (the VM runner stands by while the laptop runner is alive)'
    } @(($cfg | ConvertTo-Json -Depth 6), ($tok + @{ pw = $pw }))
  }
  'Workspace' {
    $names = 'BITBUCKET_PASSWORD', 'JIRA_API_TOKEN', 'JIRA_BASE_URL', 'JIRA_EMAIL', 'WD_CONTEXT_DIR', 'WD_CONTEXT_ME', 'WD_APP_REPO'
    $envs = @{}; foreach ($n in $names) { $v = [Environment]::GetEnvironmentVariable($n, 'User'); if ($v) { $envs[$n] = $v } }
    $repos = @{}
    foreach ($r in 'KrishnaAiGen', 'unify-enterprise', 'wd-context', 'cloud-integration-systems', 'wg-ai-workspace') {
      $repos[$r] = @{ url = (git -C "C:\WG-Agentic\$r" remote get-url origin); branch = $(if ($r -eq 'KrishnaAiGen') { 'Krishna_Dev' } else { '' }) }
    }
    $gitName = git config --global user.name; $gitMail = git config --global user.email
    On-Vm {
      param($repos, $envs, $gn, $gm)
      $ProgressPreference = 'SilentlyContinue'
      if (-not (Get-Command git -ErrorAction SilentlyContinue) -and -not (Test-Path 'C:\Program Files\Git\cmd\git.exe')) {
        Invoke-WebRequest 'https://github.com/git-for-windows/git/releases/download/v2.47.1.windows.1/Git-2.47.1-64-bit.exe' -OutFile "$env:TEMP\git.exe" -UseBasicParsing
        Start-Process "$env:TEMP\git.exe" -ArgumentList '/VERYSILENT /NORESTART /SUPPRESSMSGBOXES' -Wait
      }
      $git = 'C:\Program Files\Git\cmd\git.exe'
      & $git config --global user.name $gn; & $git config --global user.email $gm; & $git config --global core.longpaths true
      foreach ($k in $envs.Keys) { [Environment]::SetEnvironmentVariable($k, $envs[$k], 'User') }
      New-Item -ItemType Directory -Force 'C:\WG-Agentic' | Out-Null
      foreach ($r in $repos.Keys) {
        $d = "C:\WG-Agentic\$r"
        if (Test-Path "$d\.git") { $env:GIT_TERMINAL_PROMPT = '0'; & $git -C $d fetch --quiet 2>&1 | Out-Null; "$r : already cloned, fetched"; continue }
        $a = @('clone', '--quiet'); if ($repos[$r].branch) { $a += @('--branch', $repos[$r].branch) }
        $url = $repos[$r].url; if ($url -match 'bitbucket\.org/(.+)$') { $url = 'https://x-token-auth:' + $envs['BITBUCKET_PASSWORD'] + '@bitbucket.org/' + $Matches[1] }   # same token scheme as the bitbucket-unify-enterprise skill
        $env:GIT_TERMINAL_PROMPT = '0'
        $out = & $git @a $url $d 2>&1 | Out-String
        "$r : " + $(if (Test-Path "$d\.git") { 'cloned' } else { 'FAILED ' + ($out -replace '//[^@/\s]+@', '//***@') })
      }
    } @($repos, $envs, $gitName, $gitMail)
    # Claude side: settings, user CLAUDE.md, workspace CLAUDE.md, job settings files, plugins
    $cs = Get-Content "$env:USERPROFILE\.claude\settings.json" -Raw | ConvertFrom-Json
    $cs.PSObject.Properties.Remove('remoteControlAtStartup')
    On-Vm { param($json) $json | Set-Content "$env:USERPROFILE\.claude\settings.json" -Encoding UTF8 } @(($cs | ConvertTo-Json -Depth 20))
    $vmHome = "C:\Users\$($cred.UserName.Split('\')[-1])"
    Copy-Item "$env:USERPROFILE\.claude\CLAUDE.md" "$vmHome\.claude\CLAUDE.md" -ToSession $s -Force
    Copy-Item 'C:\WG-Agentic\CLAUDE.md' 'C:\WG-Agentic\CLAUDE.md' -ToSession $s -Force
    foreach ($f in 'agent-settings.json', 'agent-settings-tech.json', 'empty-mcp.json') { if (Test-Path "$local\$f") { Copy-Item "$local\$f" "$vmHome\$vmStoreRel\$f" -ToSession $s -Force } }
    On-Vm {
      $c = "$env:USERPROFILE\.local\bin\claude.exe"
      & $c plugin marketplace add 'C:\WG-Agentic\KrishnaAiGen' 2>&1 | Out-String
      & $c plugin install krishna-core@krishnaaigen 2>&1 | Out-String
      & $c plugin install wd-core@krishnaaigen 2>&1 | Out-String
    }
    # VM config: jobs on, repos at the same paths as the laptop; task runs the runner from the clone
    On-Vm {
      param($pw)
      $store = "$env:USERPROFILE\.claude\slack-auto-reply"
      $c = Get-Content "$store\config.json" -Raw | ConvertFrom-Json
      foreach ($k in 'auto_jobs_enabled', 'analysis_enabled', 'research_enabled', 'research_connectors') { $c | Add-Member -NotePropertyName $k -NotePropertyValue $true -Force }
      $c | Add-Member -NotePropertyName wd_context_dir -NotePropertyValue 'C:\WG-Agentic\wd-context' -Force
      $c | Add-Member -NotePropertyName unify_repo -NotePropertyValue 'C:\WG-Agentic\unify-enterprise' -Force
      $c | ConvertTo-Json -Depth 6 | Set-Content "$store\config.json" -Encoding UTF8
      $dir = 'C:\WG-Agentic\KrishnaAiGen\scripts\slack-auto-reply'; $pwsh = 'C:\Program Files\PowerShell\7\pwsh.exe'
      $t = Get-ScheduledTask -TaskName 'Slack Auto-Reply (VM)'
      $t.Actions[0].Arguments = "//B //Nologo `"$dir\Run-Hidden.vbs`" `"$pwsh`" -NoProfile -ExecutionPolicy Bypass -File `"$dir\Invoke-SlackAutoReply.ps1`" -Runner vm"
      Set-ScheduledTask -InputObject $t -User $env:USERNAME -Password $pw | Out-Null
      'VM config: jobs, analysis and research on; repos at C:\WG-Agentic\...'
    } @($pw)
  }
  'Cutover' {
    Disable-ScheduledTask -TaskName 'Slack Auto-Reply' | Out-Null
    & pwsh -NoProfile -File (Join-Path $PSScriptRoot 'KeepAwake.ps1') -Stop 2>$null
    Copy-Item "$local\state.json" -Destination "C:\Users\$($cred.UserName.Split('\')[-1])\$vmStoreRel\state.json" -ToSession $s -Force
    'laptop task disabled, state.json copied; the VM runner takes over once the laptop heartbeat is 30 min old (or run: Invoke-SlackAutoReply.ps1 -Runner vm on the VM)'
  }
  'Rollback' {
    On-Vm { Disable-ScheduledTask -TaskName 'Slack Auto-Reply (VM)' | Out-Null }
    Enable-ScheduledTask -TaskName 'Slack Auto-Reply' | Out-Null
    'VM task disabled, laptop task enabled'
  }
}
Remove-PSSession $s
