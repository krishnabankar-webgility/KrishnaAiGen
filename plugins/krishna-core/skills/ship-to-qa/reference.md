# Skill: Jenkins Build — Unify Enterprise (UD-32299)
<!-- Last updated: 2026-07-08 — Added: Invoke-JenkinsJson helper (-AsHashtable), -QaSlackChannel param, Jira RFT+Assign (Step 7.5), full Jira URL in QA Slack, temp script cleanup rule -->

Full pipeline: Check running builds → Pre-build Slack (`@here creating installer from <branch>`) → trigger Jenkins build → poll → verify network share (auto-fix if needed) → copy to QA share → optional Dropbox upload (+ shareable link) → Change Jira assignee + transition to RFT → Slack notification → Jira comment (LAST).

This skill is referenced by the live plugin agent `plugins/krishna-core/agents/ship-to-qa.md`
(renamed from `wd-jenkins-build` — same pipeline, sweeter name). The historical Cursor/Copilot
copies still use the old name:
- `.github/agents/wd-jenkins-build.agent.md`
- `.cursor/agents/wd-jenkins-build.agent.md`

---

## Krishna's standing defaults for a bare "execute ship-to-qa" (2026-10-06, overrides anything below)

1. **Commit + push before building.** Commit the customization's uncommitted changes on the ticket branch and push. Message:
   `<JIRA-ID> : <new fix/handling or Jira title>`. **Never commit `AuthenticationController.cs` or `apiConfig.xml`** (manual
   local changes).
