# Setup: Slack DM auto-reply (KrishnaAiGen app only)

Turns on the DM auto-reply (skill `slack-auto-reply`, runner `scripts/slack-auto-reply/Invoke-SlackAutoReply.ps1`).
This doc is public; personal files live in `%USERPROFILE%\.claude\slack-auto-reply\`.

**Everything starts as a proposal.** Until you reply `live` under the AR-STATE message, nothing is sent to anyone.

## 0. Scopes and admin approval (read this if Slack blocks the reinstall)

**Add exactly these under *User Token Scopes* (Bot Token Scopes need nothing new) and remove any other user scope you added:**

| Scope | Why |
|---|---|
| `im:history` | read your DM conversations |
| `im:read` | list and inspect your DMs |
| `users:read` | the sender's name and title |
| `users.profile:read` | your Slack status, to word "in a meeting" |
| `search:read` | find DMs with new messages. This legacy scope is the one that unlocks `search.messages`. The newer `search:read.*` scopes only unlock Slack's AI search and need consent in the Slack client, so they **do not** replace it |
| `chat:write` | send the reply in the DM. Skip it if you set `reply_identity` to `bot` (below) |
| `channels:history`, `groups:history`, `mpim:history` | read the thread around an @mention in public channels, private channels and group DMs |
| `channels:read`, `groups:read`, `mpim:read` | channel names and whether a channel is private (for @mentions and research hits) |

The first six are enough for DMs only. The last six add @mention scanning and Slack-search research. All are read-only and none needs an admin. Reinstalling the app with more scopes upgrades the **same** `xoxp` token in place (no new token to copy).

Slack adds `identify` by itself. Extra scopes only give an admin more reasons to say no.

**Does any of these need an admin?** No. Per Slack's scope reference, only the 26 `admin.*` scopes and `auditlogs:read` need an
Enterprise Grid org owner, and Webgility is a single workspace (no Grid org), so they can't be used here at all: never add them.

**The real gate is workspace app approval.** If it is switched on, a Workspace Owner or app manager must approve the app's new scopes first
(Slack → *Manage apps* → requests). Then any member, you, finishes the reinstall from the install link. You can tell it is on when the install
page's button says **Request** or **Submit request** instead of **Allow**. Only owners and app managers can see the setting
(workspace name → *Tools & settings* → *Manage apps* → *Settings*).

**If you get an error rather than a Request button:**
1. Check the Slack tab you are signed in to says *Webgility*. Another workspace gives `invalid_team_for_non_distributed_app`.
2. Ask an owner whether KrishnaAiGen is listed under *Restricted* apps.
3. Retry in a few minutes (a transient Slack error), and copy the exact error text if it persists.

**Message for the workspace owner** (paste into a DM):
> Hi, I'm updating my personal Slack app **KrishnaAiGen** (app ID A0ANJRS1EA3, internal to Webgility, only I use it). It needs these user scopes so it can read my own DMs and reply for me while I'm away:
> `im:history, im:read, users:read, users.profile:read, search:read, chat:write`. Please approve them under Manage apps → Requests. The token stays on my PC, and every message it sends is labelled as coming from an AI assistant.
> If you'd rather not allow `chat:write` as me, I can drop it and have replies come from the app itself.

**If `chat:write` is refused:** drop it, set `"reply_identity": "bot"` in `config.json`, and the reply comes from the KrishnaAiGen app in its own DM with the sender.
**If the user scopes are refused altogether:** see the fallback in `reference.md` §12.

### Scopes to add for the thread monitor, live conversations and reactions (Prompt 11)
Checked against the live tokens' granted scopes (`auth.test` response header), not from memory.
| Token | Add | Why |
|---|---|---|
| **Bot** | `reactions:write` | put a reaction on Krishna's reply under a summary once its command was read (the "no reaction" complaint of Prompt 10) |
| **Bot** | `users:read` | resolve names with the bot token alone, so app DMs still work when the user token is down |
| **User** | *nothing required* | the 13 user scopes granted today already cover threads (`search:read` + the `*:history` scopes) and live DMs |
Optional, off by default: `files:read` (bot or user) to read screenshots in a DM. Not added because an attachment is untrusted input and the reasoner has no tool to open it safely; ask before enabling. `im:write` for the **user** token would let it open a DM to someone who never wrote first: not needed by the auto-reply.
**Deliberately not taken from the Shubhi-Agent list:** `chat:write.public` (post in channels it is not in), `channels:join`, `groups:write` (create or manage private channels), `groups:history`/`groups:read` for the **bot** (it is never in private channels). They would let the app write where Krishna's rule is "never post in a channel".
JSON to paste into the app manifest (Slack → app → *App Manifest*; it keeps every scope already granted and adds only the two above): [slack-app-manifest-scopes.json](slack-app-manifest-scopes.json). Then **Reinstall to Workspace**. If app approval is on, see the owner message above and mention the two new bot scopes.
**Later, only when Krishna allows posting in channels (Prompt 12):** [slack-app-manifest-scopes-channel-posting.json](slack-app-manifest-scopes-channel-posting.json) is the same manifest plus the three bot scopes `chat:write.public`, `channels:join`, `groups:write` (bot: 17 → 20). Do **not** paste it yet: posting in a channel is still blocked in the code (thread suggestions are always hold-full), so these scopes would only widen what the app could do. Note that posting **as Krishna** needs none of them (the user token already has `chat:write`); they matter only if the **bot** posts in channels it is not a member of. `groups:write` is the broadest (create and manage private channels); skip it unless a private channel really needs it.

## 1. Slack app (KrishnaAiGen), once
1. api.slack.com → Your Apps → **KrishnaAiGen** → **OAuth & Permissions**.
2. Under **User Token Scopes**, have exactly the scopes in section 0.
3. **Reinstall to Workspace** (`https://api.slack.com/apps/A0ANJRS1EA3/install-on-team`), then **Allow**. If it says Request instead, see section 0.
4. Copy the **User OAuth Token** (`xoxp-…`) into a Windows user env var (don't paste it anywhere else):
   `[Environment]::SetEnvironmentVariable('SLACK_USER_TOKEN', '<xoxp token>', 'User')`
5. Restart VS Code or the terminal. `SLACK_BOT_TOKEN` and `JIRA_EMAIL`/`JIRA_API_TOKEN`/`JIRA_BASE_URL` must also be set (they already are on Krishna's PC).

## 2. Local PC
1. **Initialise:** `pwsh -File C:\WG-Agentic\KrishnaAiGen\scripts\slack-auto-reply\Invoke-SlackAutoReply.ps1 -Init`.
   This needs only the bot token, so you can do it before the user token exists. It posts the AR-STATE message and its control thread in
   #my-daily-update (proposal mode) and writes the private config.
2. **Check the people file:** `%USERPROFILE%\.claude\slack-auto-reply\persona.md` sets each person's honorific and
   policy (`answers-ok` / `references-ok` / `away-only` / `never`). PM, EM and anyone more senior are `away-only`.
3. **Dry run** (needs the user token): `... Invoke-SlackAutoReply.ps1 -Shadow`. It makes no Slack writes and prints what it would do. Check the
   decisions in `%USERPROFILE%\.claude\slack-auto-reply\runs\`.
4. **Schedule it:** `pwsh -File C:\WG-Agentic\KrishnaAiGen\scripts\slack-auto-reply\Register-SlackAutoReplyTask.ps1`.
   It runs every 5 min by default (`-EveryMinutes 2` in phase 1, `15` in phase 2) with no console window, while you're logged on. Reading Slack costs nothing; Claude runs only for a message that has waited its due time (`dm_due_minutes`, `channel_due_minutes`).
5. **Rollout:** for a few days every reply is only a **proposal**. Each due DM gets a summary in #my-daily-update with the person's message, the exact
   reply it would send, and the evidence. Reply `send` under a summary to deliver it (`send!` if it is over 12 hours old, or you have already written
   to that person). `send: your text`, `correct: …`, `learn: …`, `mute 3d` and `ok` also work. When the proposals look right, reply
   **`live`** in the AR-STATE thread (or `answers live` / `away live` one at a time). `shadow` goes back to proposals.
6. **Stop any time:** reply `pause` in the AR-STATE thread, or run `-Pause on`, or
   `Unregister-ScheduledTask 'Slack Auto-Reply' -Confirm:$false`.

Phase 1 polls every 5 minutes (`Register-SlackAutoReplyTask.ps1 -EveryMinutes 5`); for phase 2 re-run it with `-EveryMinutes 15`. Tuning (private `config.json`): `ignore_before_ts` (DMs older than this are ignored), `dm_due_minutes` (15; a hint or away note waits this long and needs him away everywhere, a correct answer goes out at once), `answer_quiet_seconds` (60), `pc_idle_minutes` (10), `live_user_ids` (live replies only for these Slack IDs), `slack_check_enabled`, `repropose_after_minutes` (120), `reply_identity` (`user` or `bot`), `leadership_title_regex`,
Reaction on your commands (Prompt 13): `ack_reaction_enabled` (true) / `ack_reaction` (`eyes`): the bot (scope `reactions:write`) puts that emoji on each reply of yours in #my-daily-update once it was read; web-session notes get none; a missing scope is logged once per run and never stops a cycle. `work_start_ist` / `work_end_ist`. Channels and the app: `channel_mentions_enabled` / `channel_due_minutes` (15, always) / `mention_ignore_before_ts` (nothing is ever posted in a channel), `app_dms_enabled` / `app_dm_poll_minutes`. Research (reference §6.6): `research_enabled`, `research_connectors`, `research_effort`, `research_tools`, `max_research_calls_per_cycle` (1), `max_research_per_day` (10). Wrap-ups: `wrapup_quiet_minutes` (180). Absence and code analysis (reference §6.7): `absent_after_minutes` (30), `analysis_enabled`, `analysis_min_score` (3), `analysis_effort`, `max_analysis_per_cycle` (1), `max_analysis_per_day` (10). Presence needs the `users:read` scope, already granted. Threads Krishna started: `thread_monitor_enabled` (true), `thread_quiet_seconds` (120), `max_threads_per_cycle` (30). Live conversations: `convo_enabled` (true), `convo_window_minutes` (180), `convo_quiet_seconds` (15), `convo_poll_seconds` (20), `convo_burst_seconds` (90), `convo_active_minutes` (10). Models: `model`, `reasoner_effort`.

## 3. VM (optional; only a VM nobody else logs into)
The user token acts as you in Slack, so never put it on a shared machine. Steps: install PowerShell 7, git and the Claude Code CLI
(`/login` with your account); clone KrishnaAiGen (wd-context and unify-enterprise are optional, for better answers); copy the
private folder from the PC (including `config.json`, so both share one AR-STATE); set the env vars from section 1; then run
`Register-SlackAutoReplyTask.ps1 -Runner vm`. The VM stands by while the PC runner is alive. With `reply_identity` set to `bot`, run only one runner.

## 4. When the PC is off (no runner)
Cloud is deferred: it would need the tokens as cloud secrets. In the meantime:
- Replies still work from your phone. Reply in a summary thread (`send`, `send: …`) and the command runs on the next cycle while a runner is up.
- **claude.ai app** (web or phone) has the Slack, Jira and Confluence connectors for ad-hoc questions. A private claude.ai
  Project with a copy of `persona.md` gives it your context.
- **PC on but you're away from it:** `claude remote-control` on the PC lets the phone app drive the full local session.

## 5. Jobs: `fix KrishnaAiGen` / `Analysis KrishnaAiGen`
Reply under a summary (or its Wrap-up post) with `fix KrishnaAiGen` anywhere in a sentence to start a fix job (analysis, fix, test, commit, ship-to-qa), or `Analysis KrishnaAiGen` for a read-only analysis with a draft reply. Each step is reported in that thread; `stop` cancels. Details: `reference.md` §8.1.
- Config keys (private `config.json`, all optional): `jobs_enabled` (true), `job_workdir` (`C:\WG-Agentic`), `job_base_branch` (`develop`), `job_effort` (`high`), `job_max_minutes` (240), `max_concurrent_jobs` (1), `job_allowed_tools`, `job_denied_tools`, `job_model`.
- **Headless trust (no longer needed, Prompt 12):** Claude Code ignores a project's `.mcp.json` and `settings.json` until the folder is trusted (`projects["C:/WG-Agentic"].hasTrustDialogAccepted`). The job runner (`Run-ArJob.ps1`) now passes the project's `.mcp.json` with `--mcp-config` (config key `job_mcp_config`, default `<job_workdir>\.mcp.json`) and the tool allow-list and folders as flags, so Jenkins, Bitbucket and the other servers work with **no edit of `~/.claude.json`**. Verified on 2026-11-21: with the flag, a headless session in `C:\WG-Agentic` lists bitbucket, jenkins, cis-db, mssql-sqlauth and the rest while the folder is still untrusted. Only the project's allow-list is still ignored, which the flags replace. If you ever want the folder trusted anyway, open Claude Code once from `C:\WG-Agentic` with the path typed as `C:\WG-Agentic` and accept the dialog.
- PC off: see `slack-auto-reply-web-jobs.md` (designed, not switched on).

## Troubleshooting
| Symptom | Fix |
|---|---|
| Install page says Request, or an error | Section 0 |
| Bot DM "a Slack token was refused" / `missing_scope` in a log | Check `SLACK_USER_TOKEN`/`SLACK_BOT_TOKEN` and the six user scopes (section 0), then reinstall |
| `search.messages failed` in a log | `search:read` is missing. DMs listed in `persona.md` are still checked, but new senders are not found |
| Bot DM "the reasoning step failed" | Open the newest `runs\…\stderr.txt`; usually the Claude login expired, so run `claude` and `/login` |
| Nothing happens | `Get-ScheduledTaskInfo 'Slack Auto-Reply'`; `-Status`; the newest `logs\cycle_*.log`. In proposal mode a quiet inbox also means nothing was due |
| A reply you didn't like | Reply `correct: …` and `learn: …` under its summary, or set that person to `away-only` in `persona.md` |
| `send` says "not sent" | You have written in that DM since, or the proposal is old. `send!` sends it anyway |

## Live for everyone, seen gate, reactions and DM jobs (Prompt 14 of the prompts file, 2026-11-30)
- `config.json`: `live_user_ids` empty + `live_all_dms` true = every DM person (answers-ok / references-ok) is answered after `answer_quiet_seconds` (30) unless Krishna has seen the message (`seen_gate_enabled`, Slack read marker; fallback `seen_fallback_idle_seconds`). `live_max_age_minutes` (360): older messages stay proposals. Channels, groups and @mentions stay suggestions in #my-daily-update.
- **Reactions as Krishna in a DM** (eyes when a job starts, check mark when it ends) need the **user** scope `reactions:write`. Added and the app reinstalled on 2026-11-30 (Prompt 15); `auth.test` now lists it and a test `reactions.add` / `reactions.remove` worked. For a new Slack app: paste `docs/slack-app-manifest-scopes-reactions.json` into the app manifest (api.slack.com/apps -> App Manifest), save, reinstall, and put the new `xoxp-` token in `SLACK_USER_TOKEN`. Without it everything else works and he gets one alert.
- `auto_jobs_enabled` (true in his config, off by default) with `auto_jobs_per_day` (6): a PR-review ask or a wd-context item addressed to him starts a PC job (`review` / `wdctx`, prompts `job-prompt-review.md`, `job-prompt-wdctx.md`). Turn it off with `"auto_jobs_enabled": false`.
- Jobs run on the PC, not in the web environment: the cloud session has no VPN, so it cannot reach Jenkins, the VM or the QA share that `ship-to-qa` needs.

## Sleep: what stops when the PC sleeps, and the keep-awake holder (Prompt 15 of the prompts file, 2026-11-30)
- **What sleep does.** This laptop uses Modern Standby (S0 low-power idle). In sleep every user process is frozen: the auto-reply cycle (a scheduled task with `WakeToRun` off does not wake it), `claude` jobs, VS Code Claude sessions and their Remote Control link. Nothing is answered until the PC wakes; then the next cycle answers what is still under `live_max_age_minutes` (6 h) and unseen. **Screen off alone stops nothing**; only the sleep itself does. His plan (Balanced): screen off after 3 h and sleep after 3 h of no keyboard or mouse input, on AC and on battery.
- **KeepAwake.ps1** (`scripts/slack-auto-reply/`) is one small hidden process, started by the runner each cycle when it is not running. Every 30 s it holds a Windows power request (system-required, so the screen may still turn off) while: an auto-reply job is queued/running, a live DM conversation is active, a runner cycle is in progress, or a Claude process (VS Code session, CLI, job) or its children used CPU within `keepawake_hold_minutes` (10). When all is quiet it releases the request and the normal power plan puts the PC to sleep.
- Limits: never longer than `keepawake_max_hours` (4) in one stretch; not on battery below `keepawake_min_battery` (20 %); closing the lid, the power button and Start > Sleep are not blocked. Config in `config.json`: `keepawake_enabled` (set false and it exits), `keepawake_display` (true = keep the screen on too).
- Commands: `pwsh -File KeepAwake.ps1 -Status` (what it does now), `-Probe` (one decision, nothing held), `-Stop`. Log: `logs\keepawake_<date>.log` (holding / released, with the reason). To see the Windows request itself: `powercfg /requests` in an **admin** terminal shows `SYSTEM: [PROCESS] ...pwsh.exe` while it holds.
- **Not covered: waking a sleeping PC.** A DM that arrives while the PC sleeps waits. Opt-in: `Register-SlackAutoReplyTask.ps1 -WakeToRun` lets the task wake it, but Windows allows wake timers only on AC here and it would wake the laptop every cycle (battery, heat), so it is off.

## What we built and what you do, step by step (Prompt 16 of the prompts file, 2026-12-01)

### The picture in five lines
1. **KrishnaAiGen Slack app** = only an identity with tokens (a bot token and your user token). It has no brain and cannot run by itself; Slack's own "AI assistant" feature is a different product and is not connected to your Claude.
2. **The runner** (`Invoke-SlackAutoReply.ps1`, scheduled task `Slack Auto-Reply`, every 2 min, hidden) reads your DMs, asks Claude (your login, headless) what to say, and sends as you with the "KrishnaAiGen · Krishna's AI assistant" label. It must run on a machine that is awake.
3. **#my-daily-update** is the control room: a summary of every handled message, proposals you can `send`, and commands (`pause`, `resume`, `answers live`, `correct:`, `learn:`).
4. **Jobs** (`Run-ArJob.ps1`): a PR-review ask or a wd-context item addressed to you starts a headless Claude job on this PC (limit 6 a day).
5. **KeepAwake.ps1** keeps the PC awake while there is work, so none of the above freezes, and lets Windows sleep once it is quiet.

### Your steps (tick each once)
| # | Step | How | State |
|---|---|---|---|
| 1 | Slack tokens | user env vars `SLACK_BOT_TOKEN`, `SLACK_USER_TOKEN`; user scopes include `reactions:write` | done |
| 2 | Scheduled task | `Get-ScheduledTaskInfo 'Slack Auto-Reply'` shows LastResult 0 and a NextRunTime within 2 min; if missing: `pwsh -File scripts\slack-auto-reply\Register-SlackAutoReplyTask.ps1` | done |
| 3 | Mode | `pwsh -File scripts\slack-auto-reply\Invoke-SlackAutoReply.ps1 -Status` shows `mode_away=live | mode_answer=live | paused=no`; or write `status` in #my-daily-update | live |
| 4 | Config | `%USERPROFILE%\.claude\slack-auto-reply\config.json` (everyone live, 30 s quiet, jobs on, keep-awake on) | set |
| 5 | Remote Control | VS Code Claude: `remoteControlAtStartup: true` in `~/.claude.json` | done |
| 6 | Windows power plan | see "Power settings" below | **yours to choose** |
| 7 | Daily | read the summaries in #my-daily-update; teach with `correct: ...` / `learn: ...` under a summary | ongoing |
| 8 | Sleep-proof replies | not built, needs your decision: see "Replies while the PC sleeps" | open |

### Power settings (what each state does)
| State | Auto-reply | Claude session | Remote Control link |
|---|---|---|---|
| Screen off, PC awake | runs | runs | live |
| Sleep (Modern Standby) | stops | frozen | drops |
Keep-awake phases: **working** (PC awake, screen kept on) -> **grace** 60 min (PC awake, screen may turn off, everything live) -> **released**: the Windows sleep timer applies and sleep stops everything. So you can now set the Windows sleep timer short. Suggested (your call): in Settings > System > Power & battery > Screen and sleep, or `powercfg /change monitor-timeout-ac 10`, `powercfg /change standby-timeout-ac 30`, `powercfg /change monitor-timeout-dc 5`, `powercfg /change standby-timeout-dc 15`. Check what the holder is doing: `pwsh -File scripts\slack-auto-reply\KeepAwake.ps1 -Status` (phase working / grace / idle).

### A DM you opened gets no reply (seen gate)
Opening the DM in Slack marks it read, and a read-but-unanswered message is left to you (your Prompt 14 rule). If you want the assistant to answer instead, right-click the message > **Mark unread** (or Alt+click) before it has been quiet 30 s, or answer yourself.

### Replies while the PC sleeps (open decision)
Needs a machine that stays on; the laptop cannot do that. Options: **(A) a second runner on the VM** `192.168.0.141` (`Invoke-SlackAutoReply.ps1 -Runner vm`, stands by while the laptop's heartbeat is fresh). Needs, on the VM: PowerShell 7, the Claude CLI logged in as you (one interactive login), `SLACK_BOT_TOKEN` / `SLACK_USER_TOKEN` as env vars, a copy of `config.json` and `persona.md`, and the VM always reachable. Open problems: its state is separate (the lane check prevents double replies, but summaries could repeat) and it was not reachable on 2026-12-01 (VPN down; earlier notes say nothing is installed there). **(B) Keep the laptop awake**: on AC power set sleep to Never and screen off to 10 min; costs battery if unplugged. **(C) A claude.ai scheduled routine**: at best hourly, no VPN, so it only fits a lite "he will reply himself" note; not real time. Recommended: (B) when plugged in now, (A) as the real fix after you approve it.

## Prompt 17 (2026-12-01): screen off, three people held back, the VM runner

### Screen and sleep (changed)
The keep-awake holder no longer keeps the **screen** on. While a Claude session or job works it holds the **PC** awake only; the screen goes off by your Windows screen-off time. After the last work the PC stays awake for **60 more minutes** (screen may be off), then Windows sleep applies. Everything (auto-reply, Claude session, Remote Control link) keeps running with the screen off. Config: `keepawake_display_while_working` (default false), `keepawake_grace_minutes` (60).

### Who is never auto-replied to
Only **Nagesh, Nitin and Renuka** (persona.md rows with policy `propose-only`): the suggested reply is posted in #my-daily-update and nothing is sent. Every other person, including other seniors, gets the normal reply (away-only rows still get the away note). The old "any EM or above by Slack title is a proposal" rule is off (config `senior_title_propose_only`, default false). To add a person: set their persona.md row to `propose-only`.

### Away note
The last "He'll get back to you himself." line is dropped when the lines above it already say Krishna will get back to the person.

### Replies while the laptop sleeps: the VM runner (option A)
The runner is a plain script, so it can run on the always-on VM (192.168.0.141, no VPN needed in the office). `scripts/slack-auto-reply/Setup-VmRunner.ps1` does it in steps from the laptop (WinRM with RDP_UN / RDP_PWD, no secret printed):
| Step | Command | What it does |
|---|---|---|
| Check | `pwsh -File scripts\slack-auto-reply\Setup-VmRunner.ps1 -Step Check` | read-only: what the VM has and misses |
| Install | `... -Step Install` | PowerShell 7, the Claude CLI, VM never sleeps |
| (you) | RDP into the VM, run `claude`, sign in once | the Claude login cannot be done remotely |
| Deploy | `... -Step Deploy` | runner + persona/exceptions/feedback, the two Slack tokens as VM user variables, VM config (no jobs/analysis/keep-awake, they need the laptop), task `Slack Auto-Reply (VM)` every 2 min; the VM runner **stands by** while the laptop runner is alive |
| Cutover | `... -Step Cutover` | disables the laptop task, copies state.json, the VM takes over |
| Rollback | `... -Step Rollback` | VM task off, laptop task on |
What stays on the laptop: PR-review and wd-context jobs, code analysis (they need the repos). While the VM runs, those asks become proposals. A sleeping laptop still freezes its own Claude sessions and Remote Control link; keep-awake and your power plan cover those.

## Prompt 18 (2026-12-17): reply only when it helps

**The rule:** the assistant answers only when it has a correct, useful reply: a known answer, a useful link or hint, a greeting (GM gets GM), or your own standing line from exceptions.md (e.g. night support). For anything else (a question it cannot answer, an FYI, an invite, "please join the call") it sends **nothing**: no "Krishna is away" note, no "I've passed this on", no "Noted, Krishna has been informed". The summary in #my-daily-update still records the message and says *nothing was sent or proposed*, so it stays with you.

**The Hitesh bug (a "join the meet" answered 3 hours after you had read it):** the "already seen" check only ran on the instant-reply path. Away notes took a slower path (wait until you were away on a call, then send) that never re-checked, so it replied to a message you had already read. The seen check now runs on every DM path, and the away note itself is gone.

**People:** propose-only people (Nagesh, Nitin, Renuka) now get a *real* proposed answer in #my-daily-update when one exists (before: an away note). Away-only people (e.g. Hitesh, Urwi, Arvind) get nothing except a greeting back.

**Switch:** `reply_without_answer` in `%USERPROFILE%\.claude\slack-auto-reply\config.json` (default false). Set `true` to bring back the old away notes, "passed this on" and wd-context acknowledgements.

### VM workspace (added 2026-12-18)
`Setup-VmRunner.ps1 -Step Workspace` makes the VM work like the laptop: git, `C:\WG-Agentic\{KrishnaAiGen (Krishna_Dev), unify-enterprise, wd-context, cloud-integration-systems, wg-ai-workspace}`, krishna-core and wd-core plugins, your Claude settings and CLAUDE.md files, the Jira/Bitbucket/wd-context env vars, and the config with jobs, analysis and research on. The VM task runs the runner from the KrishnaAiGen clone, so after you push, run `git -C C:\WG-Agentic\KrishnaAiGen pull` on the VM (or re-run Deploy). Not on the VM: local MCP servers (need wg-ai-workspace `.env`), the local UnifyDB and QBD sandbox, VPN-only hosts.

### VM: MCP servers, UnifyDB, QuickBooks (2026-12-18)
- `Setup-VmRunner.ps1 -Step Mcp` copies `.mcp-servers` and `.env` (SQL host rewritten) and runs `npm install`; `-Step Database` installs SQL Server Express (instance `SQLEXPRESS`, same `sa` password) and restores UnifyDB. The installed SQL major version must be >= the laptop's (the laptop is SQL Server 2025).
- **Windows build 26300 trap:** .NET Framework installers crash (`clrjit.dll`, 0xC0000409). Fix that worked: machine variable `COMPlus_EnableHWIntrinsic=0`, and run installers through a one-off scheduled task as the admin user (a WinRM session gets "Access is denied").
- QuickBooks Enterprise 24 (US) comes from `https://dlm2.download.intuit.com/akdlm/SBD/QuickBooks/2024/Latest/QuickBooksEnterprise24.exe`. Run it with `-e` to extract, then `msiexec /i QuickBooks.msi PARENTAPP=INSTALLMANAGER QB_PRODUCTNUM=<n> QB_LICENSENUM=<n> /qn` (licence numbers are in the Confluence page "IMP Notes & Ref"; `setup.exe` hangs without a desktop).
- The `quickbooks-desktop` MCP needs the .NET 8 SDK (installed) and QuickBooks opened once with the sandbox file so the app-authorization dialog can be approved.
