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
           'body', E'# Microsoft 365 mail and calendar\n\nThis account works on one mailbox: `${input.MAILBOX}` if a shared mailbox is named there, otherwise the signed-in user\'s own mailbox. The connection itself holds it to that mailbox: it only offers the tools for it.\n\n## A shared mailbox (named above)\n\n- Use the *-shared-mailbox-* tools (`list-shared-mailbox-messages`, `get-shared-mailbox-message`, `create-shared-mailbox-draft`, `send-shared-mailbox-mail`, `reply-shared-mailbox-mail`, ...). They have no mailbox argument: the connection fills it in. Leave `from` and `sender` out too: the mail leaves as the shared mailbox and lands in its own Sent Items, where the team sees it.\n- 404 ErrorFolderNotFound (Exchange hides a mailbox the account may not open), 403 or ErrorAccessDenied: the signed-in account lacks Full Access (reading, drafts) or Send As / Send on Behalf (sending; 403 ErrorSendAsDenied) in Exchange, or it was given only recently (Exchange takes up to an hour). Tell the user exactly that; there is no other route.\n- Deleting: there is no delete tool for a shared mailbox. To remove mail or drafts, move them: to a folder whose name ends in `_DELETE` if the mailbox has one (e.g. `__1W_DELETE`, `__1M_DELETE`: Exchange deletes their content that long after it was received), otherwise to Deleted Items (`deleteditems`). Say where you moved it. Removing folders is done by the user in Outlook.\n- Another shared mailbox: only through its own Microsoft 365 account in Rerun.\n\n## The user\'s own mailbox (nothing named above)\n\n- Use the normal mail and calendar tools. Never set `from` or `sender`: sending as another address is refused here.\n\n## Always\n\n- When you report, say which mailbox you read (the one above, or the signed-in user\'s own: get-current-user tells whose).\n- Before sending mail or accepting, declining or creating a meeting on someone\'s behalf, show the draft and ask for a yes, unless the task says to send without asking.\n- Prefer a draft when the user only asked to prepare a message.\n- Times: use the mailbox time zone.'))),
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
           'body', E'# Outlook.com mail and calendar\n\nUse these tools to search, read and draft mail and to read and plan calendar events of the signed-in personal account.\n\n- Before sending mail or accepting, declining or creating a meeting on someone\'s behalf, show the draft and ask for a yes, unless the task says to send without asking.\n- Prefer a draft (create-draft-email) when the user only asked to prepare a message.'))),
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