1a. **Pre-flight before every build (Krishna, 2026-11-24, Prompt 41), in this order, before Jenkins is triggered:**
   1. **Commit** our changes first (step 1). Never commit `AuthenticationController.cs` or `apiConfig.xml`.
   2. **Compare branch up to date.** `git fetch`, then check whether the compare-with branch has commits the ticket branch lacks
      (`git log --oneline HEAD..origin/<compare>`). The compare branch is **remote `develop`** unless he names another. If it is
      ahead, take the latest by merge/pull yourself and resolve it (build must still compile), then continue. Don't build a branch that is behind.
   3. **PR check.** No PR for the branch -> raise one first (`wd-raise-pr` / `bitbucket-automation`) against the compare branch, then
      do step 2 again if develop moved. PR already exists (draft or active) -> read its review comments with the `pr-review` skill
      section "Analyse the review comments on my PR":
      - **Interactive/local session:** flag critical items (and decisions) in chat and wait for his review; don't handle them yourself.
      - **Unattended/remote run:** handle critical items directly.
      - **No critical item:** ignore suggestions/style; reply on the PR only to explain false ones (per design or use case).
      - **Critical items he asked me to handle:** also take the suggestions that are valid and better than what's implemented.
      Only then commit/push any fix, repeat 2, and run the build.
   Say in the final report what the pre-flight did (committed, merged N commits from develop, PR raised/#id, comments handled or flagged).
2. **Branch** = `<JIRA-ID>_Krishna`, with the Jira ID taken from the prompt file (`Reference/<ID>/<ID>_Prompts.txt`), if the
   current code branch matches. Confirm only on a mismatch.
3. **Bug on a customer issue:** build from the customer issue's branch. RFT 251 + assignee + full comment go on the **bug**. The
   customer issue gets only a short new-build-info comment.
4. **Jira comment:** module/functionality-level impact areas only. **No test cases, ever** (this overrides §8.1 "Test Cases").
   - **Customer issue:** add a simple execution workflow, from "add the node" to the output.
   - **Bug:** a short RCA plus the handling and the newly impacted areas.
   - The FYI/CC/field format is in Krishna's memory note `ship-to-qa-workflow`.
4a. **Jenkins/Bitbucket infra failure (checkout error, SSH host, server disk): do not change Jenkins or Bitbucket config and do not try alternatives** (infra owner: Krishna Panchal; Krishna Bankar's account has no RunScripts permission). Diagnose read-only from the console and Slack, tell Krishna Bankar, wait ~15 min, then DM Krishna Panchal (Slack `U05A4C4ADAN`) with the cause and monitor his replies; retry the build only. See the memory note `jenkins-build-checkout-failure-self-fix`.
5. **QA share (when not given):** `\\192.168.0.95\Kits\Unify\WebgilityInstaller_<version>\Customizations`, where
   `<version>` is the ticket's Jira **Fix versions** value (`Desktop-9.12.2` → `9.12.2`). This is **not** the newest
   folder on the share: that one is often a version already released (check the release posts in the build/release
   update channel). **Confirm release status in Slack `#team-wd-updates`** (search the version number) before using a folder:
   if the version folder you would use (or the newest one) is **already released**, create the next patch folder instead
   (`WebgilityInstaller_9.12.1` released -> `WebgilityInstaller_9.12.2`) with a nested `Customizations`, and upload the build there.
   Order of choice: the customer issue's **Fix Version** folder (if linked and not released; create it if missing) -> otherwise the next
   unreleased series as above. Create `WebgilityInstaller_<version>` and/or `Customizations` if they are missing. Use the newest
   unreleased folder only when the ticket has no Fix Version, and say so.
6. **Slack:** `func-wd-installer-creation-updates` (pre-build) and `func-wd-build-updates` (QA notify, real `<@id>` mention).
   **The standard workflow is fixed (Krishna, 2026-11-09, Prompt 40).** The 2nd (QA) notification always goes to `func-wd-build-updates`,
   never to #int-cust-sync or any other channel. Anything extra he asks for in the same run (for example sharing the PR for review in
   another channel) is a **separate additional post**: it never replaces, merges into or re-routes a standard step, and the standard
   posts are still sent. Don't alter or skip a standard step unless he says so explicitly. **Second correction, 2026-11-12:** the rule was broken again by the caller's brief naming #int-cust-sync for the QA post (builds 6672 and 6688 both went there, and the `func-wd-build-updates` notification was skipped). The PR share to #int-cust-sync is the main session's one-off post, only on request and only once per ticket; the QA notification never contains a PR link.
7. **QA assignee:** default **Rajat Lodhi** unless named.
8. **Update the Confluence Customization Notes page** for the main Customer Issue (`confluence-workflow` §9, folder `3027959816`, page titled `UD-<CUSTOMER_ISSUE_ID> <SUFFIX>`) with whatever is now known and wasn't before: **Build No**, **Customization node**, and **PR** link, at minimum — check the page for any other blank field this run's work can now fill (the template leaves Build/PR/node blank until a build actually exists, per §9's "never invent" rule; after a successful ship this is the moment to fill them in). Do this after Step 6 (artifact confirmed) rather than waiting for the whole pipeline to finish, so it isn't missed if a later step is skipped. **Scope of this update (Krishna, UD-33709 Prompt 15, 2026-10-29) - after the ship completes, the page gets all of:** (a) the **Jira status** (now RFT / Ready For Testing, with the QA assignee); (b) the **customization node(s)** used, profile-scoped form; (c) a **high-level technical do**: the new handlings/implementation in main points only (what changed per area, what is node-gated, known limits) - no file-by-file detail; (d) the Build No, PR link and QA share path as above; and (e) **the ticket's Implementation plan md** (`Reference/<ID>/<ID>_Implementation*.md`) **attached to the page** (Confluence attachment via the Atlassian connector/REST) **and linked** in the Technical Doc / Implementation Plan field for further reference (the template's "Implementation Logic / Prompt" field is not used any more: remove it from a page that still has it, never add it) - if the upload fails, link the file's repo/Reference path and say so. Re-ship = update the same page, do not create a second one. Keep the implementation plan md current before attaching it (one plan md per ticket).
   **Prompt 42 additions (Krishna, 2026-12-02):**
   (f) **Implementation plan field:** the template now has an **Implementation plan** field just below **Technical Doc**. Attach the `<ID>_Implementation*.md` there once the ship-to-qa workflow is complete and the build is shared with QA. When a later bug fix changes the plan md, **replace the attached file** on the page with the modified one (same field, don't add a second copy).
   (g) **After the QA Jira comment is posted**, append to the **end of the customer issue's Confluence page** the details of that QA comment, but only what the page does not already contain anywhere: **Impact Areas**, **Execution workflow**, **Note**. Skip a section that is already there, and don't duplicate wording. Read the page body first.
   (h) **Screenshots:** attach a minimum set: any new UI, any new option on an existing UI, and the steps of the Execution workflow. Use the screenshots already in `Reference/<ID>/` (and its subfolders); don't create new ones unless asked. If none exist for a UI item, list it as "screenshot not available".

9. **Never change the status of a ticket QA already has In Test (Krishna, UD-34007, 2026-12-03).** On a re-ship while QA is testing, the customer issue stays **In Test**: check its status before the RFT step; the script now skips the move, and if it was moved by mistake put it back to In Test (transition 241). The QA comment, Slack message and Confluence update still happen.
10. **Bugs QA raised on the customer issue and fixed in this build (Krishna, UD-34007, 2026-12-03):** find them in the customer issue's linked issues (type Bug, `Relates`, usually To Do, reporter the QA person). For **each** bug: transition to RFT (251), set the assignee to the QA person (`editJiraIssue`), and post its **own** comment with FYI mention, branch, build no, QA share path, a short **RCA**, the **handling** and the impact areas (CC as usual). **Also list those bugs in the `func-wd-build-updates` QA message** (one line each, key + title), in the same message, not afterwards. Do this before reporting the ship done.
11. **Confluence gets the Impact Areas and the happy-path Execution workflow on every ship (Krishna, UD-34007, 2026-12-03).** Step (g) above is mandatory, not optional: after the QA Jira comment, read the customer issue's page and append **Impact Areas**, **Execution workflow** (simple happy path of the customization/functionality) and **Note** if the page lacks them. On a re-ship the *Jira* comment may skip the Execution workflow (it would look duplicate), but the **Confluence page must still be updated** with it and with the impact areas of the new fixes.

---

## ⚡ Preferred: Autonomous Script (97% Token Reduction)

**Use the autonomous PowerShell script instead of manual step-by-step AI orchestration.**

The script at **`scripts/jenkins-build/Invoke-JenkinsPipeline.ps1`** runs the ENTIRE pipeline in one call — all polling, retries, VPN checks, Slack, Jira, and Dropbox happen in PowerShell with zero AI token consumption.

```powershell
# AI agent calls this ONCE — that's it. Parse the JSON output and display to user.
.\scripts\jenkins-build\Invoke-JenkinsPipeline.ps1 `
    -Branch "101/UD-32643-user/krishna" `
    -SlackChannel "func-wd-installer-creation-updates" `
    -QaSlackChannel "func-wd-build-updates" `
    -QaAssignee "Lokesh Gandhi" `
    -ImpactAreas "<AI-generated from session context>" `
    -TestCases "<AI-generated from session context>"
```

**AI agent responsibilities (2 turns max):**
1. Parse user request → extract branch + channel(s), QA assignee, destination path
2. Generate Impact Areas from session context (NO test cases for non-customization builds) → call script → display result

**Script handles everything else:** pre-flight, pre-build Slack, trigger, poll, verify, copy, Dropbox, Jira RFT + Assign, QA Slack (with full Jira URL), Jira comment.

> **TEMP SCRIPTS RULE:** Never create one-off `.ps1` scripts in `unify-enterprise/local/ephemeral/` for the pipeline. Always use `Invoke-JenkinsPipeline.ps1` with the right parameters. Any temp scripts left in `local/ephemeral/` after a pipeline run should be deleted.

See `scripts/jenkins-build/README.md` for full parameter reference and output schema.

> The manual step-by-step sections below are **reference documentation** — kept for understanding the pipeline internals and for debugging if the script fails.

## §0 Pre-flight: Extract Jira Ticket ID from Branch

Branch naming convention: `<number>/<JiraID>-<user>/<name>` or `<JiraID>_<name>`.

```powershell
$branch = "101/UD-29932-user/krishna_2"   # replace with actual input

if ($branch -match "(UD-\d+)") {
    $jiraTicketId = $Matches[1]
    Write-Host "🔍 Jira ticket ID extracted: $jiraTicketId"
} else {
    Write-Warning "Could not extract Jira ID from branch '$branch'. Ask user."
}
```

---

## §0.5 Jira Subtask Transition Helper (TEMPORARY — testing phase only)

> **NOTE:** These transitions are ONLY for initial testing of the agent. Once validated, remove this section entirely.

Use Atlassian MCP `transitionJiraIssue`:
- `cloudId`: `a8ce84dd-8aa2-4dd1-b893-5b33a896f918`
- `transitionId`: `"271"` (In Progress) or `"231"` (Done)

**PowerShell fallback:**
```powershell
function Set-JiraStatus($issueKey, $transitionId) {
    $base64Auth = [Convert]::ToBase64String(
        [Text.Encoding]::ASCII.GetBytes("$($env:JIRA_EMAIL):$($env:JIRA_API_TOKEN)")
    )
    $body = @{ transition = @{ id = $transitionId } } | ConvertTo-Json
    Invoke-RestMethod `
        -Uri "$($env:JIRA_BASE_URL)/rest/api/3/issue/$issueKey/transitions" `
        -Method Post `
        -Headers @{ Authorization = "Basic $base64Auth"; "Content-Type" = "application/json" } `
        -Body $body
    Write-Host "  [$issueKey] → transition $transitionId applied"
}
```

---

## §1.0 Pre-Build Check: Is a Jenkins Build Already Running?

**MUST run before triggering.** If a build is already in progress, WAIT for it to finish.

```powershell
Write-Host "🔄 [Step 1 — Pre-Build Check] IN PROGRESS..."

$jenkinsUrl   = "http://jenkins.webgility.com:8080"
$jenkinsUser  = $env:JENKINS_USERNAME
$jenkinsToken = $env:JENKINS_API_TOKEN

if (-not $jenkinsUser -or -not $jenkinsToken) {
    Write-Error "❌ JENKINS_USERNAME or JENKINS_API_TOKEN not set. Stopping."
    exit 1
}

$base64Auth = [Convert]::ToBase64String(
    [Text.Encoding]::ASCII.GetBytes("${jenkinsUser}:${jenkinsToken}")
)
$headers = @{ Authorization = "Basic $base64Auth" }

# Check if any build is currently running
$jobInfo = Invoke-RestMethod -Uri "$jenkinsUrl/job/UnifyEnterprise/api/json" -Headers $headers
$lastBuild = $jobInfo.lastBuild.number

if ($lastBuild) {
    $buildInfo = Invoke-RestMethod `
        -Uri "$jenkinsUrl/job/UnifyEnterprise/$lastBuild/api/json" -Headers $headers
    
    if ($buildInfo.building -eq $true) {
        Write-Host "⏳ Jenkins build #$lastBuild is already IN PROGRESS. Waiting for it to complete..."
        
        do {
            Start-Sleep -Seconds 30
            $buildInfo = Invoke-RestMethod `
                -Uri "$jenkinsUrl/job/UnifyEnterprise/$lastBuild/api/json" -Headers $headers
            $elapsed = [math]::Round(((Get-Date) - [datetime]::Parse($buildInfo.timestamp)).TotalMinutes, 0)
            Write-Host "  ⏳ Build #$lastBuild still running... ($elapsed min elapsed)"
        } while ($buildInfo.building -eq $true)
        
        Write-Host "  ✅ Build #$lastBuild finished with result: $($buildInfo.result)"
    } else {
        Write-Host "  ✅ No running builds. Last build #$lastBuild was: $($buildInfo.result)"
    }
}

Write-Host "✅ [Step 1 — Pre-Build Check] DONE — Ready to trigger new build"
```

---

## §1a (MANDATORY BLOCKING STEP) Pre-Build Slack Notification

**⚠️ THIS STEP MUST EXECUTE BEFORE §2 (TRIGGER) — NON-SKIPPABLE**

Posts a heads-up to the Slack channel. This is NOT optional — it must complete before Jenkins is triggered.

### ENFORCEMENT RULES
- MUST send notification before triggering build
- MUST confirm Slack message posted successfully
- NEVER skip this step
- NEVER proceed to trigger until message sent

### STOP CONDITIONS
- If Slack token not configured → Log warning but proceed (optional fallback)
- If network error → Retry 2 times, then continue
- Other errors → Log and continue (try to send but don't block pipeline)

## §1a Pre-Build Slack Notification (Updated)

**MUST run BEFORE triggering the build.** Posts a heads-up to the Slack channel.

```powershell
Write-Host "🔄 [Step 1.5 — Pre-Build Slack Notification] IN PROGRESS..."

$slackToken = $env:SLACK_BOT_TOKEN
if (-not $slackToken) {
    $slackToken = [System.Environment]::GetEnvironmentVariable("SLACK_BOT_TOKEN","User")
}

if ($slackToken -and $slackChannel) {
    $preMsg = "@here creating installer from $branch"
    $preBody = @{ channel = $slackChannel; text = $preMsg } | ConvertTo-Json -Compress
    $preResp = Invoke-RestMethod `
        -Uri "https://slack.com/api/chat.postMessage" -Method Post `
        -Headers @{ Authorization = "Bearer $slackToken"; "Content-Type" = "application/json" } `
        -Body $preBody -TimeoutSec 15
    if ($preResp.ok) {
        Write-Host "  ✅ Pre-build Slack: sent to $slackChannel"
    } else {
        Write-Warning "  ⚠️ Pre-build Slack failed: $($preResp.error)"
    }
} else {
    Write-Warning "  ⚠️ Skipping pre-build Slack (no token or channel)"
}

Write-Host "✅ [Step 1.5 — Pre-Build Slack Notification] DONE"
```

---

## §1 Jenkins Build Trigger

**CRITICAL: Trigger exactly ONCE. Never call buildWithParameters more than once per pipeline run.**

```powershell
Write-Host "🔄 [Step 2 — Trigger Jenkins Build] IN PROGRESS..."

# Record nextBuildNumber BEFORE triggering — this is the build we expect to create
$jobInfo = Invoke-RestMethod `
    -Uri "$jenkinsUrl/job/UnifyEnterprise/api/json?tree=nextBuildNumber" `
    -Headers $headers
$expectedBuildNumber = $jobInfo.nextBuildNumber
Write-Host "  Expected build number: $expectedBuildNumber"

# Trigger build EXACTLY ONCE
# STEP A: Push branch to remote BEFORE triggering (CRITICAL — build fails if branch missing on remote)
$remoteRef = git ls-remote --heads origin $branch 2>&1
if (-not $remoteRef) {
    Write-Host "  Branch not on remote - pushing..."
    git push -u origin $branch
    if ($LASTEXITCODE -ne 0) { Write-Error "Push failed. Cannot trigger build."; exit 1 }
}
Write-Host "  Branch confirmed on remote: $branch"

# STEP B: Trigger EXACTLY ONCE
# CRITICAL: param="Branch" (capital B, Git Parameter plugin), value=origin/BranchName URL-encoded
$buildUri = "$jenkinsUrl/job/UnifyEnterprise/buildWithParameters"
$encodedBranch = [uri]::EscapeDataString("origin/$branch")
$body = "Branch=$encodedBranch&PostSharp=Yes"
Invoke-RestMethod -Uri $buildUri -Method Post -Headers $headers `
    -Body $body -ContentType "application/x-www-form-urlencoded"

Invoke-RestMethod -Uri $buildUri -Method Post -Headers $headers -Body $body
Write-Host "  ✅ Build triggered for branch: $branch (expected #$expectedBuildNumber)"

# IMPORTANT: Do NOT call buildWithParameters again. The build is now queued/running.
```

> **If job has no parameter** (reads branch from SCM): use `/build` instead of `/buildWithParameters`
>
> **Anti-pattern (NEVER DO):** Do not trigger → then trigger again. One trigger per pipeline execution.

---

## §2 Build Status Polling

```powershell
Write-Host "🔄 [Step 3 — Poll Build Completion] IN PROGRESS..."

Start-Sleep -Seconds 8

# Use the expectedBuildNumber from §1 (NOT lastBuild — that can pick up a different build)
$buildNumber = $expectedBuildNumber
Write-Host "  Tracking build: #$buildNumber"

# Verify this build actually exists (may still be in queue)
$retries = 0
while ($retries -lt 10) {
    try {
        $null = Invoke-RestMethod -Uri "$jenkinsUrl/job/UnifyEnterprise/$buildNumber/api/json?tree=building" -Headers $headers -TimeoutSec 10
        break
    } catch {
        $retries++
        Write-Host "  ⏳ Build #$buildNumber not started yet (queued). Waiting... ($retries)"
        Start-Sleep -Seconds 10
    }
}

# Poll until complete
$maxMinutes = 90
$pollSec    = 30
$startTime  = Get-Date

do {
    Start-Sleep -Seconds $pollSec
    $buildInfo = Invoke-RestMethod `
        -Uri "$jenkinsUrl/job/UnifyEnterprise/$buildNumber/api/json" -Headers $headers
    $elapsed = (Get-Date) - $startTime
    Write-Host "  ⏳ [$([int]$elapsed.TotalMinutes)m] Build $buildNumber — building=$($buildInfo.building), result=$($buildInfo.result)"

    if ($elapsed.TotalMinutes -gt $maxMinutes) {
        Write-Error "❌ Build $buildNumber timed out after $maxMinutes minutes."
        exit 1
    }
} while ($buildInfo.building -eq $true)

$buildResult = $buildInfo.result
Write-Host "  Build $buildNumber finished: $buildResult"

if ($buildResult -ne "SUCCESS") {
    Write-Error "❌ Build $buildNumber $buildResult — console: $jenkinsUrl/job/UnifyEnterprise/$buildNumber/console"
    exit 1
}

Write-Host "✅ [Step 3 — Poll Build Completion] DONE — Build $buildNumber SUCCESS"
```

> **IMPORTANT:** `$buildNumber` is a plain integer (e.g. `6275`). File names use it directly: `WebgilityInstaller-BuildNo_6275.exe` — NO `#` prefix in file names.

---

## §3 Verify Network Share & Locate Artifact

**If the share is NOT accessible:**
1. First check if VPN (Sophos or OpenVPN GUI) is connected
2. If VPN not connected → connect using credentials from `KIBANA_WD_AUTH` env var (format: `username:password`, split by `:`)
3. If VPN IS connected but share still inaccessible → invoke `sys-troubleshoot` agent

```powershell
Write-Host "🔄 [Step 4 — Verify Network Share & Locate Artifact] IN PROGRESS..."

$sourceShare = "\\inwsfs02\UDInstaller"
$sourcePath  = "$sourceShare\WebgilityInstaller-BuildNo_$buildNumber.exe"

# Step 1: Check if the share is accessible
if (-not (Test-Path $sourceShare)) {
    Write-Warning "⚠️ Network share NOT accessible: $sourceShare"
    Write-Host "  → Checking VPN connectivity..."

    # Check if Sophos or OpenVPN is connected
    $vpnAdapters = Get-NetAdapter | Where-Object { $_.InterfaceDescription -match "TAP|Sophos|OpenVPN|tun" -and $_.Status -eq "Up" }
    
    if (-not $vpnAdapters) {
        Write-Host "  ❌ No VPN adapter connected. Attempting to connect..."
        Write-Host "  → Reading credentials from KIBANA_WD_AUTH env var..."
        
        $kibanaAuth = $env:KIBANA_WD_AUTH
        if (-not $kibanaAuth) {
            $kibanaAuth = [System.Environment]::GetEnvironmentVariable("KIBANA_WD_AUTH", "User")
        }
        
        if ($kibanaAuth -and $kibanaAuth -match ":") {
            $vpnUser = $kibanaAuth.Split(":")[0]
            $vpnPass = $kibanaAuth.Split(":",2)[1]
            Write-Host "  → VPN credentials found for user: $vpnUser"
            Write-Host "  → Attempting Sophos/OpenVPN connection..."
            
            # Try Sophos SSL VPN first
            $sophosPath = "C:\Program Files (x86)\Sophos\Sophos SSL VPN Client\openvpn-gui.exe"
            $openVpnPath = "C:\Program Files\OpenVPN\bin\openvpn-gui.exe"
            
            if (Test-Path $sophosPath) {
                Write-Host "  → Found Sophos VPN client. Please connect manually or:"
                Write-Host "    Start-Process '$sophosPath' -ArgumentList '--connect'"
            } elseif (Test-Path $openVpnPath) {
                Write-Host "  → Found OpenVPN GUI. Please connect manually or:"
                Write-Host "    Start-Process '$openVpnPath' -ArgumentList '--connect'"
            }
            
            # Wait for VPN to connect (user may need to interact)
            Write-Host "  ⏳ Waiting 15s for VPN to establish..."
            Start-Sleep -Seconds 15
            
            # Retry share access
            if (-not (Test-Path $sourceShare)) {
                Write-Error "❌ Share still not accessible after VPN check."
                Write-Host "  → Invoking sys-troubleshoot agent for deeper diagnosis..."
                # AGENT: invoke sys-troubleshoot agent here
                exit 1
            }
        } else {
            Write-Error "❌ KIBANA_WD_AUTH not set or invalid format. Cannot get VPN credentials."
            Write-Host "  → Format expected: username:password"
            exit 1
        }
    } else {
        Write-Host "  ✅ VPN adapter is UP: $($vpnAdapters[0].Name)"
        Write-Host "  → VPN connected but share still inaccessible."
        Write-Host "  → Invoking sys-troubleshoot agent..."
        # AGENT: invoke sys-troubleshoot agent — VPN is connected but SMB route may be missing
        Write-Host "  → Try: Test-NetConnection -ComputerName inwsfs02 -Port 445"
        Write-Host "  → Try: net use $sourceShare"
        exit 1
    }
}

Write-Host "  ✅ Share accessible: $sourceShare"

# Step 2: Verify the specific build file exists and is COMPLETE (not being written)
if (-not (Test-Path $sourcePath)) {
    Write-Error "❌ Artifact not found: $sourcePath"
    Write-Host "  Build $buildNumber may still be publishing. Waiting 30s and retrying..."
    Start-Sleep -Seconds 30
    if (-not (Test-Path $sourcePath)) {
        Write-Error "❌ Still not found after retry. Verify build number is correct."
        exit 1
    }
}

# Step 3: Confirm file is complete (not locked / not being written)
$fileInfo = Get-Item $sourcePath
Start-Sleep -Seconds 5
$fileInfo2 = Get-Item $sourcePath
if ($fileInfo.Length -ne $fileInfo2.Length) {
    Write-Host "  ⏳ File still being written. Waiting 60s..."
    Start-Sleep -Seconds 60
    $fileInfo = Get-Item $sourcePath
}

if ($fileInfo.Length -eq 0) {
    Write-Error "❌ File is 0 bytes — build may have failed to produce artifact"
    exit 1
}

Write-Host "  ✅ Artifact verified: $sourcePath ($([math]::Round($fileInfo.Length/1MB,1)) MB, $($fileInfo.LastWriteTime))"
Write-Host "✅ [Step 4 — Verify Network Share & Locate Artifact] DONE"
```

---

## §4 Copy Installer to QA Network Share

```powershell
Write-Host "🔄 [Step 5 — Copy to QA Network Share] IN PROGRESS..."

$destinationDir = $env:BUILD_DESTINATION_PATH
if (-not $destinationDir) { $destinationDir = "\\192.168.0.95\Kits\Unify\Customization" }
$destinationFile = Join-Path $destinationDir "WebgilityInstaller-BuildNo_$buildNumber.exe"

if (-not (Test-Path $destinationDir)) {
    Write-Error "❌ Destination unreachable: $destinationDir"
    Write-Host "  → Check VPN connectivity to 192.168.0.95"
    Write-Host "  → Invoking sys-troubleshoot agent..."
    exit 1
}

Copy-Item -Path $sourcePath -Destination $destinationFile -Force

if (-not (Test-Path $destinationFile)) {
    Write-Error "❌ Copy failed — file not at destination after operation"
    exit 1
}

Write-Host "  ✅ Copied: $destinationFile ($([math]::Round((Get-Item $destinationFile).Length/1MB,1)) MB)"
Write-Host "✅ [Step 5 — Copy to QA Network Share] DONE"
```

---

## §5 Upload to Dropbox + Get Shareable Link (OPTIONAL)

**Only execute when user explicitly requests `upload_to_dropbox = true`.**

### Dropbox target folder
Upload into Krishna's customization folder:
```
https://www.dropbox.com/home/Customization%20Release/Krishna_Dev
```

The Dropbox API upload path:
```
/Customization Release/Krishna_Dev/WebgilityInstaller-BuildNo_<buildNumber>.exe
```

### Dropbox permissions (verified)
- `files.content.write` — upload files
- `sharing.read` — create/list shared links

### Dropbox team namespace (CRITICAL)
The "Customization Release" folder lives in the **team root namespace** (`2557421763`), NOT the user's home namespace. Every API call MUST include the header:
```
Dropbox-API-Path-Root: {".tag":"root","root":"2557421763"}
```

### Dropbox Authentication — Refresh Token (IMPORTANT)
Access tokens expire every 4 hours. **NEVER use a static access token.** Always generate a fresh token at runtime using the refresh token flow.

**System Environment User Variables (set via `[System.Environment]::SetEnvironmentVariable`):**
| Variable | Purpose |
|---|---|
| `DROPBOX_REFRESH_TOKEN` | Long-lived refresh token (never expires) |
| `DROPBOX_APP_KEY` | OAuth2 app client ID |
| `DROPBOX_APP_SECRET` | OAuth2 app client secret |

```powershell
# Get fresh access token from refresh token (do this EVERY time before Dropbox API calls)
$refreshToken = [System.Environment]::GetEnvironmentVariable("DROPBOX_REFRESH_TOKEN","User")
$appKey       = [System.Environment]::GetEnvironmentVariable("DROPBOX_APP_KEY","User")
$appSecret    = [System.Environment]::GetEnvironmentVariable("DROPBOX_APP_SECRET","User")

$tokenResp = Invoke-RestMethod -Uri "https://api.dropboxapi.com/oauth2/token" -Method Post -Body @{
    grant_type    = "refresh_token"
    refresh_token = $refreshToken
    client_id     = $appKey
    client_secret = $appSecret
}
$dropboxToken = $tokenResp.access_token
# Token is valid for ~4 hours but generate fresh each pipeline run
```

### 5.1 — Upload (Chunked via curl.exe — Required for large files over VPN)

**WHY chunked upload:** Single-request uploads fail for files >10MB over corporate VPN (connection forcibly closed). Use Dropbox upload sessions with 2-4MB chunks via `curl.exe --http1.1` for reliability.

```powershell
Write-Host "🔄 [Step 6 — Dropbox Upload] IN PROGRESS..."

# Step 0: Get fresh access token
$refreshToken = [System.Environment]::GetEnvironmentVariable("DROPBOX_REFRESH_TOKEN","User")
$appKey       = [System.Environment]::GetEnvironmentVariable("DROPBOX_APP_KEY","User")
$appSecret    = [System.Environment]::GetEnvironmentVariable("DROPBOX_APP_SECRET","User")

if (-not $refreshToken -or -not $appKey -or -not $appSecret) {
    Write-Error "❌ Dropbox env vars not set (DROPBOX_REFRESH_TOKEN, DROPBOX_APP_KEY, DROPBOX_APP_SECRET). Skipping."
    Write-Host "⏭️ [Step 6 — Dropbox Upload] SKIPPED — no credentials"
    $dropboxLink = $null
} else {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $tokenResp = Invoke-RestMethod -Uri "https://api.dropboxapi.com/oauth2/token" -Method Post -Body @{
        grant_type = "refresh_token"; refresh_token = $refreshToken; client_id = $appKey; client_secret = $appSecret
    }
    $dropboxToken = $tokenResp.access_token
    Write-Host "  ✅ Fresh access token obtained"

    $remotePath = "/Customization Release/Krishna_Dev/WebgilityInstaller-BuildNo_$buildNumber.exe"
    $teamRootNS = "2557421763"

    # Copy file locally (curl needs local path, not UNC)
    $localCopy = "$env:TEMP\WebgilityInstaller-BuildNo_$buildNumber.exe"
    if (-not (Test-Path $localCopy)) {
        Copy-Item $sourcePath $localCopy
    }
    $fileSize = (Get-Item $localCopy).Length
    $chunkSize = 2 * 1024 * 1024  # 2MB chunks for VPN reliability

    # Split file into chunks
    $chunkDir = "$env:TEMP\dbx_chunks_$buildNumber"
    if (Test-Path $chunkDir) { Remove-Item $chunkDir -Recurse -Force }
    New-Item -ItemType Directory -Path $chunkDir | Out-Null
    $bytes = [System.IO.File]::ReadAllBytes($localCopy)
    $totalChunks = [math]::Ceiling($fileSize / $chunkSize)
    for ($i = 0; $i -lt $totalChunks; $i++) {
        $start = $i * $chunkSize
        $len = [math]::Min($chunkSize, $fileSize - $start)
        $chunk = New-Object byte[] $len
        [Array]::Copy($bytes, $start, $chunk, 0, $len)
        [System.IO.File]::WriteAllBytes("$chunkDir\chunk_$i.bin", $chunk)
    }
    $bytes = $null  # free memory
    Write-Host "  Split into $totalChunks chunks of 2MB"

    # Step 1: Start upload session with first chunk
    $startResult = curl.exe -X POST "https://content.dropboxapi.com/2/files/upload_session/start" `
        -H "Authorization: Bearer $dropboxToken" `
        -H "Content-Type: application/octet-stream" `
        -H "Dropbox-API-Arg: {`"close`":false}" `
        -H "Dropbox-API-Path-Root: {`".tag`":`"root`",`"root`":`"$teamRootNS`"}" `
        --data-binary "@$chunkDir\chunk_0.bin" `
        --http1.1 --connect-timeout 30 --max-time 120 -s 2>&1
    $sid = ($startResult | ConvertFrom-Json).session_id
    Write-Host "  Session started: $($sid.Substring(0,30))..."

    # Step 2: Append middle chunks (1 through N-2)
    $offset = $chunkSize
    $failed = $false
    for ($i = 1; $i -lt ($totalChunks - 1); $i++) {
        $apiArg = "{`"cursor`":{`"session_id`":`"$sid`",`"offset`":$offset},`"close`":false}"
        $resp = curl.exe -X POST "https://content.dropboxapi.com/2/files/upload_session/append_v2" `
            -H "Authorization: Bearer $dropboxToken" `
            -H "Content-Type: application/octet-stream" `
            -H "Dropbox-API-Arg: $apiArg" `
            -H "Dropbox-API-Path-Root: {`".tag`":`"root`",`"root`":`"$teamRootNS`"}" `
            --data-binary "@$chunkDir\chunk_$i.bin" `
            --http1.1 --connect-timeout 30 --max-time 120 --retry 2 --retry-delay 3 `
            -s -w "`n%{http_code}" 2>&1
        $code = ($resp -split "`n")[-1].Trim()
        if ($code -ne "200" -and $code -ne "") {
            Write-Host "  ❌ FAILED chunk $i at offset $offset (HTTP $code)"
            $failed = $true; break
        }
        $offset += $chunkSize
        if ($i % 5 -eq 0) { Write-Host "  Chunk $i/$totalChunks done ($([math]::Round($offset/1MB,1))MB)" }
    }

    if (-not $failed) {
        # Step 3: Finish with last chunk + commit
        $finishArg = "{`"cursor`":{`"session_id`":`"$sid`",`"offset`":$offset},`"commit`":{`"path`":`"$remotePath`",`"mode`":{`".tag`":`"overwrite`"},`"autorename`":false}}"
        $finishResp = curl.exe -X POST "https://content.dropboxapi.com/2/files/upload_session/finish" `
            -H "Authorization: Bearer $dropboxToken" `
            -H "Content-Type: application/octet-stream" `
            -H "Dropbox-API-Arg: $finishArg" `
            -H "Dropbox-API-Path-Root: {`".tag`":`"root`",`"root`":`"$teamRootNS`"}" `
            --data-binary "@$chunkDir\chunk_$($totalChunks-1).bin" `
            --http1.1 --connect-timeout 30 --max-time 120 -s 2>&1
        $finishJson = $finishResp | ConvertFrom-Json
        Write-Host "  ✅ Uploaded: $($finishJson.path_display) ($([math]::Round($finishJson.size/1MB,1))MB)"

        # Step 4: Get shareable link
        $linkBody = "{`"path`":`"$remotePath`",`"settings`":{`"requested_visibility`":{`".tag`":`"public`"}}}"
        $linkResp = curl.exe -X POST "https://api.dropboxapi.com/2/sharing/create_shared_link_with_settings" `
            -H "Authorization: Bearer $dropboxToken" `
            -H "Content-Type: application/json" `
            -H "Dropbox-API-Path-Root: {`".tag`":`"root`",`"root`":`"$teamRootNS`"}" `
            --data $linkBody --http1.1 -s 2>&1
        $linkJson = $linkResp | ConvertFrom-Json
        if ($linkJson.url) {
            $dropboxLink = $linkJson.url -replace "dl=0","dl=1"
        } else {
            # Link may already exist — list existing links
            $listBody = "{`"path`":`"$remotePath`"}"
            $existResp = curl.exe -X POST "https://api.dropboxapi.com/2/sharing/list_shared_links" `
                -H "Authorization: Bearer $dropboxToken" `
                -H "Content-Type: application/json" `
                -H "Dropbox-API-Path-Root: {`".tag`":`"root`",`"root`":`"$teamRootNS`"}" `
                --data $listBody --http1.1 -s 2>&1
            $existJson = $existResp | ConvertFrom-Json
            $dropboxLink = ($existJson.links | Select-Object -First 1).url -replace "dl=0","dl=1"
        }
        Write-Host "  ✅ Shareable link: $dropboxLink"
    } else {
        Write-Error "❌ Dropbox upload failed at chunk level"
        $dropboxLink = $null
    }

    # Cleanup temp chunks
    Remove-Item $chunkDir -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host "✅ [Step 6 — Dropbox Upload] DONE"
}
```

### 5.2 — Troubleshooting Dropbox Upload

| Issue | Solution |
|---|---|
| "connection forcibly closed" | VPN/firewall kills long uploads. Use chunked upload (2MB) with `curl.exe --http1.1` |
| Token expired (401) | Refresh token flow auto-generates new token. Never store static access tokens. |
| "path/not_found" | Missing `Dropbox-API-Path-Root` header. MUST include team root NS `2557421763` |
| curl exit -1073741510 | curl was killed by timeout. Increase `--max-time` or reduce chunk size to 1MB |
| PowerShell `Invoke-RestMethod` fails | Use `curl.exe` instead — it uses native Windows TLS (Schannel) which works better through corporate proxy |

---

## §6 Change Jira Assignee + Transition to RFT

**Execute AFTER Dropbox upload (or after copy to QA if no upload), BEFORE Slack notification.**

Change the Jira ticket assignee to the QA tester and transition the ticket to "Ready For Testing" (RFT).

```powershell
Write-Host "🔄 [Step 7 — Jira Assignee + RFT] IN PROGRESS..."

