---
name: customization-feasibility-quote
description: 'Use when: a Customer Issue (customization / feature request) is in Feasibility Check and Krishna asks for a feasibility check, a quotation or a quote for it - "do the feasibility check for UD-xxxxx", "prepare the quotation", "/feasibility UD-xxxxx", "quote sent", "post the quote on HubSpot". Covers the whole no-implementation flow: evidence, technical analysis, Jira feasibility comment, quotation for review, final HubSpot note, then Jira WFC (Quote Sent) and HubSpot In Negotiation. Built from UD-34047 (2026-12-02); refine from Krishna''s feedback.'
---

# customization-feasibility-quote

A feasibility request is **analysis + a quote, never implementation.** No node, no code, no `ImplementationPlan.md`, no Story Points estimate comment, no PR until the customer has accepted and paid. Local setup (customer DB restore, apiConfig) is allowed only to gather evidence.

The team's own generic procedure is `unify-enterprise/.github/skills/feasibility-check-skill.md` (wrapped by `wd-feasibility-check`). It runs non-interactively and creates a CFC Story. **Krishna's flow below replaces it for his tickets**: interactive, evidence-led, reviewed before anything outward-facing. Create the CFC Story only if he asks.

## The flow (each gate waits for Krishna)

| # | Step | Output | Stop for Krishna? |
|---|---|---|---|
| 0 | Bootstrap and read | vault folder, Reference folder, Jira + HubSpot read | no |
| 1 | Existing-capability check | what WD already does, alone or combined | no |
| 2 | Evidence from real data | order JSON, customer DB facts | no |
| 3 | Technical analysis, draft | `Reference/<ID>/<ID>_Feasibility.md` (Part A + Part B) | decisions only |
| 4 | **Post Part A** as a Jira comment on the customer issue | feasibility comment | no, post it |
| 5 | **Post Part B** as a second Jira comment, for review | quotation comment | **yes, review** |
| 6 | Finalize (Krishna says final) | HubSpot note, Jira status, HubSpot stage | after his word |

Ask Krishna only the genuine decisions (approach, amount, anything the customer must answer). Everything else, just do.

## 0. Bootstrap and read

