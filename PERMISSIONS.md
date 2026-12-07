# Permissions

What a user agrees to when they connect an app in Rerun, what that lets a coworker do, and what we
deliberately leave out. **This is our policy, not a given: review it before you deploy, and adjust it to
yours.** Two places decide it, and they must agree:

| Lock | Where | What it does |
|---|---|---|
| **Permissions** (scopes) | Microsoft: `SCOPES` in `scripts/rerun-azure-apps.sh` (the app registration in your tenant). Google: the scopes of your OAuth client (`GMAIL-SETUP.md`) | What Microsoft or Google allows at all. A call outside them is refused by Microsoft or Google itself |
| **Tools** | `server/tools-off.txt` (Microsoft only; Gmail is Google's server, we cannot filter it) | What the MCP server offers the coworker. Some permissions cannot be narrowed (one permission covers both harmless and risky calls), so for those this is the only lock |

The Microsoft MCP server asks for its permissions at sign-in **from the tools that are enabled**: a tool
turned off in `server/tools-off.txt` also takes its permission out of the sign-in request, when no other enabled
tool needs it. Generated lists of what is left: [tools/ms365.md](tools/ms365.md), [tools/outlook.md](tools/outlook.md).

## Microsoft 365 and Outlook.com

Sign-in screen: **"Rerun Mail - Work"** (Microsoft 365, any organisation) or **"Rerun Mail - Personal"**
(Outlook.com, Hotmail, Live). Both delegated: a coworker acts only as the user who signed in, on that
user's own mailbox and calendar. Public clients (PKCE): no secret on any server.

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

### Switched off, and why

| Off | Why | Lock |
|---|---|---|
| Mail rules: create, change, delete | A rule keeps running after the conversation, unseen, and can forward or delete every incoming mail. One manipulated email read by a coworker would be enough to plant one. Coworkers can still list rules and propose one; a person creates it in Outlook | permission **and** tools |
| Mailbox settings: change; new categories | Same permission as rules (`MailboxSettings.ReadWrite`), so they go with it | permission **and** tools |
| Calendar sharing: create, change, remove | Gives someone else lasting access to the calendar, unseen | tools only (`Calendars.ReadWrite` also covers normal appointments) |
| Permanent delete (past Deleted Items) | Cannot be undone by the user. Normal delete stays: it goes to Deleted Items | tools only (`Mail.ReadWrite`) |
| Room settings (`update-place`) | Changes rooms for the whole organisation; only in the server's organisation mode, which we do not use | tools |

Destructive calls that remain (delete to Deleted Items, delete a folder or appointment) are refused unless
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
  consent to apps, or an admin approves "Rerun Mail - Work" for everyone. The sign-in screen marks the app
  as unverified until the publisher is verified in Entra ID (Microsoft Partner Network).

## Gmail

Sign-in screen: your own Google OAuth client (`GMAIL-SETUP.md`), Google's own MCP server. **Tested with a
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