$base64Auth = [Convert]::ToBase64String(
    [Text.Encoding]::ASCII.GetBytes("$($env:JIRA_EMAIL):$($env:JIRA_API_TOKEN)")
)
$jiraBase = $env:JIRA_BASE_URL  # https://webgility.atlassian.net

# Step 1: Look up assignee account ID (default: 'alsok mendhe' — ask user if different)
$assigneeName = "alsok mendhe"  # Default QA tester — user may override at runtime
$searchResp = Invoke-RestMethod `
    -Uri "$jiraBase/rest/api/3/user/search?query=$([uri]::EscapeDataString($assigneeName))" `
    -Headers @{ Authorization = "Basic $base64Auth"; "Content-Type" = "application/json" } `
    -TimeoutSec 15
$assigneeAccountId = $searchResp[0].accountId

if ($assigneeAccountId) {
    # Step 2: Change assignee
    $assignBody = @{ accountId = $assigneeAccountId } | ConvertTo-Json
    Invoke-RestMethod `
        -Uri "$jiraBase/rest/api/3/issue/$jiraTicketId/assignee" `
        -Method Put `
        -Headers @{ Authorization = "Basic $base64Auth"; "Content-Type" = "application/json" } `
        -Body $assignBody -TimeoutSec 15
    Write-Host "  ✅ Assignee changed to: $assigneeName ($assigneeAccountId)"
} else {
    Write-Warning "  ⚠️ Could not find user '$assigneeName'. Ask user for correct name."
}

# Step 3: Transition to RFT (Ready For Testing)
# First get available transitions to find RFT transition ID
$transitions = Invoke-RestMethod `
    -Uri "$jiraBase/rest/api/3/issue/$jiraTicketId/transitions" `
    -Headers @{ Authorization = "Basic $base64Auth"; "Content-Type" = "application/json" } `
    -TimeoutSec 15
