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
  -Step Mcp       the local MCP servers: .mcp-servers (incl. your uncommitted ones) + wg-ai-workspace\.env with the SQL host rewritten, npm install, .mcp.json via sync-workspace
  -Step Database  SQL Server Express (instance SQLEXPRESS, same sa password) and a restore of your local UnifyDB
  -Step Cutover   stop the laptop task, copy state.json to the VM and let the VM take over (laptop stays configured, only disabled)
  -Step Rollback  disable the VM task, enable the laptop task again

  One thing only Krishna can do: log the Claude CLI in on the VM once (RDP, run `claude`, sign in, or `claude setup-token`).
  Check shows "claude login: NOT done" until then, and the VM runner answers nothing that needs the reasoner.
#>
param(
  [ValidateSet('Check', 'Install', 'Deploy', 'Workspace', 'Mcp', 'Database', 'Cutover', 'Rollback')] [string]$Step = 'Check',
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
    # Pre-approve the workspace's project MCP servers so the plain CLI (no VS Code) connects without the trust prompt
    $mcpNames = @((Get-Content 'C:\WG-Agentic\unify-enterprise\.mcp.json' -Raw | ConvertFrom-Json).mcpServers.PSObject.Properties.Name)
    $cs | Add-Member -NotePropertyName enabledMcpjsonServers -NotePropertyValue $mcpNames -Force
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
  'Mcp' {
    $stage = Join-Path $env:TEMP 'ar-mcp-stage'; if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
    robocopy 'C:\WG-Agentic\wg-ai-workspace\.mcp-servers' "$stage\.mcp-servers" /E /XD node_modules /NFL /NDL /NJH /NJS /NP | Out-Null
    $vmHost = On-Vm { $env:COMPUTERNAME }
    $envText = (Get-Content 'C:\WG-Agentic\wg-ai-workspace\.env' -Raw) -replace [regex]::Escape('WGIN-NTB-276\SQLEXPRESS'), "$vmHost\SQLEXPRESS" -replace 'CIS_DB_VM_HOST=.*', 'CIS_DB_VM_HOST=localhost'
    On-Vm { Remove-Item 'C:\WG-Agentic\wg-ai-workspace\.mcp-servers' -Recurse -Force -ErrorAction SilentlyContinue }
    Copy-Item "$stage\.mcp-servers" 'C:\WG-Agentic\wg-ai-workspace\.mcp-servers' -ToSession $s -Recurse -Force
    On-Vm { param($t) $t | Set-Content 'C:\WG-Agentic\wg-ai-workspace\.env' -Encoding UTF8 -NoNewline } @($envText)
    On-Vm {
      $env:Path += ';C:\Program Files\nodejs'
      foreach ($d in Get-ChildItem 'C:\WG-Agentic\wg-ai-workspace\.mcp-servers' -Directory) {
        if (Test-Path "$($d.FullName)\package.json") {
          Push-Location $d.FullName; $o = & 'C:\Program Files\nodejs\npm.cmd' install --no-audit --no-fund --silent 2>&1 | Out-String; Pop-Location
          "$($d.Name): " + $(if (Test-Path "$($d.FullName)\node_modules") { 'npm install ok' } else { 'npm FAILED ' + $o.Substring(0, [Math]::Min(200, $o.Length)) })
        }
      }
    }
    Copy-Item 'C:\WG-Agentic\KrishnaAiGen\.claude\scripts\sync-workspace.ps1' 'C:\WG-Agentic\KrishnaAiGen\.claude\scripts\sync-workspace.ps1' -ToSession $s -Force -ErrorAction SilentlyContinue
    On-Vm { & 'C:\Program Files\PowerShell\7\pwsh.exe' -NoProfile -File 'C:\WG-Agentic\KrishnaAiGen\.claude\scripts\sync-workspace.ps1' 2>&1 | Select-Object -Last 4 | Out-String }
  }
  'Database' {
    $sa = ((Get-Content 'C:\WG-Agentic\wg-ai-workspace\.env' | Where-Object { $_ -match '^MSSQL_CONNECTION_STRING=' }) -replace '.*Password=([^;]+).*', '$1')
    On-Vm {
      param($sa)
      if (-not (Get-Service 'MSSQL$SQLEXPRESS' -ErrorAction SilentlyContinue)) {
        $ProgressPreference = 'SilentlyContinue'; $d = "$env:TEMP\sqlx"; New-Item -ItemType Directory -Force $d | Out-Null
        Invoke-WebRequest 'https://go.microsoft.com/fwlink/?linkid=2216019' -OutFile "$d\ssei.exe" -UseBasicParsing
        Start-Process "$d\ssei.exe" -ArgumentList "/ACTION=Download /MEDIAPATH=$d /MEDIATYPE=Core /QUIET" -Wait
        $media = Get-ChildItem $d -Filter 'SQLEXPR_x64*.exe' | Select-Object -First 1
        Start-Process $media.FullName -ArgumentList "/Q /X:$d\ex" -Wait
        $a = "/Q /ACTION=Install /IACCEPTSQLSERVERLICENSETERMS /SKIPRULES=RebootRequiredCheck /FEATURES=SQLEngine /INSTANCENAME=SQLEXPRESS /SECURITYMODE=SQL /SAPWD=`"$sa`" /SQLSYSADMINACCOUNTS=`"BUILTIN\Administrators`" /TCPENABLED=1 /UPDATEENABLED=0"
        $p = Start-Process "$d\ex\setup.exe" -ArgumentList $a -Wait -PassThru
        "SQL Server Express install exit code $($p.ExitCode)"
      } else { 'SQL Server Express already there' }
    } @($sa)
    $bak = 'C:\Program Files\Microsoft SQL Server\MSSQL16.SQLEXPRESS\MSSQL\Backup\UnifyDB_vm.bak'   # the instance's own backup folder (its service account can write there)
    sqlcmd -S 'WGIN-NTB-276\SQLEXPRESS' -E -Q "BACKUP DATABASE [UnifyDB] TO DISK=N'$bak' WITH COPY_ONLY, INIT" | Out-Null
    On-Vm { New-Item -ItemType Directory -Force 'C:\Backups' | Out-Null }
    Copy-Item $bak 'C:\Backups\UnifyDB.bak' -ToSession $s -Force; Remove-Item $bak -Force
    On-Vm {
      $sql = "RESTORE DATABASE [UnifyDB] FROM DISK=N'C:\Backups\UnifyDB.bak' WITH REPLACE, MOVE N'UnifyDB' TO N'C:\Backups\UnifyDB.mdf', MOVE N'UnifyDB_log' TO N'C:\Backups\UnifyDB_log.ldf'"
      $sqlcmd = (Get-ChildItem 'C:\Program Files\Microsoft SQL Server' -Recurse -Filter sqlcmd.exe -ErrorAction SilentlyContinue | Select-Object -First 1).FullName
      if ($sqlcmd) { & $sqlcmd -S 'localhost\SQLEXPRESS' -E -C -Q $sql 2>&1 | Select-Object -Last 3 | Out-String } else { 'sqlcmd not found on the VM' }
    }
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
