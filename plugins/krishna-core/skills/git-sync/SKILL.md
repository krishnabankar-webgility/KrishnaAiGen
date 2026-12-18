---
name: git-sync
description: "Use when: committing, pushing, merging, or syncing git branches - master-first workflow for the KrishnaAiGen repo, syncing develop with master, branch creation, or resolving a git sync question. Covers the opt-in develop-sync workflow."
---

# Skill: Git Branch Sync Automation

## Standing rule (Krishna, 2026-12-01, UD-33595 Prompt 16): KrishnaAiGen file changes live on `Krishna_Dev`, local only

For the **KrishnaAiGen** repo, make **every file change on the `Krishna_Dev` branch only** (check `git branch --show-current` first; do not switch to or edit on `master`/`develop`). Keep the changes **local and uncommitted**: do **not** `git add`, commit, push, merge or pull unless he asks. **He commits and pushes manually.** This replaces the older "master-first" preference below (`git checkout master` / `git push origin master`), which now applies only when he explicitly says to work on master.

## Older preference: `master`-first (superseded by the rule above)

For the **KrishnaAiGen** repo, default **all** day-to-day work to **`master`** unless the user explicitly requests another branch. Before commits: `git checkout master` and `git pull origin master`. Default push: `git push origin master`. Do not create feature branches or merge to `develop` unless asked.

The **`develop` sync** workflow below is **opt-in** — run it only when the user asks to bring `develop` up to date with `master`.

## Purpose
Safely perform day-to-day Git automation for shared branches, especially synchronizing `develop` after `master` receives merges (when explicitly requested).

## Configured remotes

| Alias | URL | Purpose |
|-------|-----|---------|
| `origin` | `https://github.com/krishnabankar-webgility/KrishnaAiGen` | Primary GitHub remote (default push/fetch) |
| `bitbucket` | `https://bitbucket.org/webgility/unify-enterprise.git` | Bitbucket mirror / source remote |

Use `origin` for all normal branch operations unless the user explicitly requests Bitbucket. To fetch or push to Bitbucket, substitute `bitbucket` for `origin` in any command.

**Authentication (Cloud Agent):** store **`BITBUCKET_USERNAME`** (account slug) and **`BITBUCKET_PASSWORD`** (Bitbucket **HTTP access token**, not an Atlassian API token) in Cursor Dashboard → Cloud Agents → Secrets. Set the remote URL with URL-encoded token if needed — full patterns and PR/MCP notes are in **`bitbucket-unify-enterprise.md`**. For **`/bitbucket-automation`**, read that file after this one.

## Primary workflow: sync develop with master

Use this exact flow unless user specifies a different branch strategy:

```bash
git checkout develop
git pull origin develop
git merge --no-ff master -m "Merge branch 'master' into develop"
git push origin develop
```

## Rules

1. Always run `git status --short` and `git branch --show-current` before executing merge commands.
2. If merge conflict occurs:
   - Stop automation.
   - Inform user conflict must be resolved.
   - After user confirms resolution, run:
     - `git add -A`
     - `git commit` (if merge in progress)
     - `git push origin <current-branch>`
3. If branch is already up to date, report success without treating it as an error.
4. Do not use `git push --force` or `git reset --hard` unless user explicitly requests it.
5. Keep commit messages clear and branch-safe.

## Safety

- Never delete branches without explicit confirmation.
- Never rewrite remote shared branch history unless explicitly requested.
- Avoid destructive commands by default.

## Feature Branch Sync Safety (mandatory)

**Root cause of past incidents (UD-32682, UD-32643):** When a branch is created from `develop` using `git checkout -b <branch> origin/develop`, git sets the upstream tracking to `origin/develop`. VS Code "Sync Changes" then pushes commits directly to `origin/develop`, bypassing PR review entirely. Bitbucket auto-closes the PR as "MERGED" even though the Merge button was never clicked.

### Rule: always sync with the feature branch's own remote — never with `origin/develop`

**Step 1 — Immediately after every new feature branch push, set correct tracking:**
```bash
git push -u origin <current-branch-name>
```
The `-u` flag sets upstream to `origin/<current-branch-name>`. After this, VS Code Sync targets the feature branch, not develop.

**Step 2 — Before every Sync, verify tracking:**
```bash
git status
```
The tracking line must read `Your branch is ... 'origin/<current-branch-name>'`.
- ✅ `origin/UD-32682_Krishna` — safe to sync
- 🔴 `origin/develop` — **do NOT sync** — fix tracking first

**Step 3 — Auto-fix if wrong upstream detected:**
```bash
git branch --set-upstream-to=origin/<current-branch-name>
```

**Agent behavior:**
- Always verify upstream tracking before any sync or push operation.
- If upstream is not `origin/<current-branch-name>` — correct it before proceeding.
- Never sync a feature branch to `origin/develop` or any base branch.
- Apply `git push -u origin <branch>` immediately after every new feature branch push.

---
> Ported from `.cursor/skill-library/git-sync.skill.md` (canonical Cursor/Copilot copy). Keep both in sync — see the `krishnaaigen-skill-evolution` skill.

## Commit identity check (2026-11-06)

Before the first commit of a session run `git config user.name; git config user.email`. It must read `Krishna Bankar` /
`krishna.bankar@webgility.com`. A placeholder (`User` / `user@example.com`) once put five commits into UD-33709/UD-33832 under the wrong
author (PR #10497); they could not be fixed afterwards because the branch was shared. Fix the global config, never rewrite pushed commits.