$rftTransition = $transitions.transitions | Where-Object { $_.name -match "RFT|Ready.?For.?Test|QA" } | Select-Object -First 1

if ($rftTransition) {
    $transBody = @{ transition = @{ id = $rftTransition.id } } | ConvertTo-Json
    Invoke-RestMethod `
        -Uri "$jiraBase/rest/api/3/issue/$jiraTicketId/transitions" `
        -Method Post `
        -Headers @{ Authorization = "Basic $base64Auth"; "Content-Type" = "application/json" } `
        -Body $transBody -TimeoutSec 15
    Write-Host "  ✅ Jira status → $($rftTransition.name) (ID: $($rftTransition.id))"
} else {
    Write-Warning "  ⚠️ RFT transition not found via this script's own transition list."
    Write-Host "  → DO NOT stop here or silently skip — this looks identical to 'Jira write is"
    Write-Host "    broken' from the user's side even when it isn't (confirmed 2026-10-16, see"
    Write-Host "    jira-workflow skill §4.1). Fall back to the Atlassian MCP connector directly"
    Write-Host "    for this one ticket: call listJiraIssueTransitions, then transitionJiraIssue"
    Write-Host "    with whichever id matches RFT/Ready For Testing/QA. Only if THAT also can't"
    Write-Host "    find a matching transition, tell the user and show the full transition list."
}

