# Shared mailboxes in Rerun (Microsoft 365)

A coworker can read, draft and send in a shared mailbox, such as `info@yourcompany.com`.

**Add your shared mailbox, then sign in with your own account.** You never sign in as the shared
mailbox itself. Exchange decides whether you may open it. Rerun keeps no list of mailboxes and needs no change per mailbox.

**One account in Rerun = one mailbox.** Your own mailbox is one account. Each shared mailbox is
another account of the same Microsoft 365 app. The connection itself enforces it: an account for
`info@` can only open `info@`, and only sends as `info@`.

| You need | Who |
|---|---|
| Full Access to the shared mailbox (and Send As to send from it) | an Exchange admin, part A |
| The Microsoft 365 app in Rerun, once per mailbox | you, part B |
| Rerun's Microsoft app allowed for shared mailboxes, once per company | the Rerun operator, part C |

---

## A. Exchange: give yourself access (admin)

Being an admin, even a global admin, gives **no** access to a mailbox's mail. Every account
that should open it needs **Full Access** on that mailbox, including the admin's own.

1. Exchange admin center → **Recipients → Mailboxes** → the shared mailbox → **Delegation**.
2. **Read and manage (Full Access)** → **Edit** → add the account you will sign in to Rerun with.
3. Only if the coworker should **send** from it: **Send as** → add the same account.

   <!-- screenshot: Delegation tab, Send as (0) / Read and manage (Full Access) (1), names blurred. Add it as docs/img/shared-mailbox-delegation.png, then replace this comment with: ![Delegation of a shared mailbox](img/shared-mailbox-delegation.png) -->

4. **Wait 5–60 minutes.** Exchange takes that long to apply it.
5. **Check it** in a browser, signed in as that account: `https://outlook.cloud.microsoft/mail/<shared address>/`
   - the mailbox opens: done
   - `AccessDeniedException` / `BootResult: accessDenied`: not active yet, or not given
   - Send As: write a new mail, set **From** to the shared address and send it. If you get "You don't have
     permission to send messages from this mailbox", Send As is not active yet or was not given. Rerun shows the
     same as 403 `ErrorSendAsDenied`.

   <!-- screenshot: OWA AccessDeniedException page for a mailbox without access. Add it as docs/img/owa-access-denied.png, then replace this comment with: ![OWA AccessDeniedException page for a mailbox without access](img/owa-access-denied.png) -->

**PowerShell instead, without the mailbox appearing in Outlook desktop** (automapping off; this
changes nothing for Rerun). In Azure Cloud Shell (PowerShell) the Exchange module is already there; connect first:

```powershell
Connect-ExchangeOnline
Add-MailboxPermission -Identity info@yourcompany.com -User you@yourcompany.com -AccessRights FullAccess -AutoMapping $false
Add-RecipientPermission -Identity info@yourcompany.com -Trustee you@yourcompany.com -AccessRights SendAs   # only to send
```

