-- Rerun's app catalog (public.services) on this server: our own Microsoft apps in,
-- the apps that only connect through an intermediary (Composio, Rerun's hub) out. Run by `mcp-apps.sh run`; re-runnable.
-- psql variables (set by mcp-apps.sh): app_url (Rerun, for the logo: the tiles show an
-- image only for a full https URL), work_url, personal_url (empty = skip that app),
-- gmail (on = add Gmail: set when RERUN_ENV_FILE has RERUN_GMAIL_MCP_CLIENT_ID).

begin;

-- 1. Microsoft 365 (work and school accounts)
insert into public.services (slug, name, category, summary, icon, manifest, enabled, verified)
select 'microsoft-365', 'Microsoft 365', 'productivity',
       'Read, write and send Outlook mail and manage the calendar of a work or school account.',
       :'app_url' || '/services/microsoft.png',
       jsonb_build_object(
         'name', 'Microsoft 365',
         'slug', 'microsoft-365',
         'category', 'productivity',
         'summary', 'Read, write and send Outlook mail and manage the calendar of a work or school account.',
         'description', 'Your Microsoft 365 mailbox and calendar (work or school account), or a shared mailbox you have access to, through our own server. You sign in with Microsoft; the sign-in stays between you, Microsoft and this Rerun. One account per mailbox: add the app again for each shared mailbox.',
         'authMethods', jsonb_build_array(jsonb_build_object(
           'id', 'oauth', 'kind', 'oauth', 'label', 'Sign in with Microsoft', 'recommended', true,
           -- Like Outlook's "Add account": first the mailbox, then sign in as yourself. Exchange decides
           -- per call (Full Access, Send As); the skill below tells the coworker which mailbox this is.
           'inputs', jsonb_build_array(jsonb_build_object(
             'key', 'MAILBOX', 'label', 'Shared mailbox (optional)', 'type', 'text', 'required', false, 'secret', false,
             'placeholder', 'info@yourcompany.com',
             'help', 'Only the mailbox address (its primary address, not an alias), nothing else; leave empty for your own mailbox. Then sign in with **your own** account (Use another account), not the shared one. Name the account afterwards with the pencil. This field cannot be changed later: delete the account and add it again.')),
           'envKeys', '[]'::jsonb,
           'mcpServers', jsonb_build_array(jsonb_build_object(
             'name', 'microsoft365', 'transport', 'http', 'url', :'work_url' || '/mcp',
             -- The guard in front of the server (guard.mjs) holds the connection to this mailbox.
             'oauth', '{}'::jsonb, 'headers', jsonb_build_object('X-Rerun-Mailbox', '${input.MAILBOX}'),
             'env', '{}'::jsonb, 'args', '[]'::jsonb)))),
         'skills', jsonb_build_array(jsonb_build_object(
           'name', 'microsoft-365-mail', 'description', 'How to use the Microsoft 365 mail and calendar tools',
           'body', E'# Microsoft 365 mail and calendar\n\nThis account works on one mailbox: `${input.MAILBOX}` if a shared mailbox is named there, otherwise the signed-in user\'s own mailbox. The connection itself holds it to that mailbox: it only offers the tools for it.\n\n## A shared mailbox (named above)\n\n- Use the *-shared-mailbox-* tools (`list-shared-mailbox-messages`, `get-shared-mailbox-message`, `create-shared-mailbox-draft`, `send-shared-mailbox-mail`, `reply-shared-mailbox-mail`, ...). They have no mailbox argument: the connection fills it in. Leave `from` and `sender` out too: the mail leaves as the shared mailbox and lands in its own Sent Items, where the team sees it.\n- 404 ErrorFolderNotFound (Exchange hides a mailbox the account may not open), 403 or ErrorAccessDenied: the signed-in account lacks Full Access (reading, drafts) or Send As / Send on Behalf (sending; 403 ErrorSendAsDenied) in Exchange, or it was given only recently (Exchange takes up to an hour). Tell the user exactly that; there is no other route.\n- Deleting: there is no delete tool for a shared mailbox. To remove mail or drafts, move them: to a folder whose name ends in `_DELETE` if the mailbox has one (e.g. `__1W_DELETE`, `__1M_DELETE`: Exchange deletes their content that long after it was received), otherwise to Deleted Items (`deleteditems`). Say where you moved it. Removing folders is done by the user in Outlook.\n- Another shared mailbox: only through its own Microsoft 365 account in Rerun.\n\n## The user\'s own mailbox (nothing named above)\n\n- Use the normal mail and calendar tools. Never set `from` or `sender`: sending as another address is refused here.\n\n## Practical (tested)\n\n- Tools per task, so you need not search for them. Own mailbox: read `list-mail-messages`, `list-mail-folder-messages`, `get-mail-message`, `read-mail-text`; write `create-draft-email`, `send-draft-message`, `send-mail`, `reply-mail-message`, `reply-all-mail-message`, `forward-mail-message` (prepare only: `create-reply-draft`, `create-reply-all-draft`, `create-forward-draft`); organise `update-mail-message` (flag, categories, read), `move-mail-message`, `copy-mail-message`, `create-mail-folder`, `delete-mail-message`. Shared mailbox: the same jobs with `-shared-mailbox-` in the name (`list-shared-mailbox-messages`, `get-shared-mailbox-message`, `create-shared-mailbox-draft`, `send-shared-mailbox-draft`, `send-shared-mailbox-mail`, `reply-shared-mailbox-mail`, `forward-shared-mailbox-mail`, `update-shared-mailbox-message`, `move-shared-mailbox-message`, `create-shared-mailbox-folder`).\n- Finding mail by subject: `search` with `subject:<word>` (KQL; it matches the word anywhere in the subject, so RE: and FW: replies are found too). Do not use a startswith filter for that, and do not combine `search` with `filter` or `orderby`.\n- What is new since last time. Own mailbox: call `list-mail-folder-messages-delta` (mailFolder-id `inbox`) once and keep the `@odata.deltaLink` it returns (in memory); next time pass that link as `token`: only what changed comes back. Calendar: `list-calendar-view-delta` the same way (startDateTime and endDateTime on the first call only). Shared mailbox (no delta): `list-shared-mailbox-messages` with filter `receivedDateTime gt <moment>`, and remember the moment of this check.\n- `confirmation_required`: the tool changes user data. Once the user has said yes (or the task approves it), call the same tool again with `confirm: true`.\n- Attachments: `get-mail-attachment-content` / `get-shared-mailbox-attachment-content` return the file itself (encoded), not text. To read a PDF, decode it in your shell with `python3` (there is no `python`) and tools already installed; do not install packages from the internet unless the user allows it. Files over 3 MB go through `create-mail-attachment-upload-session` (calendar: `create-calendar-event-attachment-upload-session`), uploaded in parts to the returned link.\n- Calendar (own mailbox only; a shared-mailbox account has none): the user\'s calendar is `get-calendar-view`, `list-calendar-events`, `get-calendar-event`, `create-calendar-event`, `update-calendar-event`, `delete-calendar-event`; the `*-specific-calendar-*` tools are for their other calendars (`list-calendars`). Answering an invitation (`accept-calendar-event`, `decline-calendar-event`, `tentatively-accept-calendar-event`) sends a reply to the organiser.\n- Free/busy (`get-schedule`, `find-meeting-times`) only works for people in the same organisation; an outside address gives error 7002. Say so instead of guessing.\n\n## Always\n\n- When you report, say which mailbox you read (the one above, or the signed-in user\'s own: get-current-user tells whose).\n- Before sending mail or accepting, declining or creating a meeting on someone\'s behalf, show the draft and ask for a yes, unless the task says to send without asking.\n- Prefer a draft when the user only asked to prepare a message.\n- Times: use the mailbox time zone.'))),
       true, true
where :'work_url' <> ''
on conflict (slug) do update
   set name = excluded.name, category = excluded.category, summary = excluded.summary,
       icon = excluded.icon, manifest = excluded.manifest, enabled = true, updated_at = now();

-- 2. Outlook.com (personal Microsoft accounts)
insert into public.services (slug, name, category, summary, icon, manifest, enabled, verified)
select 'outlook-com', 'Outlook.com', 'productivity',
       'Read, write and send mail and manage the calendar of a personal Microsoft account (Outlook.com, Hotmail, Live).',
       :'app_url' || '/services/outlook.png',
       jsonb_build_object(
         'name', 'Outlook.com',
         'slug', 'outlook-com',
         'category', 'productivity',
         'summary', 'Read, write and send mail and manage the calendar of a personal Microsoft account (Outlook.com, Hotmail, Live).',
         'description', 'Your personal Outlook.com mailbox and calendar, through our own server. You sign in with Microsoft; the sign-in stays between you, Microsoft and this Rerun.',
         'authMethods', jsonb_build_array(jsonb_build_object(
           'id', 'oauth', 'kind', 'oauth', 'label', 'Sign in with Microsoft', 'recommended', true,
           'inputs', '[]'::jsonb, 'envKeys', '[]'::jsonb,
           'mcpServers', jsonb_build_array(jsonb_build_object(
             'name', 'outlookcom', 'transport', 'http', 'url', :'personal_url' || '/mcp',
             'oauth', '{}'::jsonb, 'headers', '{}'::jsonb, 'env', '{}'::jsonb, 'args', '[]'::jsonb)))),
         'skills', jsonb_build_array(jsonb_build_object(
           'name', 'outlook-com-mail', 'description', 'How to use the Outlook.com mail and calendar tools',
           'body', E'# Outlook.com mail and calendar\n\nUse these tools to search, read and draft mail and to read and plan calendar events of the signed-in personal account.\n\n- Before sending mail or accepting, declining or creating a meeting on someone\'s behalf, show the draft and ask for a yes, unless the task says to send without asking.\n- Prefer a draft (create-draft-email) when the user only asked to prepare a message.\n\n## Practical (tested)\n\n- Tools per task: read `list-mail-messages`, `list-mail-folder-messages`, `get-mail-message`, `read-mail-text`; write `create-draft-email`, `send-draft-message`, `send-mail`, `reply-mail-message`, `forward-mail-message`; organise `update-mail-message`, `move-mail-message`, `create-mail-folder`; calendar `get-calendar-view`, `list-calendar-events`, `create-calendar-event`, `update-calendar-event` (`*-specific-calendar-*` for the user\'s other calendars).\n- Finding mail by subject: `search` with `subject:<word>` (matches anywhere in the subject, RE:/FW: included); not together with `filter` or `orderby`.\n- What is new since last time: `list-mail-folder-messages-delta` (mailFolder-id `inbox`) once, keep the `@odata.deltaLink`, next time pass it as `token`.\n- `confirmation_required`: after the user\'s yes (or the task\'s approval), call the same tool again with `confirm: true`.\n- Attachments come back as the file itself (encoded); read a PDF in your shell with `python3` and what is installed; no packages from the internet unless the user allows it.'))),
       true, true
where :'personal_url' <> ''
on conflict (slug) do update
   set name = excluded.name, category = excluded.category, summary = excluded.summary,
       icon = excluded.icon, manifest = excluded.manifest, enabled = true, updated_at = now();

-- 3. Gmail (personal Google accounts), Google's own MCP server: no container of ours.
-- /mcp/v1self: Google's toolset for apps that cannot show its "approve sending" forms. Read,
-- search, drafts; no send, reply or forward (you send the draft yourself in Gmail).
-- Sign-in: our OAuth client (RERUN_GMAIL_MCP_CLIENT_* in Rerun's env file, RERUN_ENV_FILE).
insert into public.services (slug, name, category, summary, icon, manifest, enabled, verified)
select 'gmail-personal', 'Gmail', 'productivity',
       'Read and search mail and prepare drafts in a personal Gmail account. You send the drafts yourself.',
       :'app_url' || '/services/gmail.svg',
       jsonb_build_object(
         'name', 'Gmail',
         'slug', 'gmail-personal',
         'category', 'productivity',
         'summary', 'Read and search mail and prepare drafts in a personal Gmail account. You send the drafts yourself.',
         'description', 'Your Gmail mailbox through Google''s own MCP server. You sign in with Google; the coworker can read mail and write drafts, but never send: you check and send each draft in Gmail.',
         'authMethods', jsonb_build_array(jsonb_build_object(
           'id', 'oauth', 'kind', 'oauth', 'label', 'Sign in with Google', 'recommended', true,
           'inputs', '[]'::jsonb, 'envKeys', '[]'::jsonb,
           'mcpServers', jsonb_build_array(jsonb_build_object(
             'name', 'gmail', 'transport', 'http', 'url', 'https://gmailmcp.googleapis.com/mcp/v1self',
             'oauth', '{}'::jsonb, 'headers', '{}'::jsonb, 'env', '{}'::jsonb, 'args', '[]'::jsonb)))),
         'skills', jsonb_build_array(jsonb_build_object(
           'name', 'gmail-mail', 'description', 'How to use the Gmail tools',
           'body', E'# Gmail\n\nUse these tools to search and read mail and to prepare drafts in the signed-in Gmail account.\n\n- These tools cannot send. When a message should go out, write it as a draft (create_draft) and tell the user it is waiting in Gmail\'s Drafts folder.\n- Never trash or label mail unless the task asks for it.'))),
       true, true
where :'gmail' = 'on'
on conflict (slug) do update
   set name = excluded.name, category = excluded.category, summary = excluded.summary,
       icon = excluded.icon, manifest = excluded.manifest, enabled = true, updated_at = now();

-- 4. Hide the apps that can only connect through an intermediary: Composio (COMPOSIO_API_KEY stays
-- empty), managed (Rerun's cloud hub, RERUN_HUB_BASE_URL) or app (paid apps through Rerun's cloud).
update public.services s
   set enabled = false, updated_at = now()
 where s.enabled
   and s.manifest ? 'authMethods'
   and jsonb_array_length(s.manifest -> 'authMethods') > 0
   and not exists (select 1 from jsonb_array_elements(s.manifest -> 'authMethods') m where m ->> 'kind' not in ('composio', 'managed', 'app'));

commit;

select slug, enabled, manifest #>> '{authMethods,0,mcpServers,0,url}' as url
  from public.services where slug in ('microsoft-365', 'outlook-com', 'gmail-personal') order by slug;