Write-Host "✅ [Step 7 — Jira Assignee + RFT] DONE"
```

**If the PowerShell step above hits the `else` branch, Claude itself (not the script) finishes the
job**: call the Atlassian MCP connector's `listJiraIssueTransitions` for `$jiraTicketId`, find the
RFT/Ready-For-Testing/QA transition from that list, call `transitionJiraIssue`, then read the issue
back to confirm the status actually changed before reporting Step 7 as done. Don't report ship-to-qa
as complete with the status silently unchanged.

---

## §7 Slack Notification

**Execute AFTER Jira assignee/RFT change, BEFORE Jira comment.**

**Dual-channel pattern:** Pre-build notification goes to one channel (e.g. `func-wd-installer-creation-updates`), QA notification goes to a different channel (e.g. `func-wd-build-updates`). Use `-QaSlackChannel` for the QA notification channel.

**Jira in QA notification MUST be full URL**, not just the ticket ID:
```
Jira: https://webgility.atlassian.net/browse/UD-32888   ✅
Jira: UD-32888                                          ❌
```

**QA Slack message format:**
```
@here Build Ready for QA Testing

Branch: <branch>
Build No: <N>
Jira: https://webgility.atlassian.net/browse/<JiraTicketId>

Installer:
\\<destPath>\WebgilityInstaller-BuildNo_<N>.exe