`/wd-start` bootstrap applies (vault `tickets/<key>/`, `Reference/<key>/` with Prompts.txt + .sql, branch `<key>_Krishna`, Confluence page linked on Jira). Skip the `-1B` plan md and the SP-estimate comment. Read the whole Jira issue and every comment (Hitesh's earlier feasibility or quote may exist: do not contradict it silently; correct it in your comment), the HubSpot ticket and its notes (`get_crm_objects` TICKET, `search_crm_objects` NOTE associated with the ticket). Check the HubSpot connector is the production portal (`23491073`) before relying on it. Never copy a Zoom passcode or credential from a note into a comment.

## 1. Existing-capability check

Run `/wd-related` and `dev-customization-workflow` STEP 0.5 / STEP 1: an existing setting, node or CSV/XML mapping, alone or combined, that already solves it. If something does, say so and stop at the finding; Krishna decides. Load the call chain (`unify-enterprise/.github/context/call-chains/*.md`) before reading source. Typical places: `OrderDAL.QBStandardCustomerSearch`, `CommonUtility.Get*FromCsv`, `TransactionRules`, `CustomizationConstant.cs`.

## 2. Evidence from real data (do this before promising anything)

Do not trust a code-only reading for "does field X arrive from the store". Check it:

1. **CIS prod orders (fastest, no restore):** `cis-db` MCP, skill `cis-db-access`. Subscriber -> profile (`channelsettings`) -> shard (`manageusershardservers`) -> `message_cache` (`messagetypeid = 1`). The raw store JSON is `marshalleddata->>'OriginalData'` (cast to jsonb). **Always filter by `subscriberid` + `store_account_id` and a short `createdon` window** (4 days worked, a bare `ORDER BY ... LIMIT` or a 20-day group-by timed out). SELECT only; select named fields, never whole rows. Count by candidate discriminator (`OrderSource`, `ThirdPartyChannel`, carrier, tags, order-number pattern) and check it separates the cases 1:1.
2. **Customer DB backup:** the Dropbox folder `TECH TEAM/<customer email>/` (the HubSpot note links it). `list_folder` works from script but **download needs the `files.content.read` scope**; until enabled, Krishna downloads it by hand (memory `dropbox-installer-upload`). Restore as a new DB named after the ticket (`RESTORE ... WITH MOVE`, new mdf/ldf names, `REPLACE`), run `wgDB_alter.sql` then `wgDB_update.sql`, point both `apiConfig.xml` at it (prod mode, `CIS_URL` commented), eCCDebug `remme.txt` from the backup's own `remme.txt`. **Named columns only, never `SELECT *`** (`db-restore` section 4: `Settings_Profiles` holds store tokens). Read: profile ID, `Settings_Customer.UseQBCustomer` / `DefaultCustomer`, `Store_Orders` grouped by the discriminator, the QB customer names (`QuickBooks_Customers`), consolidation (`Portal_SettingsData.Using_Consolidation`).
3. **Re-download an order (Krishna logs in)** only when the field is not visible in the CIS JSON or the DB.

## 3. Technical analysis (what the draft must answer)

- Where the data comes from and which WD field carries it (CIS parse -> WD DTO -> posting step), with file:line.
- Where the customized logic runs, and that **every posting path** (manual, scheduler, auto-sync, consolidated if relevant) passes through that point.
- Insertion point, gating node (exact-node helper `IsCustomizationNodeEnabledForProfile` for new code), what is reused, what is new.
- Which spec the customer gave does not survive the data (e.g. a shipping-account name ShipStation never sends) and the replacement that does.
- Impact areas (code, DB, posting paths, what is NOT affected), risk, complexity (Simple / Medium / Complex), and the verify workflow.

## 4. Part A, the Jira feasibility comment (post it)

Customer issue comment, headed `**Feasibility Analysis Complete — <key>**`:

1. **Existing capability check:** PARTIALLY EXISTS / EXISTS / NONE, one paragraph.
2. "Confirmed it is **feasible** to implement", and what it was checked against (code, live order data, customer DB).
3. **Technical Assessment:** what the data shows (a small table of the discriminator counts), the field that cannot be used and why, where the logic runs (numbered workflow), implementation approach.
4. **Impact Areas:** code, database, posting paths covered, not affected, risk, complexity.
5. **Workflow to verify the customization:** numbered, including the unmatched-source and missing-customer cases and the no-node case.
6. **Decisions and points for the customer.**

**No hours, no estimate figures** in the comment (Story Points belong to the implementation estimate, which comes later). No internal pricing basis.

## 5. Part B, the quotation (Jira comment, for review)

Post it as its **own Jira comment** on the customer issue, never in the description (Krishna moved it out of the description on UD-34047). Revisions edit that comment in place; never post a second one. Format (the Support style, same as UD-29096 / UD-33213):

```
**Quotation: <key>**
The quote for the customization is **$<amount>**, and the ETA is 15–20 business days after payment is received.
**Customization Details:**   (customer-facing behaviour only)
**Limitations:**
**Needed from the customer before development:**   (only if there is something)
**Note:** The ETA is subject to the next Webgility release date and other priority work items; we will communicate the final ETA once the quote is accepted, based on the customer's priority. Please let us know if the customer is on RightWorks, ...
**Quotation Range:** $<low> to $<high>
**Quotation Valid:** 30 Days.
```

Rules (Krishna, UD-34047):
- **ETA caveat (Krishna, 2026-12-02, corrected twice):** the ETA is subject to the next Webgility release date and other priority work items, and the final ETA is communicated once the quote is accepted, based on the customer's priority. **It goes at the bottom, in the `Note:` paragraph, in front of the RightWorks sentence. Never as a separate line under the amount/ETA line** (I did that first and he corrected it).
- Customization Details describe what the customer sees. **Leave out internal behaviour such as "each order logs which mapping was applied".**
- Limitations always cover: the store/profile it applies to, the accounting software, individual vs consolidated posting, new postings only, orders only (no refunds/returns/payouts), customers/values must already exist in QuickBooks, hosting (Summit Hosting installs), and any spec the customer gave that is replaced.
- Name any customer question (exact customer names, rule precedence) under "Needed from the customer".

**Pricing:** pull comparables (JQL on past customization customer issues; the Jira fields are `Revenue Received` customfield_10130 and `Customization MRR` customfield_10113, which holds the whole account MRR and is unreliable, so prefer Krishna's revenue sheet). Team band from the feasibility skill: Simple (isolated change, 20–30 h) $800; Medium $850–$900; Complex $950–$1000. Reference quotes: UD-29096 CSV order-source customer $800 ($800–$1200), UD-32467 CSV tag customer $800 ($800–$1000), UD-33213 $800 ($800–$1000), UD-34047 CSV order-source customer $800 ($800–$1000). A change that reuses an existing CSV reader at one override point is Simple. Recommend an amount and range with one line of why; Krishna decides.

## 6. Finalize (only when Krishna says the quote is final)

In this order, each as soon as the previous succeeds:

1. **HubSpot note** on the customer's ticket: the same quotation text, top-level, associated to the ticket. **Do not include the Jira link or any internal key.** Keep the "Needed from the customer" paragraph. Note shape (Krishna, 2026-12-02):
   - **Top:** `Hello @<HubSpot ticket owner>, the customization/feature is feasible. Please find below the quote to share with the customer.` (say "customization" or "feature" to match the request; as posted on UD-34047: "Hello @Smita Sharma, the customization is feasible. ..."). The owner is `hubspot_owner_id` on the ticket (resolve the name with `search_owners`; UD-34047: 290011738 = Smita Sharma). Use a real mention span so they are notified: `<span data-mention-id="<ownerId>" data-mention-name="<Name>">@<Name></span>`.
   - **Then** the quotation text exactly as reviewed on Jira (including the ETA caveat inside the bottom `Note:`).
   - **Bottom:** `CC: @Sarthak Gupta, @Hitesh Devashrayee` as mention spans (Sarthak `99631245`, Hitesh `290044444`; same ids as in the earlier ticket notes). The Jira comment copy carries the quotation text only, without the greeting and CC. The HubSpot tool needs `discover_hubspot_schema` (NOTE writeAccess) first and a shown-and-approved table before the create; Krishna's "post it" is the approval once he has seen the exact text.
2. **Jira status** -> **WFC ( Quote Sent )** (transition id `331` on UD; confirm with `listJiraIssueTransitions`).
3. **HubSpot ticket stage** -> **In Negotiation**. Customization pipeline `112610070`, stage `200407059`; Pre-Sales Customization pipeline `864795282`, stage `1294068100`. Read the ticket's current `hs_pipeline` first. **The portal's validation rule requires `amount_quoted` and `estimated_delivery_days` on the same update** (the stage change alone is rejected). Krishna's rules (2026-12-02): `amount_quoted` = the exact quoted amount, which is also the **minimum (bottom) of the range** when the quote has one (quote $800, range $800 to $1000 -> `800`; corrected 2026-12-02, an earlier rule said the top of the range); `estimated_delivery_days` is a **string field**, so enter the ETA as written, e.g. `15–20 wd`. Set all three properties in one update, then read the ticket back to confirm. Worked example: UD-34047 ticket 51884876315 -> `hs_pipeline_stage=200407059`, `amount_quoted=800`, `estimated_delivery_days=15–20 wd`.

Then log it in the vault lane and say what was posted where. Stop. Waiting on the customer and Support: acceptance, payment, and any answers asked for. Implementation starts only after that, with `dev-customization-workflow`.

## Exceptions

- **Not feasible:** use the team skill's rejection format, no quote; ask Krishna before moving statuses.
- **A fix delivery or bug, not a customization:** this skill does not apply (`fix-delivery-note`).
- **HubSpot connector on the sandbox portal (242358684):** stop and tell Krishna to re-authorize it (see memory `self-review-apr-sep-2026-prompt1`); never post to the wrong portal.

Related: [[new-customer-issue-intake-plan-first]], `jira-workflow`, `cis-db-access`, `db-restore`, `fix-delivery-note`, `dev-customization-workflow`.
