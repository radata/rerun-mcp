# rerun-mcp

Mail and calendar apps for a self-hosted [Rerun](https://github.com/rerun-build/rerun), as MCP servers you run
yourself instead of through Composio:

- **Microsoft 365** (work and school accounts) and **Outlook.com** (personal Microsoft accounts), each in its own
  container running [`@softeria/ms-365-mcp-server`](https://github.com/softeria/ms-365-mcp-server)
- **Gmail**, through Google's own MCP server (no container of ours)

A coworker in Rerun then reads, drafts and sends mail and manages appointments as the user who signed in, and
nothing more.

## Status

Working, still being tested. Use it on your own accounts first.

- **Microsoft:** in use on our own Rerun install. `scripts/rerun-azure-apps.sh` has been run on three different
  Azure tenants. More tests are planned.
- **Gmail:** tested with a personal Google account: sign-in and creating a draft work. **Google Workspace
  accounts are not tested.** We do not use Gmail for our own mail. Set-up: [docs/gmail-setup.md](docs/gmail-setup.md).
- **Not verified by Microsoft or Google.** For use within your own organisation that is not required (see
  [Your apps, your tenant](#your-apps-your-tenant)).

## Your apps, your tenant

This repo contains **no app registrations and no keys**. Whoever deploys it registers their own Microsoft apps in
their own Azure tenant (`scripts/rerun-azure-apps.sh`), and their own Google OAuth client
([docs/gmail-setup.md](docs/gmail-setup.md)). Your users sign in to *your* apps; nothing goes through ours.

The script creates two apps, named after your brand (`RERUN_APPS_BRAND`, or `LEGAL_BRAND` of a server; default
"Rerun Apps by &lt;domain&gt;"):

| App | Who can sign in |
|---|---|
| **&lt;brand&gt; - Work** | work and school accounts of any organisation (multi-tenant) |
| **&lt;brand&gt; - Personal** | personal Microsoft accounts (Outlook.com, Hotmail, Live) |

Both are public clients (PKCE): there is no secret to store on any server. Apps registered before brands were
named "Rerun Mail - Work" and "Rerun Mail - Personal"; the script finds them by their ID and renames them.

**Several operators.** A server run by another company uses apps registered in that company's own tenant, with
its own brand and legal pages: its `servers/<name>.conf` holds those app IDs and `LEGAL_*` keys, and that
company's admin runs the script for it (`plan <server>` in the repo, or the line `mcp-apps.sh` prints).

**Legal pages.** Each server serves a privacy statement, terms of use and a page for IT administrators on
`<RERUN_APP_URL>/legal/` (English, and Dutch under `/legal/nl/`), filled in from `LEGAL_*` in its conf (see
`servers/example.conf`). The script puts these links on the app registrations, so Microsoft shows them on the
sign-in screen. Until the company details are known, a value can be a `[placeholder]`: it shows on the page as
is, and `mcp-apps.sh` lists it as open.

**Other organisations.** Many tenants do not let users consent to an app from an unverified publisher, so the
user sees "Need admin approval". Their administrator approves the Work app once for the whole organisation with
the link on `<RERUN_APP_URL>/legal/admin.html` (Microsoft returns to `/legal/consent-done.html`); after that,
every user of that organisation can connect. Personal accounts have no administrator and consent themselves.

**Own use or SaaS.** For your own organisation and accounts you know, an unverified app is fine: the sign-in
screen shows it as unverified, and the user (or their admin) accepts it once. If you offer Rerun to other
organisations as a service, do the approval steps first:

- Microsoft: publisher verification in Entra ID (needs a Microsoft Partner Network ID), plus a privacy statement
  and terms of service URL on both apps. Otherwise many organisations block the sign-in or require an admin to
  approve it.
- Google: app verification for the Gmail scopes, plus privacy and terms links on the consent screen. An
  unverified Google app is limited to 100 users and shows a warning.

## Privacy: where your mail goes

- **The MCP containers keep nothing.** They pass each request through to Microsoft with the signed-in user's own
  token, and store no tokens and no mail. Their file system is read-only, and their logs live in memory.
- **Rerun keeps the sign-in.** Rerun stores the user's Microsoft or Google token, and you can withdraw it at any
  time (see [PERMISSIONS.md](PERMISSIONS.md#changing-the-policy)).
- **The AI model sees what the coworker reads.** A mail the coworker opens becomes part of its conversation with
  the model it runs on. Choose a model provider and region you accept for mail data.
- **Your mail stays where your mail provider keeps it.** With Microsoft 365 that is your tenant's data region,
  which can be the EU. A personal Gmail account offers no choice of region.
- **Each coworker acts only as the user who signed in**, on that user's own mailbox and calendar. There is no
  organisation-wide access.

## What the coworkers can and cannot do

They can work with mail and calendar only (no Teams, SharePoint or files): read, draft, send, move, and delete a mail
to Deleted Items, where the user can still restore it. They cannot delete folders, appointments, calendars or
attachments: they move mail to a folder, or cancel or decline a meeting, and a person deletes.

We switched off whatever acts **unseen or permanently**: mail rules, mailbox settings, calendar sharing,
permanent delete and every other delete (`--no-delete`). **Read [PERMISSIONS.md](PERMISSIONS.md) before you deploy:** it is our policy, not a given. It
lists what each permission allows and where to change it (`server/tools-off.txt`, and `SCOPES` in
`scripts/rerun-azure-apps.sh`).

The full list of tools a coworker gets, per app: [Microsoft 365](tools/ms365.md), [Outlook.com](tools/outlook.md),
[Gmail](tools/gmail.md). The two Microsoft lists are generated by `scripts/tools-doc.sh` from the server itself.
Run it again after raising `MS365_MCP_VERSION` or changing the filter.

## Requirements

- A self-hosted Rerun, reachable on a public HTTPS address, with a reverse proxy in front
- Docker with Compose on each Rerun server, and ssh access from the machine you deploy from
- An Azure tenant where you may register apps (run the script in Azure Cloud Shell as an admin)
- A DNS name per MCP app

## Layout

| Folder | What | Runs where |
|---|---|---|
| `scripts/` | `deploy.sh`, `tools-doc.sh`, `rerun-azure-apps.sh` | your own machine (`rerun-azure-apps.sh`: Azure Cloud Shell) |
| `server/` | Dockerfile, compose, tool filter, `mcp-apps.sh`, catalog, legal pages (`legal/`, `legal-render.sh`) | copied as a whole to each server as `rerun-mcp/`, next to its `rerun/` |
| `tools/` | what a coworker gets, per app | documentation, generated |
| `mcp.conf.example`, `servers/example.conf` | the settings, as examples | copy them to the config folder |

## Setup, once

The real settings live outside this repo, in a config folder: `../rerun-mcp-conf` next to it, or wherever
`RERUN_MCP_CONF` points. The repo only carries the examples, and `.gitignore` keeps `mcp.conf` and
`servers/*.conf` out of git as well, in case one lands here by mistake.

1. `mkdir -p ../rerun-mcp-conf/servers && cp mcp.conf.example ../rerun-mcp-conf/mcp.conf`: the settings every
   server shares.
2. Register the two Microsoft apps in your tenant: `scripts/rerun-azure-apps.sh` in Azure Cloud Shell (`plan`,
   then `run`). It prints the two app IDs for each `servers/<name>.conf`. Run it again once the server's legal
   pages are up (`LEGAL_*`, step 3 of `mcp-apps.sh`): it sets the brand name and the links to them.
3. Gmail (optional): see [docs/gmail-setup.md](docs/gmail-setup.md).
4. Test mailboxes (optional, for [docs/tool-tests.md](docs/tool-tests.md)):
   `scripts/rerun-azure-apps.sh test-mailboxes plan|run <tester@yourcompany.com>` in Azure Cloud Shell. Three
   shared mailboxes: one the tester has Full Access and Send As on, one without rights, and one only for testing a
   fresh connection after a version bump. Only what is missing is created; existing rights are reported, not changed.

## Per server

1. `cp servers/example.conf ../rerun-mcp-conf/servers/<name>.conf` and fill it in (ssh, Rerun URL, MCP names,
   ports).
2. DNS for the MCP names, and the proxy: `bash scripts/deploy.sh <name> plan` prints what is still open,
   including the line for the proxy. Once per server: DNS `*.apps.rerun.<domain>` and one Caddy site for it
   (see [Proxy](#proxy-one-site-for-every-app)); after that a new app is one line in its map.
   A server on a LAN whose DNS rewrite hands out private addresses sets `MCP_PUBLIC_DNS=yes`.
3. `bash scripts/deploy.sh <name> run`: builds and starts the containers, renders the legal pages and puts the
   apps in Rerun's catalog. The pages need one route in the proxy's site for `RERUN_APP_URL`, which the run
   prints until `<RERUN_APP_URL>/legal/` answers.
4. A new server's Rerun URL needs its return address at Microsoft: run `scripts/rerun-azure-apps.sh run` again.
   It takes every `RERUN_APP_URL` from the config folder's `servers/*.conf`, or `RERUN_URLS` / `mail-apps.env`.

## Updating

`bash scripts/deploy.sh all run` (or one server). Every server in the config folder except those with
`DEPLOY_ALL=no`; `server/VERSION` shows what each one runs.

**Changed coworker instructions reach existing accounts only by hand.** Rerun compiles an app's skill into
each account when it connects and keeps that copy. When the skills in `server/catalog.sql` changed, the
deploy says so; then, per existing account:

- **Microsoft 365:** Vault → the account → pencil → save a name (change it if the form will not save the same one). Rerun compiles
  the skill again, because it names the account.
- **Outlook.com, Gmail:** connect the account again (their skills do not name the account, so a rename
  changes nothing).

Check with a coworker: "read your Microsoft 365 skill: is there a section Practical (tested)?"

## Proxy: one site for every app

One Caddy site covers `*.apps.rerun.<domain>`. The map `(rerun_apps)` sends each name to its container's
loopback port, and doubles as the allow list: only apps we actually use answer, any other name gets a 404.
The `@authorize` rewrite adds `prompt=select_account` to the sign-in request (Rerun sends no `prompt`), so
Microsoft always shows its account picker instead of silently using whichever Microsoft account the browser
is signed in with. Someone connecting must choose the account on purpose.

```caddy
(rerun_apps) {
	map {args[0]} {rerun_app_port} {
		ms365.apps.rerun.example.com   57020
		outlook.apps.rerun.example.com 57021
		default                        ""
	}
}

# No encode: MCP answers stream (SSE).
*.apps.rerun.example.com {
	tls {
		on_demand          # or: a DNS-01 issuer, for a real wildcard certificate
	}
	import rerun_apps {host}
	@known not vars {rerun_app_port} ""
	handle @known {
		# Microsoft always shows its account picker: never sign in the browser's current
		# account silently. A prompt the client sends itself is kept.
		@authorize {
			path /authorize
			not query prompt=*
		}
		rewrite @authorize ?{query}&prompt=select_account
		reverse_proxy 127.0.0.1:{rerun_app_port} {
			flush_interval -1
		}
	}
	handle {
		respond 404
	}
}
```

Certificates: with a DNS module (DNS-01) Caddy gets one wildcard certificate. Without one, `on_demand` gets a
certificate per name on first use, and the global `on_demand_tls { ask ... }` must only approve names from the
map, or anyone can make Caddy request certificates for random names:

```caddy
http://127.0.0.1:57099 {
	import rerun_apps {query.domain}
	@known not vars {rerun_app_port} ""
	respond @known 200
	respond 404
}
```

Caddy has only one global `ask`. Where it is already in use, let this site answer for the map's names and pass
every other name on to the existing endpoint (`rewrite * /<its path>?{query}` + `reverse_proxy`).

## License

[MIT](LICENSE). It runs `@softeria/ms-365-mcp-server` (MIT), installed from npm at build time and not part of this
repo. Rerun itself is AGPL-3.0 and is not included here either.
