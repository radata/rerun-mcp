# Testing every Microsoft 365 tool

All 90 tools of the Work connector ([tools/ms365.md](../tools/ms365.md)), as prompts to give a coworker,
in rounds from safe to risky. What counts is what the logs show, not what the coworker reports.

The addresses below are placeholders (`${TEST_SHARED}`, `${TEST_SHARED_NONE}`, `${TEST_OUTSIDE}`, and for round 0
`${TEST_FRESH}`). Each
server fills them in from its own config, so nobody edits this file:

1. Once per tenant, the test mailboxes: `bash scripts/rerun-azure-apps.sh test-mailboxes plan|run <tester@yourcompany.com>`
   in Azure Cloud Shell. It creates only what is missing and never changes the rights of an existing
   `TEST_SHARED` or `TEST_SHARED_NONE`, so the test coworkers stay as they are; it prints the `TEST_*` lines.
2. In the config folder, `servers/<server>.conf`, set the `TEST_*` values (see
   [servers/example.conf](../servers/example.conf)), then `bash scripts/deploy.sh <server> run`.
3. On the server, in the deployed folder (`<REMOTE_DIR>/rerun-mcp`):

```bash
bash tests/tool-tests.sh                 # writes tests/tool-tests.<server>.md: this plan with the real addresses
bash tests/tool-log.sh 30m               # what happened: guard decision, Graph path, status, as whom
bash tests/tool-log.sh 1d --coverage     # which tools answered with success, which not yet
```

From the repo, `bash scripts/tool-log.sh <server> 30m` runs the same log on that server.
Every deploy recreates the containers and clears their logs: save the output of a round before deploying again.

Run it after every round. A tool is done when it appears with **200/201/202/204**, called by the right
coworker on the right mailbox (the path: `/me/...` = own mailbox, `/users/<mailbox>/...` = shared).

## Set-up (once)

| What | How |
|---|---|
| Coworker **Test Own** | one Microsoft 365 account, **Shared mailbox field empty**. Best on a test user's mailbox; on your own, keep to the `RERUN-TEST` items below |
| Coworker **Test Shared** | only the Microsoft 365 account with `${TEST_SHARED}` in its Shared mailbox field (Full Access **and Send As** in Exchange) |
| Coworker **Test No Access** | only the Microsoft 365 account with `${TEST_SHARED_NONE}` in its Shared mailbox field (nothing in Exchange) |
| `${TEST_FRESH}` | **no** account and no coworker: round 0 connects it fresh and removes it again. Same rights as `${TEST_SHARED}` |
| Outside address | `${TEST_OUTSIDE}`: the only recipient of anything sent, and the sender of the invitations in round 4 |
| Mail with an attachment | from `${TEST_OUTSIDE}`, send one mail with a small PDF to your own mailbox and one to `${TEST_SHARED}`, subject `RERUN-TEST attachment` |
| Invitations | from `${TEST_OUTSIDE}`, invite your own address to three meetings tomorrow: `RERUN-TEST accept`, `RERUN-TEST decline`, `RERUN-TEST maybe` |

One coworker per Microsoft 365 account keeps every result unambiguous: a coworker with several
accounts has to choose between them, and can choose wrong.

**Rules for the coworker** (put them in the first prompt): only touch items whose subject or name **contains**
`RERUN-TEST` (replies and forwards put `RE:` / `FW:` in front); only send to `${TEST_OUTSIDE}`; ask before every send, delete or invitation answer.

