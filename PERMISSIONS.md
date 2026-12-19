# Permissions

What a user agrees to when they connect an app in Rerun, what that lets a coworker do, and what we
deliberately leave out. **This is our policy, not a given: review it before you deploy, and adjust it to
yours.** Two places decide it, and they must agree:

| Lock | Where | What it does |
|---|---|---|
| **Permissions** (scopes) | Microsoft: `SCOPES` in `scripts/rerun-azure-apps.sh` (the app registration in your tenant). Google: the scopes of your OAuth client ([docs/gmail-setup.md](docs/gmail-setup.md)) | What Microsoft or Google allows at all. A call outside them is refused by Microsoft or Google itself |
| **Tools** | `server/tools-off.txt` (Microsoft only; Gmail is Google's server, we cannot filter it) | What the MCP server offers the coworker. Some permissions cannot be narrowed (one permission covers both harmless and risky calls), so for those this is the only lock |

The Microsoft MCP server asks for its permissions at sign-in **from the tools that are enabled**: a tool
turned off in `server/tools-off.txt` also takes its permission out of the sign-in request, when no other enabled
tool needs it. Generated lists of what is left: [tools/ms365.md](tools/ms365.md), [tools/outlook.md](tools/outlook.md).

## Microsoft 365 and Outlook.com

Sign-in screen: **"&lt;brand&gt; - Work"** (Microsoft 365, any organisation) or **"&lt;brand&gt; - Personal"**
(Outlook.com, Hotmail, Live), for example "Rerun Apps by example.com - Work". Both delegated: a coworker acts only as the user who signed in, on that
user's own mailbox and calendar, and (Work only) the shared mailboxes that user has in Exchange. Public clients (PKCE): no secret on any server.

| Permission | What it allows the coworker | In our policy |
|---|---|---|
| `User.Read` | See which account is connected | yes |
| `offline_access` | Stay connected without signing in again | yes |
| `Mail.Read` | Read and search mail, folders, attachments | yes |
| `Mail.ReadWrite` | Drafts, move, copy, flag, categorise, create folders, delete to Deleted Items. **Also** permanent delete | yes; permanent delete off (tools) |
| `Mail.Send` | Send, reply, forward, as the user | yes |
| `Calendars.Read` | Read calendars and appointments | yes |
| `Calendars.ReadWrite` | Create, change, cancel, accept appointments. **Also** share the calendar with others | yes; calendar sharing off (tools) |
| `MailboxSettings.Read` | Read time zone, working hours, out-of-office, mail rules | yes |
| `MailboxSettings.ReadWrite` | **Create mail rules** (forward, redirect, delete every incoming mail), change out-of-office and other settings, create categories | **no**, and its tools are off |
| `Mail.Read.Shared` | **Work only.** Read shared mailboxes the signed-in user has **Full Access** to in Exchange | yes |
| `Mail.ReadWrite.Shared` | **Work only.** Drafts, move, flag in those mailboxes | yes |
| `Mail.Send.Shared` | **Work only.** Send from those mailboxes, when the user has **Send As** or **Send on Behalf** in Exchange | yes |
| `Calendars.Read.Shared` | **Work only.** `find-meeting-times`: free/busy of the attendees when planning a meeting | yes |
| `Place.Read.All` | **Work only.** Rooms and room lists. Needs an admin's consent, so an ordinary user could not connect | **no**, its tools are off |

### Shared mailboxes (Microsoft 365 only)

Like Outlook's "Add account": in Rerun, add the Microsoft 365 app once per shared mailbox, enter the
mailbox address in **Shared mailbox** (only the address: the field cannot be changed later, and the
account's name is set separately with the pencil), then sign in with **your own** account. Rerun keeps no list of
mailboxes and nothing is set per mailbox here: Exchange decides on every call, from the delegation of
the account that signed in.

| In Exchange (per shared mailbox, for that account) | The coworker can |
|---|---|
| nothing | nothing: Exchange answers **404 `ErrorFolderNotFound`** (it hides the mailbox; sometimes 403 `ErrorAccessDenied`) |
| Full Access | read, search, drafts, move, flag; sending answers **403 `ErrorSendAsDenied`** (OWA: "You don't have permission to send messages from this mailbox"), also for up to an hour after Send As was added |
| + Send As or Send on Behalf | also send; the mail lands in the **shared mailbox's own Sent Items** |

- Being an admin gives no access: an admin needs Full Access on the mailbox like anyone else.
  Automapping (`-AutoMapping $false`) only affects Outlook desktop, not this.
- The Work container runs with `--org-mode`, which registers the shared-mailbox tools; the allow list
  still decides which tools exist and therefore which permissions the sign-in asks for. Shared
  calendars and the other organisation tools (users, presence, Teams) stay off.
- **One connection = one mailbox, enforced by the guard** (`server/guard.mjs`, container `rerun-mcp-ms365-work`
  in front of `rerun-mcp-ms365-work-server`). Rerun sends the account's mailbox field as `X-Rerun-Mailbox`
  on every call. The model is not trusted with this: in the first test (2026-12-11) it read the user's own
  inbox on a shared-mailbox connection, despite the skill, and reported it as the shared one.

  | Connection | Tools it sees | Refused |
  |---|---|---|
  | shared mailbox filled in | only `*-shared-mailbox-*` and `get-current-user` | any other tool; a `userId` other than that mailbox (it is filled in); `from`/`sender` other than that mailbox |
  | empty (own mailbox) | all except `*-shared-mailbox-*` | the shared tools; any `from`/`sender` (closes "send as another mailbox via Send As", which would otherwise leave as that mailbox and be stored only in the user's own Sent Items) |
  | field not an email address | the shared tools and `get-current-user` (so the coworker can report the problem) | every call except `get-current-user`, with the reason: delete the account and add it again with only the address |

  A refusal comes back to the coworker as a tool error with the reason; the guard logs it
  (`docker logs rerun-mcp-ms365-work`, event `guard.refused`). Outlook.com has no guard (no shared mailboxes).

### Switched off, and why

| Off | Why | Lock |
|---|---|---|
| Mail rules: create, change, delete | A rule keeps running after the conversation, unseen, and can forward or delete every incoming mail. One manipulated email read by a coworker would be enough to plant one. Coworkers can still list rules and propose one; a person creates it in Outlook | permission **and** tools |
| Mailbox settings: change; new categories | Same permission as rules (`MailboxSettings.ReadWrite`), so they go with it | permission **and** tools |
| Calendar sharing: create, change, remove | Gives someone else lasting access to the calendar, unseen | tools only (`Calendars.ReadWrite` also covers normal appointments) |
| Permanent delete (past Deleted Items) | Cannot be undone by the user. Normal delete stays: it goes to Deleted Items | tools only (`Mail.ReadWrite`) |
| Every other delete: folders, appointments, calendars, attachments, inbox overrides | A deleted folder takes its mail with it, a deleted calendar its appointments. A coworker moves mail to a folder ("To delete") or cancels or declines a meeting; a person deletes. `delete-mail-message` stays: it is a move to Deleted Items, not a delete | `--no-delete` on both servers (`server/docker-compose.yml`, since ms-365-mcp-server 0.207.0): no tool that sends an HTTP DELETE, nor `$batch` |
| Rooms (`update-place`, and reading rooms: `list-rooms`, `get-room`, ...) | Changing rooms affects the whole organisation, and reading them needs `Place.Read.All` (admin consent). They exist only in organisation mode, which the Work container runs in for shared mailboxes | tools |

Destructive calls that remain (delete a mail to Deleted Items, cancel a meeting, send) are refused unless
the call carries `confirm: true` (`MS365_MCP_REQUIRE_CONFIRM` in `docker-compose.yml`). That is a soft
lock: the model sets it itself after asking the user.

### Changing the policy

- **Turn a tool on or off:** edit `server/tools-off.txt`, then `bash scripts/deploy.sh <server> run` for each server and
  `bash scripts/tools-doc.sh` (commit the regenerated `tools/`). The build stops if a name in `server/tools-off.txt` is
  not in the server any more (renamed after a version bump): nothing comes back unnoticed.
- **Add or remove a permission:** edit `SCOPES` in `scripts/rerun-azure-apps.sh`, then `bash scripts/rerun-azure-apps.sh run`
  in Azure Cloud Shell. Turning tools back on that need a permission you removed only works after adding it
  here too. Users who signed in before keep their old consent until they sign in again or remove the app
  (Microsoft account: account.microsoft.com, Privacy, Apps and services; organisation: Enterprise
  applications in Entra ID).
- **Organisation admins:** a work account may only connect when the user's organisation allows users to
  consent to apps, or an admin approves "&lt;brand&gt; - Work" for everyone: the link and the permissions are on
  `<RERUN_APP_URL>/legal/admin.html`, which the server serves for exactly that. The sign-in screen marks the app
  as unverified until the publisher is verified in Entra ID (Microsoft AI Cloud Partner Program ID).

## Gmail

Sign-in screen: your own Google OAuth client ([docs/gmail-setup.md](docs/gmail-setup.md)), Google's own MCP server. **Tested with a
personal Google account only** (sign-in, creating a draft). Google Workspace accounts are not tested, and we do
not use Gmail for our own mail: check it on your own account before you rely on it.

| Permission | What it allows the coworker | In our policy |
|---|---|---|
| `gmail.readonly` | Read and search mail and threads | yes |
| `gmail.compose` | Create and change drafts (and, by Google's definition, send them, but Google's server has no send tool) | yes |
| `gmail.modify` | Labels, trash, spam | **no** |
| `gmail.settings.basic` | **Filters** (archive, trash, mark read every matching mail, unseen, like Outlook rules) | **no** |

Google's server lists 25 tools ([tools/gmail.md](tools/gmail.md)), including labels, trash, spam and
filters. With only `gmail.readonly` and `gmail.compose`, Google should refuse those calls; we have not
verified that. Before you add a scope to the client, read what it opens up: there is no tool filter on our
side for Gmail, so the scopes are the only lock.