Already given with automapping on? Remove it (`Remove-MailboxPermission … -AccessRights FullAccess`) and add it
again as above. See [Add-MailboxPermission](https://learn.microsoft.com/en-us/powershell/module/exchangepowershell/add-mailboxpermission).

**Time zone of the shared mailbox.** Nobody signs in to a shared mailbox, so it keeps the default time
zone (UTC): Outlook on the web shows its mail an hour or two off, and the coworker, which uses the
mailbox's time zone, may too. Set it once per shared mailbox:

```powershell
Set-MailboxRegionalConfiguration -Identity info@yourcompany.com -TimeZone "W. Europe Standard Time"
Get-MailboxRegionalConfiguration -Identity info@yourcompany.com | Format-List TimeZone,Language
```

Exchange Online has no tenant-wide default for this (the time zone in the admin center's organization
profile does not reach mailboxes), so every new mailbox starts without one. All mailboxes at once, only where no time zone is set yet (rooms and never-used accounts too; a time
zone someone chose is left alone):

```powershell
Get-Mailbox -ResultSize Unlimited | ForEach-Object {   # not Get-EXOMailbox: fails in Cloud Shell (Microsoft.OData.Core)
  if (-not (Get-MailboxRegionalConfiguration -Identity $_.PrimarySmtpAddress).TimeZone) {
    Set-MailboxRegionalConfiguration -Identity $_.PrimarySmtpAddress -TimeZone "W. Europe Standard Time"
    "set: $($_.PrimarySmtpAddress)"
  }
}
```

Run it again after creating mailboxes. Leave the language alone: setting it can rename the default folders (Inbox → "Postvak IN").
Not in Outlook on the web: its settings change *your own* mailbox, also when the shared one is open there.
The name is the Windows time zone name: `W. Europe Standard Time` (Amsterdam, Berlin), `GMT Standard Time` (London),
`Romance Standard Time` (Brussels, Paris).

---

## B. Rerun: add the mailbox (you)

In short: **type the shared mailbox address, then sign in with your own account.**

1. **Vault → Add → Apps → Microsoft 365.**
2. **Shared mailbox:** type **only the address** of the shared mailbox, e.g. `info@yourcompany.com`.
   - Nothing else: no name, no "Work", no spaces.
   - Its primary address, not an alias and not an address that only reaches it through a mail rule.
   - Empty = your **own** mailbox.

   <!-- screenshot: the form with "Shared mailbox (optional)" filled in and Connect. Add it as docs/img/rerun-shared-mailbox-field.png, then replace this comment with: ![The Shared mailbox field](img/rerun-shared-mailbox-field.png) -->

   > **This field cannot be changed later.** A typo, or another mailbox: delete the account and
   > add it again. Renaming the account (the pencil) does not change it.

3. **Connect.** Microsoft asks which account to use: pick **your own** account, the one that got Full
   Access in part A. Use **Use another account** if the right one is not listed. Never sign in as the
   shared mailbox itself.

   <!-- screenshot: Microsoft "Pick an account". Add it as docs/img/microsoft-pick-account.png, then replace this comment with: ![Pick your own account](img/microsoft-pick-account.png) -->

4. **Permissions requested:** accept. Leave **Consent on behalf of your organization** unticked,
   unless you are the admin and mean to approve it for everyone.

   <!-- screenshot: Permissions requested, with "Read mail you can access" etc. Add it as docs/img/microsoft-permissions.png, then replace this comment with: ![Permissions requested](img/microsoft-permissions.png) -->

5. **Name the account** with the pencil next to it, for example `info` or `info (company)`. Only you
   and the coworker see the name; the coworker uses it to choose between accounts.
6. **Coworkers:** switch on only the coworker(s) that should use this mailbox. Tip: a coworker that only
   needs one mailbox is easiest to follow.
7. **Check:** the account shows **Operational · 24 tools**. That is the shared-mailbox set.
   **74 tools** means the field was empty (your own mailbox).

   <!-- screenshot: account detail, Operational · 24 tools. Add it as docs/img/rerun-account-operational.png, then replace this comment with: ![A shared-mailbox account](img/rerun-account-operational.png) -->

---

## Using it

Ask the coworker in plain words, naming the mailbox if it has several: *"show the unread mail in info"*,
*"draft a reply to the last mail in info"*.

- **Reading and drafts** need Full Access. **Sending** also needs Send As (or Send on Behalf).
- Before it sends, the coworker shows the draft and asks for your yes.
- Sent mail lands in the **shared mailbox's own Sent Items**, where the whole team sees it, not in yours.
- **No deleting** in a shared mailbox: the Microsoft 365 server has no delete tool for it (mail, drafts or
  folders). The coworker **moves** instead: to a folder whose name ends in `_DELETE` (below), otherwise to
  Deleted Items. Removing folders is done in Outlook.
- An account for `info@` cannot touch your own mailbox or another shared mailbox, and cannot send as
  someone else. For your own mailbox, add Microsoft 365 once more with the field empty.

**All of part A and the folders below in one go** (Exchange admin, Azure Cloud Shell, PowerShell; upload
[scripts/new-shared-mailbox.ps1](../scripts/new-shared-mailbox.ps1) first). It creates the shared mailbox if needed, gives
Full Access (no automapping) and Send As, sets the time zone, and creates the `_DELETE` folders with their
retention tags. Safe to run again; pass yourself in `-Delegates`, Graph creates the folders as you:

```powershell
./new-shared-mailbox.ps1 -Address info@yourcompany.com -DisplayName "Info" -Delegates you@yourcompany.com, colleague@yourcompany.com
./new-shared-mailbox.ps1 -Address info@yourcompany.com -FoldersOnly     # later, if Full Access was not active yet
```

**Folders that empty themselves, by hand** (once per shared mailbox, in Outlook on the web, no admin needed):

1. Create folders such as `__1W_DELETE`, `__1M_DELETE`, `__1Y_DELETE` (under the Inbox or at the top).
   The name tells the coworker what it is: it moves mail to be deleted into a folder ending in `_DELETE`.
2. Right-click each folder → **Assign policy** → `1 Week Delete`, `1 Month Delete`, `1 Year Delete`
   (Exchange's standard tags; a tenant can add its own). Not listed? Add them under **Settings → Mail →
   Retention policies**.
3. Check that the tags are on the *shared* mailbox's folders, not your own:

   ```powershell
   Get-MailboxFolderStatistics info@yourcompany.com -FolderScope Inbox | Format-Table Name, DeletePolicy -AutoSize
   ```

The time counts from when a mail was **received**, not when it was moved: older mail goes at the next
run of Exchange's retention (up to about a week; `Start-ManagedFolderAssistant info@yourcompany.com` runs it
now). Deleted this way, mail can still be recovered for 14 days (Recoverable Items).

---

## When it does not work

| You see | Meaning | Do |
|---|---|---|
| The coworker cannot open the mailbox / "insufficient permissions" (Exchange: **404 ErrorFolderNotFound** or 403) | the account you signed in with has no Full Access, or it is not active yet | part A; wait up to an hour; check in OWA |
| Sending refused (ErrorSendAsDenied) | Full Access but no Send As | part A, step 3 |
| The coworker says the shared mailbox "is not an email address" | the field holds more than the address (e.g. `Work info@…`) | delete the account, add it again (part B) |
| 74 tools instead of 24 | the field was left empty: this is your own mailbox | delete, add again with the address |
| Every call fails, but OWA opens the mailbox | signed in with an account of **another company** (tenant) | delete, add again and pick the right account |
| 404 for weeks, OWA works | the address is an alias | use the mailbox's primary address, or its **User ID** from Exchange admin (may look like `G…@domain`) |

**Stop access:** remove the account in Rerun (Vault → the account → Delete), and/or remove Full Access /
Send As in Exchange. The Exchange side ends access everywhere, Outlook included.

---

## C. Once per company: allow shared mailboxes (Rerun operator)

Rerun's Microsoft Work app ("&lt;brand&gt; - Work", before brands "Rerun Mail - Work") needs the shared-mailbox permissions in each company's
Azure tenant that runs a Rerun server. An admin of that tenant runs, in **Azure Cloud Shell**:

```bash
bash rerun-azure-apps.sh run https://rerun.<domain>      # upload the current script first
```

Check the first line for the current version (`v2026-12-11.1` or later), and under "&lt;brand&gt; - Work":
`permissions added: Calendars.Read.Shared Mail.Read.Shared Mail.ReadWrite.Shared Mail.Send.Shared`
(or "unchanged" when done before). Existing return addresses are kept. A notice that the subscription "is not registered
to Microsoft.CloudShell Namespace" is harmless for this script (the session is temporary; nothing has to be kept). Details: [PERMISSIONS.md](../PERMISSIONS.md).

<!-- screenshot: Cloud Shell output, tenant and IDs blurred. Add it as docs/img/cloud-shell-azure-apps.png, then replace this comment with: ![Cloud Shell output](img/cloud-shell-azure-apps.png) -->