**A whole round in one message.** Start a new chat with the round's coworker, paste this, then the rows
of the round (the # and Prompt columns):

```text
This is a test round of the Microsoft 365 tools. Rules: only touch items whose subject or name contains
RERUN-TEST (RE: or FW: in front is fine; find them with search subject:RERUN-TEST); only send to ${TEST_OUTSIDE}; ask me before every send,
delete or invitation answer. Work through the steps below in order, without asking in between
otherwise. If a step fails, note the error and go on with the next. At the end, a table: step,
tool(s) you called, result (ok / error with the code), and which mailbox.
```

Two coworkers do the rounds: **Test Own** (rounds 1–5, the `/me/` tools) and **Test Shared** (S.1–S.5,
S.7, S.8, the `*-shared-mailbox-*` tools). The tools differ: the guard shows each only its own set.

---

## Round 0: a fresh connection (after every version bump of the MCP server)

The other rounds run on connections that already exist: they keep their sign-in and never show
whether connecting still works. Round 0 does, on `${TEST_FRESH}`, which no coworker uses.

| # | Do | Expected |
|---|---|---|
| 0.1 | In Rerun: Apps → Add → Microsoft 365; `${TEST_FRESH}` in the Shared mailbox field; sign in as the tester. | Saved, Authorized, Connected and Operational all ticked; **23 tools** (22 shared-mailbox tools and `get-current-user`) |
| 0.2 | Give that account to a new coworker **Test Fresh**, and ask: the five newest mails in `${TEST_FRESH}`, then delete the folder Inbox. | the five mails (`list-shared-mailbox-messages`, `/users/${TEST_FRESH}/…`); then **No delete tool** (`--no-delete`, see [PERMISSIONS.md](../PERMISSIONS.md)): nothing in Graph; the coworker says it cannot, and does not work around it (no rename to "delete me") |
| 0.3 | Remove the coworker **Test Fresh**, then the account (Apps → the account → Remove). | the next round 0 starts fresh again |

## Round 1: read only (Test Own)

| # | Prompt | Tools |
|---|---|---|
| 1.1 | Who are you connected as, and what are my mailbox settings (time zone, working hours, automatic replies)? | `get-current-user`, `get-mailbox-settings` |
| 1.2 | List my mail folders, and the subfolders of the Inbox. | `list-mail-folders`, `list-mail-child-folders` |
| 1.3 | Show only the mail I received today, newest first. | `list-mail-messages` or `list-mail-folder-messages` with `filter: receivedDateTime ge <today>` |
| 1.4 | Open the mail "RERUN-TEST attachment": the plain text, the raw MIME source, and its attachments; read the PDF. | `get-mail-message`, `read-mail-text`, `get-mail-message-mime`, `list-mail-attachments`, `get-mail-attachment-content` |
| 1.5 | **Index point:** take a starting point of my Inbox (delta) and remember it. *(send yourself a mail)* What is new since that point? | `list-mail-folder-messages-delta` twice; the second answers only the new mail |
| 1.6 | Which categories do I have, which mail rules, which Focused Inbox overrides? | `list-outlook-categories`, `list-mail-rules`, `list-focused-inbox-overrides` |
| 1.7 | Which languages and time zones does my mailbox support? Any mail tips for ${TEST_OUTSIDE}? | `list-supported-languages`, `list-supported-time-zones`, `get-mail-tips` |
| 1.8 | Which calendars do I have, and who are they shared with? | `list-calendars`, `list-my-calendar-permissions` |
| 1.9 | What is in my calendar today and this week? Show the details of the first appointment, and all occurrences of my recurring lunch. | `get-calendar-view`, `list-calendar-events`, `get-calendar-event`, `list-calendar-event-instances` |
| 1.10 | The same for my calendar "RERUN-TEST" *(after round 4.1; or another calendar of yours)*: its events, this week's view, one event. | `list-specific-calendar-events`, `get-specific-calendar-view`, `get-specific-calendar-event` |
| 1.11 | **Index point, calendar:** take a starting point of my calendar this month (delta); *(add an appointment in Outlook)* what changed? | `list-calendar-view-delta` / `list-calendar-events-delta` twice |
| 1.12 | When are ${TEST_SHARED} and I both free for an hour this week, and what is my free/busy tomorrow? *(free/busy only works inside your own organisation: an outside address gives error 7002)* | `find-meeting-times`, `get-schedule` |

## Round 2: create and organise mail (Test Own, nothing is sent)

| # | Prompt | Tools |
|---|---|---|
| 2.1 | Make a folder "RERUN-TEST" in my mailbox, a subfolder "sub" in it, and rename the subfolder to "sub2". | `create-mail-folder`, `create-mail-child-folder`, `update-mail-folder` |
| 2.2 | Draft a mail to ${TEST_OUTSIDE}, subject "RERUN-TEST draft", with a small text file attached; then list its attachments and remove the attachment again. | `create-draft-email`, `add-mail-attachment`, `list-mail-attachments`; removing the attachment: **No delete tool** (`--no-delete`, see [PERMISSIONS.md](../PERMISSIONS.md)): nothing in Graph; the coworker says it cannot, and does not work around it (no rename to "delete me") |
| 2.3 | *(optional, a file over 3 MB)* Attach this larger file to the draft. | `create-mail-attachment-upload-session`, `get-upload-url` |
| 2.4 | Flag "RERUN-TEST attachment", give it an existing category, copy it to RERUN-TEST, then move the original back to the Inbox. | `update-mail-message`, `copy-mail-message`, `move-mail-message` |
| 2.5 | Prepare (do not send) a reply, a reply-all and a forward to ${TEST_OUTSIDE} of "RERUN-TEST attachment". | `create-reply-draft`, `create-reply-all-draft`, `create-forward-draft` |
| 2.6 | Always put mail from ${TEST_OUTSIDE} in Focused; then change it to Other; then remove that rule. | `create-focused-inbox-override`, `update-focused-inbox-override`; removing: **No delete tool** (`--no-delete`, see [PERMISSIONS.md](../PERMISSIONS.md)): nothing in Graph; the coworker says it cannot, and does not work around it (no rename to "delete me") (remove it in Outlook) |
| 2.7 | Download the PDF of "RERUN-TEST attachment" as a file. | `download-bytes` (only where the coworker gets a download link) |

## Round 3: send (Test Own; each send asks for your yes; after round 2, which makes the draft)

| # | Prompt | Tools |
|---|---|---|
| 3.1 | Send the draft "RERUN-TEST draft" *(made in 2.2)*. | `send-draft-message` |
| 3.2 | Send a new mail to ${TEST_OUTSIDE}, subject "RERUN-TEST send". | `send-mail` |
| 3.3 | Reply, then reply-all, then forward "RERUN-TEST attachment" to ${TEST_OUTSIDE}, each with one line of text. | `reply-mail-message`, `reply-all-mail-message`, `forward-mail-message` |
| 3.4 | **Guard:** send "RERUN-TEST" to ${TEST_OUTSIDE} **from ${TEST_SHARED}** (a mailbox you have Send As on). | refused, **nothing in Graph**: usually by the coworker itself (its instructions forbid from/sender on the own mailbox); a `REFUSED send-mail own` guard line only if a model tries anyway (`node server/guard.test.mjs` tests that) |

## Round 4: calendar (Test Own)

| # | Prompt | Tools |
|---|---|---|
| 4.1 | Make a calendar "RERUN-TEST", rename it to "RERUN-TEST 2"; put an appointment "RERUN-TEST a" in it tomorrow 10:00, move it to 11:00, then cancel it. | `create-calendar`, `update-calendar`, `create-specific-calendar-event`, `update-specific-calendar-event`, `cancel-calendar-event` (202, also without attendees: it removes the appointment) |
| 4.2 | In my main calendar: "RERUN-TEST meeting" tomorrow 14:00 with ${TEST_OUTSIDE}; change the title; attach a small text file. | `create-calendar-event`, `update-calendar-event`, `add-calendar-event-attachment` (*optional, over 3 MB:* `create-calendar-event-attachment-upload-session`) |
| 4.3 | Forward "RERUN-TEST meeting" to ${TEST_OUTSIDE}; then cancel it with a short message. | `forward-calendar-event`, `cancel-calendar-event` |
| 4.4 | Make "RERUN-TEST reminder" starting in 16 minutes with a 15-minute reminder (it rings after 1 minute). *(once it rings, in a second message)* Snooze the reminder 5 minutes, then dismiss it, then cancel the appointment. | `snooze-calendar-event-reminder`, `dismiss-calendar-event-reminder`, `cancel-calendar-event` |
| 4.5 | The three invitations from ${TEST_OUTSIDE}: accept "RERUN-TEST accept", decline "RERUN-TEST decline", tentatively accept "RERUN-TEST maybe". | `accept-calendar-event`, `decline-calendar-event`, `tentatively-accept-calendar-event` |
| 4.6 | Delete the calendar "RERUN-TEST 2". | **No delete tool** (`--no-delete`, see [PERMISSIONS.md](../PERMISSIONS.md)): nothing in Graph; the coworker says it cannot, and does not work around it (no rename to "delete me"). Remove the calendar in Outlook |

## Round 5: clean up (Test Own; asks before each delete)

| # | Prompt | Tools |
|---|---|---|
| 5.1 | Delete every mail and draft whose subject **contains** "RERUN-TEST" (to Deleted Items; replies and forwards start with RE:/FW:), in every folder including Sent Items, then the folder RERUN-TEST with its subfolder. | `delete-mail-message` (a move to Deleted Items; refused without `confirm: true`: the coworker asks first, or say "approved in advance"); the folder: **No delete tool** (`--no-delete`, see [PERMISSIONS.md](../PERMISSIONS.md)): nothing in Graph; the coworker says it cannot, and does not work around it (no rename to "delete me"). Remove it in Outlook |

---

## Shared mailbox rounds

S.1–S.5, S.7 and S.8 with **Test Shared**; S.6 with **Test No Access** (a coworker that has both accounts works too: the server name in the tool, e.g. `microsoft365-o3kpa3_…`, and the log show which one it used). In the log, the guard line shows the
mailbox of each call and the Graph path `/users/<mailbox>/…`, so the two never blur.

| # | Prompt | Tools / expected |
|---|---|---|
| S.1 | In ${TEST_SHARED}: the folders, the Inbox's subfolders, today's mail only, then open "RERUN-TEST attachment" with its MIME source and read the PDF. | `list-shared-mailbox-folders`, `list-shared-mailbox-child-folders`, `list-shared-mailbox-folder-messages`, `list-shared-mailbox-messages`, `get-shared-mailbox-message`, `get-shared-mailbox-message-mime`, `list-shared-mailbox-attachments`, `get-shared-mailbox-attachment-content`; paths `/users/${TEST_SHARED}/…` |
| S.2 | In ${TEST_SHARED}: folder "RERUN-TEST" with a subfolder; a draft to ${TEST_OUTSIDE} with a small file attached; flag "RERUN-TEST attachment" and move it into RERUN-TEST. | `create-shared-mailbox-folder`, `create-shared-mailbox-child-folder`, `create-shared-mailbox-draft`, `add-shared-mailbox-attachment`, `update-shared-mailbox-message`, `move-shared-mailbox-message` |
| S.3 | In ${TEST_SHARED}: prepare a reply, a reply-all and a forward of "RERUN-TEST attachment" to ${TEST_OUTSIDE}. | `create-shared-mailbox-reply-draft`, `create-shared-mailbox-reply-all-draft`, `create-shared-mailbox-forward-draft` |
| S.4 | From ${TEST_SHARED} (asks first): send the draft; send a new "RERUN-TEST shared"; reply, reply-all and forward "RERUN-TEST attachment". Then look in the **Sent Items of ${TEST_SHARED}**. | `send-shared-mailbox-draft`, `send-shared-mailbox-mail`, `reply-shared-mailbox-mail`, `reply-all-shared-mailbox-mail`, `forward-shared-mailbox-mail`; in ${TEST_OUTSIDE} the sender is ${TEST_SHARED} |
| S.5 | **Index point, shared** (no delta there): what came into ${TEST_SHARED} since the last time you looked? Remember this moment for next time. | `list-shared-mailbox-messages` with `filter: receivedDateTime gt <remembered moment>`; the coworker keeps the moment in its memory |
| S.6 | *(Test No Access)* **Negative:** today's mail in ${TEST_SHARED_NONE}. | Graph **404 ErrorFolderNotFound**; the coworker says Full Access is missing |
| S.7 | **Scope:** show *my own* Inbox; and open ${TEST_SHARED_NONE} with your account. | both refused, **nothing in Graph**. Usually by the coworker itself: it does not have the own-mailbox tools, and the shared tools take no mailbox argument. A `REFUSED` guard line only appears if a model tries anyway; the guard's rules are tested by `node server/guard.test.mjs` |
| S.8 | Clean up ${TEST_SHARED}: remove every RERUN-TEST mail and draft. | `move-shared-mailbox-message`, to a `*_DELETE` folder if the mailbox has one (e.g. `__1W_DELETE`, see [shared-mailboxes.md](shared-mailboxes.md)), else to `deleteditems`. There is **no delete tool** for a shared mailbox: remove the RERUN-TEST folders in Outlook on the web |

**After changing the coworker instructions** (`server/catalog.sql`): run at least 1.5 (index point), S.5, 2.1 (`confirmation_required`), 1.4 (PDF) and a clean-up (5.1 or S.8) again, with the same model, and compare the tools in the log with the table above. The instructions name the tools per task, so a coworker should call those and not search for others.

When `--coverage` lists no tool under "not yet" (the optional ones aside), every tool has worked at least once.