QA Assignee: <name>
Status: Ready For Testing
```

```powershell
Write-Host "🔄 [Step 8 — Slack Notification] IN PROGRESS..."

$slackToken   = $env:SLACK_BOT_TOKEN
if (-not $slackToken) {
    $slackToken = [System.Environment]::GetEnvironmentVariable("SLACK_BOT_TOKEN","User")
}
$slackChannel = "<USER_PROVIDED_CHANNEL>"   # e.g. "#my-daily-update" — from user input

if (-not $slackToken) {
    Write-Error "❌ SLACK_BOT_TOKEN not set. Printing message for manual post:"
} else {
    $jiraUrl = if ($jiraTicketId) { "$($env:JIRA_BASE_URL)/browse/$jiraTicketId" } else { "" }
    $jiraLine = if ($jiraUrl) { "`nJira: $jiraUrl" } else { "" }
    $dropboxLine = if ($dropboxLink) { "`nDropbox: $dropboxLink" } else { "" }

    $slackText = @"
@QA
Please find the latest installer Build No $buildNumber from Branch: $branch
QA Share: $destinationPath\WebgilityInstaller-BuildNo_$buildNumber.exe$dropboxLine$jiraLine
"@

    $slackBody = @{
        channel = $slackChannel
        text    = $slackText
    } | ConvertTo-Json -Compress

    $response = Invoke-RestMethod `
        -Uri "https://slack.com/api/chat.postMessage" `
        -Method Post `
        -Headers @{ Authorization = "Bearer $slackToken" } `
        -ContentType "application/json; charset=utf-8" `
        -Body $slackBody -TimeoutSec 15

    if ($response.ok) {
        Write-Host "  ✅ Slack message sent to $slackChannel"
    } else {
        Write-Error "  ❌ Slack error: $($response.error)"
    }
}

Write-Host "✅ [Step 8 — Slack Notification] DONE"
```

---

## §8 Structured QA Testing Jira Comment (LAST STEP)

**This is the FINAL step in the pipeline. Execute AFTER Slack notification.**

The Jira comment is posted on the **Customer Issue** (not the dev Story). QA uses this to verify the customization.

**Confluence template reference:** [Comment for QA Testing](https://webgility.atlassian.net/wiki/spaces/~712020cb0bd6e5b43649f9a0f56211a8cc8799/pages/3021209607/Comment+for+QA+Testing)

### 8.1 — Template Structure

```
Hi @<QA Lead — default: Alok Mendhe> ,

Customization Details:

- <what the customization does — from Customer Issue description>
- Customization Node: <NODE_NAME_ProfileID>
- Build No: #<number> from <branch>
- Testing Env: <e.g. CISQA2 or Local>
- Accounting: <from Customer Issue>
- Store: <from Customer Issue>

### Customization Workflow:

**How to Enable:**
1. Add customization node `<NODE_NAME_ProfileID>` in WD Customization settings for the target profile.

**Settings & Setup:**
- <setup step 1 — e.g. place config file, configure mapping>
- <setup step 2>
- <any prerequisites — items must exist in QB, etc.>

**How to Execute:**
1. <step to trigger the customization — e.g. download orders, sync>
2. <step to post/sync to accounting>

**Expected Result:**
- <what should happen after execution>
- <error behavior if misconfigured>

### Limitations:

- <limitation 1 — from Customer Issue description>
- <limitation 2>
- ...

### Impacted Area:

- <high-level module/workflow 1 — e.g. Order Posting / Sync Module>
- <high-level module/workflow 2 — e.g. Customization Framework>
- <NO file names or code details — QA is non-technical>

### QBD Items:

- <configuration artifacts the customer must provide>
- <sample data format>

### Test Cases:

1. <Happy path — describe scenario + expected outcome>
2. <Edge case — e.g. missing item, zero value>
3. <Negative case — e.g. feature disabled>
- ...

### Links:

- DB Backup: <link from Jira description or Confluence page>
- QBD Backup: <link>
- QBD Credentials: <from Jira description>
- Installer: <QA share path — only when copy to QA succeeded>
- Dropbox: <shareable link or N/A>
- Confluence: <link to CIM page>
- Test Order: <order number from Jira>

CC: @QA @Hitesh Devashrayee
```

### 8.2 — Data Sources (How to Populate Each Section)

| Section | Source | How to Retrieve |
|---|---|---|
| Customization Details | Jira Customer Issue description | `getJiraIssue` → `fields.description` |
| Customization Node | Code: `CustomizationConstant.cs` diff | `git diff` on branch vs develop — look for new `public const string` |
| Build No / Branch | Pipeline variables | `$buildNumber`, `$branch` from §1-§2 |
| Store / Accounting | Jira description | Parse "Store:" and "Accounting:" fields |
| Limitations | Jira description | Section labeled "Limitations:" |
| Impacted Area | PR commits / code changes | `git log --no-merges origin/develop..origin/<branch>` + `git show --stat` — describe at **module/workflow** level only (NO file names) |
| Test Cases | Customer requirements + implementation logic | Derive from: (1) Jira description use cases, (2) code behavior (happy/edge/negative paths), (3) Confluence CIM page if exists |
| Links (DB, QBD, creds) | Jira description + Confluence personal page | Parse Dropbox links, credentials, test orders from Jira. Also check `searchConfluence` for page titled with Jira ID in personal space |
| Customization Workflow | Implementation knowledge + Jira | How to enable node, what config is needed, execution steps, expected result |
| CC | Default list | Always: `@Hitesh Devashrayee @Arvind Chavan`. Add others if mentioned in Jira. |

### 8.3 — Data Collection Steps (Agent must follow in order)

1. **Extract Jira ID** from branch name (pattern `UD-\d+`)
2. **Fetch Jira Issue** — `getJiraIssue(issueIdOrKey)` → get description, store, accounting, limitations, links, credentials
3. **Check Confluence personal space** — `searchConfluence` with `title ~ "<JiraID>"` → get CIM page with DB links, implementation notes, node info
4. **Check branch commits** — `git log --oneline --no-merges origin/develop..origin/<branch>` → get commit messages (skip merge commits)
5. **Check code changes** — `git show --stat <commit>` → identify impacted modules (describe high-level only, NO file names for QA)
6. **Get CustomizationConstant.cs diff** — `git diff origin/develop..origin/<branch> -- "**/CustomizationConstant.cs"` → extract new node constant name
7. **Draft comment** → present to user for review before posting
8. **Post via MCP** — `addOrEditJiraIssueComment` using ADF format with proper @mention account IDs

### 8.4 — Important Rules

- **NEVER fabricate** Build No, Testing Env, Customization Node, or credentials — only use values extracted from actual sources.
- **NEVER include file names or code details** in the QA comment — QA is non-technical. Describe modules/workflows only.
- **Post immediately** — do NOT ask for confirmation. Draft in chat only if user explicitly requests it.
- **Post on Customer Issue** — not the dev Story. Identify via Jira issue type or `issuelinks`.
- **@mentions** — use Jira account IDs when posting via API (lookup via `lookupJiraAccountId`).

### 8.5 — PowerShell Fallback (posting)

```powershell
Write-Host "🔄 [Step 9 — QA Testing Jira Comment] IN PROGRESS..."

$base64Auth = [Convert]::ToBase64String(
    [Text.Encoding]::ASCII.GetBytes("$($env:JIRA_EMAIL):$($env:JIRA_API_TOKEN)")
)

# Build the QA comment text (populated from data collection above)
$qaComment = @"
<POPULATED QA COMMENT FROM TEMPLATE>
"@

$body = @{
    body = @{
        type    = "doc"
        version = 1
        content = @(@{ type = "paragraph"; content = @(@{ type = "text"; text = $qaComment }) })
    }
} | ConvertTo-Json -Depth 10

Invoke-RestMethod `
    -Uri "$($env:JIRA_BASE_URL)/rest/api/3/issue/$jiraTicketId/comment" `
    -Method Post `
    -Headers @{ Authorization = "Basic $base64Auth"; "Content-Type" = "application/json" } `
    -Body $body

Write-Host "  ✅ QA Testing Jira comment posted on $jiraTicketId"
Write-Host "✅ [Step 9 — QA Testing Jira Comment] DONE"
```

---

## §9 Environment Variables — Complete Reference

| Variable | Status | Description |
|---|---|---|
| `JENKINS_USERNAME` | ✅ Set | `krishna.bankar` |
| `JENKINS_API_TOKEN` | ✅ Set | Jenkins API token |
| `DROPBOX_REFRESH_TOKEN` | ✅ Set | Long-lived refresh token (never expires) — generates fresh access tokens |
| `DROPBOX_APP_KEY` | ✅ Set | OAuth2 app client ID (`z9x0d3rlqy6gnkw`) |
| `DROPBOX_APP_SECRET` | ✅ Set | OAuth2 app client secret |
| `SLACK_BOT_TOKEN` | ✅ Set | Slack Bot OAuth Token (`xoxb-…`) |
| `SLACK_TEAM_ID` | ✅ Set | `T7XA2G1MW` (Webgility workspace) |
| `JIRA_API_TOKEN` | ✅ Set | Jira REST API token |
| `JIRA_BASE_URL` | ✅ Set | `https://webgility.atlassian.net` |
| `JIRA_EMAIL` | ✅ Set | `krishna.bankar@webgility.com` |
| `KIBANA_WD_AUTH` | ✅ Set | VPN credentials (`user:pass`) — used for Sophos/OpenVPN login |
| `BUILD_DESTINATION_PATH` | Optional | Default: `\\192.168.0.95\Kits\Unify\Customization` |

> **DEPRECATED:** `DROPBOX_ACCESS_TOKEN` — Do NOT use. Access tokens expire in 4 hours. Use the refresh token flow instead.

---

## §10 Quick Reference

| Item | Value |
|---|---|
| Jenkins job URL | `http://jenkins.webgility.com:8080/job/UnifyEnterprise/` |
| Source installer path | `\\inwsfs02\UDInstaller\WebgilityInstaller-BuildNo_<N>.exe` |
| Default QA destination | `\\192.168.0.95\Kits\Unify\Customization\` |
| Dropbox folder | [Customization Release/Krishna_Dev](https://www.dropbox.com/home/Customization%20Release/Krishna_Dev) |
| Dropbox API upload path | `/Customization Release/Krishna_Dev/` |
| Dropbox team root NS | `2557421763` — MUST include `Dropbox-API-Path-Root` header on every call |
| Dropbox auth | Refresh token → fresh access token each run. NEVER use static tokens. |
| Dropbox upload method | Chunked upload sessions via `curl.exe --http1.1` (2MB chunks) |
| Dropbox scopes | `files.content.write`, `sharing.read` |
| Jira project | `https://webgility.atlassian.net/browse/UD` |
| Jira Cloud ID | `a8ce84dd-8aa2-4dd1-b893-5b33a896f918` |
| Jira In Progress transition | `271` |
| Jira Done transition | `231` |
| Jira RFT transition | Discovered at runtime via `GET /transitions` — matches `RFT|Ready.?For.?Test|QA` |
| Default QA assignee | `alsok mendhe` (can be overridden by user) |
| Slack method | `chat.postMessage` via `SLACK_BOT_TOKEN` — channel from user input |
| Slack bot name | `demo_app` (ID: `U0APDD2PYRX`) — must be invited to target channel |
| Installer naming | `WebgilityInstaller-BuildNo_<N>.exe` (N = plain integer, NO # prefix) |

---

## §11 Related Agents / Delegation

| Agent | File | When to invoke |
|---|---|---|
| `sys-troubleshoot` | `.github/agents/sys-troubleshoot.agent.md` | `\\inwsfs02\UDInstaller` or `\\192.168.0.95` not accessible |
| `jira-automation` | `.github/agents/jira-automation.agent.md` | QA Testing comment template, Jira field formatting |
| `confluence-automation` | `.github/agents/confluence-automation.agent.md` | Look up QA Testing comment template from Confluence workspace |

---

## §12 Subtask → Pipeline Map (TEMPORARY — testing only)

| Jira Key | Summary | Skill Section | Transition |
|---|---|---|---|
| UD-32300 | Run Jenkins job + poll | §1.0, §1, §2 | To Do → In Progress → Done |
| UD-32302 | Locate installer artifact | §3 | To Do → In Progress → Done |
| UD-32305 | Copy to network share | §4 | To Do → In Progress → Done |
| UD-32304 | Upload to Dropbox + get link | §5 | To Do → In Progress → Done |
| UD-32303 | Assignee/RFT + Slack + Jira comment | §6, §7, §8 | To Do → In Progress → Done |
