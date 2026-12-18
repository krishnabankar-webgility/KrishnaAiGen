---
name: fix-delivery-note
description: 'Use when: QA has marked a customer issue (CIM / FR / CFC, the main customer Jira ticket) Ready For Release and the tested fix has to be delivered to the customer - drafting the HubSpot note for Support (installer, what was fixed per customer report, known limits) plus a paste-ready customer email. Say "prepare the delivery note for <UD-key>". v1 draft built from UD-33792 (2026-11-24); refine from Krishna''s feedback.'
---

# fix-delivery-note

When a main customer issue goes **Ready For Release**, prepare one HubSpot **Note** on the customer's ticket so Support can hand the tested installer to the customer. Draft it first, **show it to Krishna, post only after his review** (he may edit it). Posting a HubSpot note is outward-facing: never post unreviewed.

## 1. Collect (read-only, in this order)

1. **Jira main issue** (status, Fix Version, linked bugs, QA subtask, and every comment): the original report, the RCA comment, each build comment, QA's verification summary. The HubSpot ticket id is in the description.
2. **HubSpot ticket** (`get_crm_objects` TICKET, then `search_communications` scoped to the ticket): the customer's own words and asks, Support's notes and emails, what the customer was already told (do not contradict it), related customization cases.
3. **Confluence Customization Notes page** for the issue (`confluence-workflow` section 9): build, node, branch, technical logic.
4. **wd-context ticket folder + `Reference/<UD-key>/` plan md**: known limits, parked findings, what QA did not test.
5. **The shipped build:** build number, QA-share path, commit, Fix Version and its release date.

## 2. Write the note: the final format (Krishna's own note, 2026-11-24)

The HubSpot note **is the message for the CS team to relay to the customer**. It is not an internal brief and has no "Part A". Krishna rejected the first draft (internal Support block plus a customer email) and posted this shape instead:

1. **Greeting with @mentions:** "Hi @<ticket owner>, @<the CS contact on the case>," (the HubSpot owner of the ticket and the CS person named in the ticket's notes).
2. "Thank you for your patience. The issue has been fixed and tested. Here is the installer: **[Customer Installer]**". The link text is "Customer Installer" in brackets, hyperlinked to the team-only Dropbox link.
3. **What changes:** bullets in plain language, one per customer report that is now fixed, using the customer's own order numbers as examples. Cover each case the customer reported and what now happens.
4. **What stays the same:** anything the customer asked for that is intentionally unchanged, with the reason. When the delivery is a fix to a customization already delivered and explained, add one line that the rest of the customization behaves as already communicated, instead of repeating its details.
5. **How to apply it:** numbered steps (close WD and run the installer; post the held items, re-download one only if it still shows the message; post the payouts or whatever was waiting).
6. A request for feedback: send the order number if anything does not post; offer a short call.
7. "Thank you!" then **CC:** @mentions of the people on the issue (Hitesh Devashrayee, Sarthak Gupta, Rajat Lodhi, Urwi Shandilya on UD-33792; check the Jira CC line and the HubSpot ticket's FYI list).

No internal paths, ticket keys, branch names, node names, "known limits" or "QA did not test" lines. Keep those in the plan md. A fix delivered on top of an already-delivered customization needs few details; when Krishna teaches the richer format for a first delivery, add it here.

## 2a. Posting and the pipeline (standing, 2026-11-24)

- Post the note as a **top-level note on the ticket**, never a reply in a thread. After his review only.
- Then move the ticket from the **Product** pipeline (stage "New") to the **Support** pipeline, stage **New**, so Support picks it up. Ids on this portal: pipeline Support = `26268438` with stage New = `60142608`; the Product pipeline's New is `958312984`. Check them with `get_properties` (tickets, `hs_pipeline` / `hs_pipeline_stage`) before updating. Krishna did both by hand for UD-33792.
- Confirm the pipeline change with him before writing it if he has not already done it. Read the ticket first: it may already be moved.

## 2b. Installer on Dropbox (Krishna, 2026-11-24)

Upload the tested installer to Dropbox `Customization Release/Krishna_Dev/` (team root namespace) and use a **team-only** link, never a public one. In the customer email the link text is **[customer installer]**. How, and the limits found: memory `dropbox-installer-upload` (chunked upload, copy from the QA share locally first, VPN MTU 1200, the app needs the `sharing.write` scope to create links). If the link cannot be created, say so and leave the placeholder.

## 3. Rules

- Plain language for the customer part: no ticket keys, branch names, node names, class or method names, or internal paths. Internal part may use them.
- Facts only from the sources above; never invent the installer-sharing process, a date or a setting. If something is unknown, mark it "to confirm" and ask.
- Never paste secrets, passcodes, recording links or database links from the ticket into the note.
- Do not promise a release date unless Jira says one; quote the Fix Version's release date as "planned".
- Do not change Jira status, post Jira comments or email the customer. Only the HubSpot note, after review.
- After Krishna approves: post via `manage_crm_objects` (note associated with the ticket); record the note id and date in the ticket's plan md and the wd-context lane.
- Fold his review edits back into this file, per `krishnaaigen-skill-evolution`.

## 4. Status

v2, rewritten after Krishna's own note (2026-11-24), built from UD-33792 (multi-location inventory customization fix). Still to do after the first review: an agent and a slash command (`/fix-delivery-note`), and an automatic trigger when QA moves a customer issue to Ready For Release.
