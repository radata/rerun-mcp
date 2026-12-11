# Gmail app for Rerun (Google's own MCP server)

> **Tested with a personal Google account only:** sign-in and creating a draft work. Google Workspace
> accounts are not tested, and we do not use Gmail for our own mail. Read the Gmail part of
> [PERMISSIONS.md](../PERMISSIONS.md) and check the scopes on your own account before you rely on it.

Google runs the server (`https://gmailmcp.googleapis.com/mcp/v1self`), so there is no
container here. Rerun only needs an OAuth client of ours, once, for all our Rerun servers.
The coworker can read, search and write drafts; it cannot send (you send the draft in Gmail).

The client is the app's identity, not an account: every user in every workspace signs in with
their own Google account and gets their own connection, like the Microsoft apps. So use the
manual setup below (External). Not Google's "personal use" quick setup: that client only
accepts the one account that created it.

## 1. Google Cloud project (once, about 10 minutes)

In https://console.cloud.google.com, with the account that should own the app:

1. New project, for example `rerun-mail`.
2. Turn on the APIs (Cloud Shell, or APIs & Services > Library):

       gcloud services enable gmail.googleapis.com gmailmcp.googleapis.com

3. Google Auth Platform > Branding: app name `Rerun Mail`, support email, logo optional.
4. Audience: **External**, then **Publish app** ("In production").
   Leave it unverified: for our own accounts that is fine. Users see "Google hasn't verified
   this app" once and click Advanced > Continue. The limit is 100 users.
   Do not stay in "Testing": there Google ends the sign-in after 7 days.
5. Data access > Add scopes: `.../auth/gmail.readonly` and `.../auth/gmail.compose`.
6. Clients > Create client:
   - Application type: **Web application**, name `Rerun`
   - Check **Use this client for an AI-powered agent** (without it, Gmail MCP says `invalid token`)
   - Authorized redirect URIs, one per Rerun server:

         https://<domain>/api/mcp/oauth/callback

7. Copy the client ID and the client secret.

## 2. Per Rerun server

1. In Rerun's env file (`RERUN_ENV_FILE` in that server's `servers/<name>.conf`, usually `../rerun/.env`):

       RERUN_GMAIL_MCP_CLIENT_ID=<client id>
       RERUN_GMAIL_MCP_CLIENT_SECRET=<client secret>

2. Rebuild the app with patch 008 (dev: already in `src`), then `docker compose up -d app`.
3. `bash scripts/deploy.sh <server> run` (from the repo): adds the Gmail tile to the catalog.
4. In Rerun: Apps > Gmail > Sign in with Google.

A new Rerun server = add its callback URL to the client (step 1.6), nothing else at Google.
