#!/usr/bin/env bash
# Rerun - the two Microsoft mail apps, registered once in YOUR tenant (the organisation that runs
# the Rerun servers). Run in Azure Cloud Shell (Bash), signed in as an admin of that tenant.
#
#   bash rerun-azure-apps.sh plan        # (scripts/ of the repo, or uploaded alone) shows what it would do, changes nothing
#   bash rerun-azure-apps.sh run         # does it
#   bash rerun-azure-apps.sh plan nl     # same, in Dutch (en is the default)
#   bash rerun-azure-apps.sh version     # which version this copy is (also on the first line of plan/run)
#   bash rerun-azure-apps.sh plan hw     # in the repo: only the server servers/hw.conf (its site, brand, app IDs)
#   bash rerun-azure-apps.sh test-mailboxes plan|run <tester@yourcompany.com>
#                                        # the three test mailboxes of docs/tool-tests.md (see below)
#
# The Rerun sites (each gets its return address), first found wins:
#   1. as arguments:  bash rerun-azure-apps.sh plan https://rerun.example.com https://rerun.example.nl
#      or RERUN_URLS="https://rerun.example.com https://rerun.example.nl" bash rerun-azure-apps.sh plan
#      (on the same line, or export it first: a plain RERUN_URLS=... line stays in your shell)
#   2. mail-apps.env, with a RERUN_URLS= line: in the config folder (RERUN_MCP_CONF, or
#      rerun-mcp-conf next to the repo), or next to this script (handy in Cloud Shell)
#   3. RERUN_APP_URL of every servers/<name>.conf in the config folder
#   A server name as argument (plan hw) takes that server's site, LEGAL_BRAND and app IDs instead.
#
# Name and links on Microsoft's sign-in screen (optional; same keys in mail-apps.env, or a server name):
#   RERUN_APPS_BRAND="Rerun Apps by example.com"   apps "<brand> - Work" and "<brand> - Personal";
#                                                  default: "Rerun Apps by <domain of the first site>"
#   RERUN_LEGAL_URL=https://rerun.example.com/legal  privacy, terms, IT-admin page (mcp-apps.sh serves them);
#                                                  default: <first site>/legal
#   MS365_WORK_CLIENT_ID=... MS365_PERSONAL_CLIENT_ID=...  find the apps by ID, so a rename is safe;
#                                                  without them: by the new name, then the old "Rerun Mail - ..."
#
# What it does, idempotent (safe to run twice; a new site = run again with it added):
#   1. "<brand> - Work":     multi-tenant, work and school accounts only (Microsoft 365)
#   2. "<brand> - Personal": personal Microsoft accounts only (Outlook.com, Hotmail, Live)
#   Both: public client (PKCE), NO secret and NO certificate; delegated permissions for
#   mail and calendar of the signed-in user only (read, write, send); Work also the shared
#   mailboxes that user has in Exchange (Full Access, Send As); one exact return
#   address per Rerun site: <site>/api/mcp/oauth/callback (Work also <site>/legal/consent-done.html,
#   where Microsoft returns after an admin approved the app for a whole organisation). Existing return
#   addresses are kept. Name, description, home page, privacy, terms and support links (the legal pages).
#   3. prints the two app IDs for servers/<name>.conf of every Rerun server that uses these apps.
#
# Why two apps: personal and work accounts are kept apart (same decision as Desk,
# 25 November 2026). Why no secret: every call acts as the user who signed in;
# nothing acts on behalf of the company, so there is nothing to protect on a server.
# Remove access: a user removes the app in their Microsoft account; a company admin
# removes it under Enterprise applications; we can disable either app here.
#
# test-mailboxes: the shared mailboxes the coworker tests use, for one tester (the work account
# that signs in to Rerun). Exchange Online, through pwsh (Cloud Shell has both). Each is only
# created when missing; the rights of an existing TEST_SHARED and TEST_SHARED_NONE are reported,
# never changed, so the test coworkers and their settings stay as they are.
#   TEST_SHARED       ___test@<domain>    Full Access + Send As: the shared-mailbox rounds
#   TEST_SHARED_NONE  ___test2@<domain>   no rights at all: the 404 and guard tests
#   TEST_FRESH        ___test3@<domain>   Full Access + Send As, for the connection flow: add it as a
#                                         NEW account in Rerun, test, remove it again (after a version bump)
# Other addresses: TEST_SHARED=... TEST_SHARED_NONE=... TEST_FRESH=... bash rerun-azure-apps.sh test-mailboxes ...
set -Eeuo pipefail

# Raise on every change, so a copy uploaded to Cloud Shell (which keeps nothing between sessions)
# shows on its first line whether it is the current one.
VERSION="2026-12-19.1"   # brand, legal links, apps found by ID; server name as argument

# Arguments in any order: plan|run, en|nl, and the sites (https://...), which win over RERUN_URLS.
MODE=plan; UI_LANG=en; ARG_URLS=""; TASK=apps; TESTER=""
for a in "$@"; do case $a in version|--version) echo "rerun-azure-apps.sh $VERSION"; exit 0 ;; plan|run) MODE=$a ;; en|nl) UI_LANG=$a ;; http*) ARG_URLS="$ARG_URLS $a" ;; test-mailboxes) TASK=$a ;; *@*) TESTER=$a ;; *) OTHER=$a ;; esac; done
[ -z "$ARG_URLS" ] || RERUN_URLS=$ARG_URLS
# ---- the Rerun sites: see the top of this file ----------------------------------------------
HERE=$(cd "$(dirname "$0")" && pwd)
CFG=${RERUN_MCP_CONF:-$HERE/../../rerun-mcp-conf}
# A server name (servers/<name>.conf of the config folder): that server only. Anything else is a mode.
SERVER_CONF=""
if [ -n "${OTHER:-}" ]; then
  if [ -f "$CFG/servers/$OTHER.conf" ]; then SERVER_CONF=$CFG/servers/$OTHER.conf; else MODE=$OTHER; fi
fi
conf_val() { sed -n "s/^$1=//p" "$2" | tr -d '"'"'"'' | tail -1; }
if [ -n "$SERVER_CONF" ]; then
  [ -n "$ARG_URLS" ] || RERUN_URLS=$(conf_val RERUN_APP_URL "$SERVER_CONF")
  : "${RERUN_APPS_BRAND:=$(conf_val LEGAL_BRAND "$SERVER_CONF")}"
  : "${MS365_WORK_CLIENT_ID:=$(conf_val MS365_WORK_CLIENT_ID "$SERVER_CONF")}"
  : "${MS365_PERSONAL_CLIENT_ID:=$(conf_val MS365_PERSONAL_CLIENT_ID "$SERVER_CONF")}"
fi
for f in "$CFG/mail-apps.env" "$HERE/mail-apps.env"; do
  if [ -z "${RERUN_URLS:-}" ] && [ -f "$f" ]; then
    RERUN_URLS=$(conf_val RERUN_URLS "$f")
  fi
  if [ -f "$f" ]; then
    : "${RERUN_APPS_BRAND:=$(conf_val RERUN_APPS_BRAND "$f")}"; : "${RERUN_LEGAL_URL:=$(conf_val RERUN_LEGAL_URL "$f")}"
  fi
done
if [ -z "${RERUN_URLS:-}" ]; then
  # || true: no config folder (Cloud Shell) must not end the script silently (set -e, pipefail).
  # Quotes around the value (RERUN_APP_URL='https://...') are shell syntax, not part of the address.
  RERUN_URLS=$(cat "$CFG"/servers/*.conf 2>/dev/null | sed -n 's/^RERUN_APP_URL=//p' | tr -d "\"'" | grep -v '<' | sort -u | tr '\n' ' ' || true)
fi
GRAPH_APP=00000003-0000-0000-c000-000000000000   # Microsoft Graph, the same id in every tenant
# ---- the Microsoft Graph permissions both apps ask for (delegated: only the signed-in user) ----
# Our policy, with what each one opens up; see PERMISSIONS.md before you change it. A permission
# left out here is refused by Microsoft itself, whatever the server offers. After a change:
# bash rerun-azure-apps.sh run (users who signed in before keep their old consent until they
# sign in again or remove the app).
SCOPES="
  User.Read                  # who signed in (get-current-user)
  offline_access             # stay signed in (refresh token)
  Mail.Read                  # read and search mail, folders, attachments
  Mail.ReadWrite             # drafts, move, copy, flag, delete (to Deleted Items), folders
  Mail.Send                  # send, reply, forward
  Calendars.Read             # read calendars and appointments
  Calendars.ReadWrite        # create, change, cancel appointments; ALSO calendar sharing (off in tools-off.txt)
  MailboxSettings.Read       # read time zone, working hours, out-of-office, mail rules
"
# Not asked for: MailboxSettings.ReadWrite: mail rules (can forward or delete all incoming mail) and
# mailbox settings changes. Add it only together with removing those tools from tools-off.txt.
# Work app only: shared mailboxes. Delegated, so they reach exactly the mailboxes the signed-in user
# has in Exchange: Full Access (read, drafts) and Send As / Send on Behalf (send). Nothing tenant-wide.
WORK_EXTRA_SCOPES="
  Mail.Read.Shared           # read shared mailboxes the user has Full Access to
  Mail.ReadWrite.Shared      # drafts, move, flag in those mailboxes
  Mail.Send.Shared           # send from them (needs Send As or Send on Behalf in Exchange)
  Calendars.Read.Shared       # find-meeting-times: free/busy of attendees (org mode adds it)
"
clean_scopes() { printf '%s\n' "$1" | sed 's/#.*//' | tr -s ' \n' ' ' | sed 's/^ //; s/ $//'; }
SCOPES=$(clean_scopes "$SCOPES")
WORK_SCOPES="$SCOPES $(clean_scopes "$WORK_EXTRA_SCOPES")"

case "$UI_LANG" in en|nl) ;; *) UI_LANG=en ;; esac
t() { if [ "$UI_LANG" = nl ]; then printf '%s' "$2"; else printf '%s' "$1"; fi; }
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
  B=$'\e[1m' D=$'\e[2m' R=$'\e[0m' RED=$'\e[31m' GRN=$'\e[32m' YEL=$'\e[33m' BLU=$'\e[34m'
else B='' D='' R='' RED='' GRN='' YEL='' BLU=''; fi
STEP=0 STEPS=3
step() { STEP=$((STEP+1)); printf '\n%s%s[%d/%d]%s %s%s%s\n' "$B" "$BLU" "$STEP" "$STEPS" "$R" "$B" "$*" "$R"; }
ok()   { printf '  %s✓%s %s\n' "$GRN" "$R" "$*"; }
todo() { printf '  %s○%s %s\n' "$YEL" "$R" "$*"; }
info() { printf '  %s%s%s\n' "$D" "$*" "$R"; }
die()  { printf '\n  %s%s✗ %s%s %s\n\n' "$B" "$RED" "$(t 'Stopped:' 'Gestopt:')" "$R" "$*" >&2; exit 1; }
case "$MODE" in plan|run) ;; *) die "$(t 'use: bash rerun-azure-apps.sh plan|run [en|nl] [<server> | <site>...]' 'gebruik: bash rerun-azure-apps.sh plan|run [en|nl] [<server> | <site>...]')";; esac

# ---- test-mailboxes: see the top of this file --------------------------------------------------
if [ "$TASK" = test-mailboxes ]; then
  [[ $TESTER =~ ^[^@[:space:]]+@[a-z0-9.-]+\.[a-z]{2,}$ ]] || die "$(t 'name the tester: bash rerun-azure-apps.sh test-mailboxes plan|run <tester@yourcompany.com>' 'noem de tester: bash rerun-azure-apps.sh test-mailboxes plan|run <tester@jouwbedrijf.nl>')"
  command -v pwsh >/dev/null || die "$(t 'pwsh not found: run this in Azure Cloud Shell, which has PowerShell and Exchange Online' 'pwsh niet gevonden: draai dit in Azure Cloud Shell, dat PowerShell en Exchange Online heeft')"
  DOMAIN=${TESTER#*@}
  export TB_MODE=$MODE TB_LANG=$UI_LANG TB_TESTER=$TESTER \
    TB_SHARED=${TEST_SHARED:-___test@$DOMAIN} TB_NONE=${TEST_SHARED_NONE:-___test2@$DOMAIN} TB_FRESH=${TEST_FRESH:-___test3@$DOMAIN}
  printf '%sRerun test mailboxes%s  v%s · %s %s · %s\n' "$B" "$R" "$VERSION" "$(t 'tester' 'tester')" "$TESTER" "$MODE"
  [ "$MODE" = plan ] && info "$(t 'plan: nothing is changed' 'plan: er wordt niets veranderd')"
  STEPS=4
  PS1_FILE=$(mktemp --suffix=.ps1); trap 'rm -f "$PS1_FILE"' EXIT
  # Every line it prints starts with OK|, TODO|, INFO|, STEP| or DIE|: this script draws them.
  cat > "$PS1_FILE" <<'PS1'
$ErrorActionPreference = 'Stop'
function T($en, $nl) { if ($env:TB_LANG -eq 'nl') { $nl } else { $en } }
$run = $env:TB_MODE -eq 'run'; $tester = $env:TB_TESTER
try {
  if (-not (Get-Command Get-Mailbox -ErrorAction SilentlyContinue)) { Connect-ExchangeOnline -ShowBanner:$false | Out-Null }
  if (-not (Get-Mailbox -Identity $tester -ErrorAction SilentlyContinue)) { "DIE|$(T "no mailbox for the tester $tester in this tenant" "geen mailbox voor de tester $tester in deze tenant")"; exit 1 }
} catch { "DIE|Exchange Online: $($_.Exception.Message)"; exit 1 }
# $kind: 'access' (Full Access + Send As) or 'none'. $fix: may an existing mailbox's rights be changed.
function Ensure($var, $address, $display, $kind, $fix) {
  "STEP|$var  $address"
  $mb = Get-Mailbox -Identity $address -ErrorAction SilentlyContinue
  $new = -not $mb
  if ($new) {
    if (-not $run) { "TODO|$(T 'would create the shared mailbox' 'zou de gedeelde mailbox aanmaken') ""$display""" }
    else {
      $alias = ($address -split '@')[0]
      New-Mailbox -Shared -Name $display -DisplayName $display -Alias $alias -PrimarySmtpAddress $address | Out-Null
      "OK|$(T 'shared mailbox created' 'gedeelde mailbox aangemaakt') ""$display"""
    }
  } elseif ($mb.RecipientTypeDetails -ne 'SharedMailbox') { "DIE|$address $(T 'exists but is not a shared mailbox' 'bestaat maar is geen gedeelde mailbox') ($($mb.RecipientTypeDetails))"; exit 1 }
  $fa = $false; $sa = $false
  if (-not $new -or $run) {
    $fa = [bool](Get-MailboxPermission -Identity $address -User $tester -ErrorAction SilentlyContinue | Where-Object { $_.AccessRights -contains 'FullAccess' -and -not $_.IsInherited })
    $sa = [bool](Get-RecipientPermission -Identity $address -Trustee $tester -ErrorAction SilentlyContinue | Where-Object { $_.AccessRights -contains 'SendAs' })
  }
  $want = $kind -eq 'access'
  foreach ($r in @(@{ n = 'Full Access'; has = $fa }, @{ n = 'Send As'; has = $sa })) {
    if ($r.has -eq $want) { "OK|${tester}: $($r.n) $(if ($want) { T 'yes, as it should' 'ja, zoals het hoort' } else { T 'no, as it should' 'nee, zoals het hoort' })"; continue }
    if (-not ($new -or $fix)) { "TODO|${tester}: $($r.n) $(if ($r.has) { T 'yes, expected no' 'ja, verwacht nee' } else { T 'no, expected yes' 'nee, verwacht ja' }). $(T 'Not changed: the test coworkers keep their set-up; change it by hand if you mean to' 'Niet veranderd: de testcollega''s houden hun opzet; verander het met de hand als dat de bedoeling is')"; continue }
    if (-not $want) { "TODO|${tester}: $($r.n) $(T 'should be removed by hand' 'moet met de hand weg')"; continue }
    if (-not $run) { "TODO|${tester}: $(T 'would give' 'zou geven') $($r.n)"; continue }
    if ($r.n -eq 'Full Access') { Add-MailboxPermission -Identity $address -User $tester -AccessRights FullAccess -AutoMapping $false | Out-Null }
    else { Add-RecipientPermission -Identity $address -Trustee $tester -AccessRights SendAs -Confirm:$false | Out-Null }
    "OK|${tester}: $($r.n) $(T 'given (active in 5-60 min)' 'gegeven (actief na 5-60 min)')"
  }
}
Ensure 'TEST_SHARED'      $env:TB_SHARED 'RERUN-TEST shared'     'access' $false
Ensure 'TEST_SHARED_NONE' $env:TB_NONE   'RERUN-TEST no access'  'none'   $false
Ensure 'TEST_FRESH'       $env:TB_FRESH  'RERUN-TEST connection' 'access' $true
'END|'
PS1
  # Read in THIS shell (not a pipe's subshell), so the step count carries on; line by line, so the
  # Exchange sign-in code shows while pwsh waits. No END| line = pwsh stopped early: stop too.
  done_ok=0
  while IFS= read -r line; do
    case $line in
      STEP\|*) step "${line#STEP|}" ;; OK\|*) ok "${line#OK|}" ;; TODO\|*) todo "${line#TODO|}" ;;
      DIE\|*) die "${line#DIE|}" ;; INFO\|*) info "${line#INFO|}" ;; END\|*) done_ok=1 ;; *) info "$line" ;;
    esac
  done < <(pwsh -NoProfile -NonInteractive -File "$PS1_FILE" 2>&1)
  [ $done_ok = 1 ] || die "$(t 'pwsh stopped before the end (see above)' 'pwsh stopte voor het einde (zie hierboven)')"
  step "$(t 'For servers/<name>.conf (coworker tests, docs/tool-tests.md)' 'Voor servers/<naam>.conf (testen met collega'"'"'s, docs/tool-tests.md)')"
  printf '\n  TEST_SHARED=%s\n  TEST_SHARED_NONE=%s\n  TEST_FRESH=%s\n\n' "$TB_SHARED" "$TB_NONE" "$TB_FRESH"
  info "$(t 'TEST_FRESH: add it in Rerun as a NEW Microsoft 365 account (Shared mailbox field), test, then remove that account, so the next run starts fresh' 'TEST_FRESH: voeg hem in Rerun toe als NIEUW Microsoft 365-account (veld Gedeelde mailbox), test, verwijder dat account daarna, zodat de volgende keer weer vers begint')"
  [ "$MODE" = plan ] && info "$(t 'Then: bash rerun-azure-apps.sh test-mailboxes run' 'Daarna: bash rerun-azure-apps.sh test-mailboxes run') $TESTER"
  exit 0
fi
# Every return address is registered at Microsoft as written: no placeholder, https only.
[ -n "${RERUN_URLS// /}" ] || die "$(t 'no Rerun sites: set RERUN_URLS, or mail-apps.env, or servers/*.conf (see the top of this file)' 'geen Rerun-sites: zet RERUN_URLS, of mail-apps.env, of servers/*.conf (zie bovenaan dit bestand)')"
for u in $RERUN_URLS; do
  [[ $u =~ ^https://[a-z0-9.-]+\.[a-z]{2,}(:[0-9]+)?/?$ ]] || die "$(t 'not a site address:' 'geen site-adres:') $u"
done
command -v az >/dev/null || die "$(t 'az not found: run this in Azure Cloud Shell (Bash)' 'az niet gevonden: draai dit in Azure Cloud Shell (Bash)')"
command -v jq >/dev/null || die "jq $(t 'not found' 'niet gevonden')"

TENANT=$(az account show --query tenantId -o tsv) || die "$(t 'not signed in: az login' 'niet ingelogd: az login')"
TENANT_NAME=$(az rest --method GET --url https://graph.microsoft.com/v1.0/organization --query 'value[0].displayName' -o tsv 2>/dev/null || echo "?")
printf '%sRerun Microsoft apps%s  v%s · %s (%s) · %s\n' "$B" "$R" "$VERSION" "$TENANT_NAME" "$TENANT" "$MODE"
[ "$MODE" = plan ] && info "$(t 'plan: nothing is changed' 'plan: er wordt niets veranderd')"

REDIRECTS=$(for u in $RERUN_URLS; do printf '%s/api/mcp/oauth/callback\n' "${u%/}"; done | jq -R . | jq -s .)
# Work: also the page Microsoft returns to after an admin approved it for a whole organisation.
WORK_REDIRECTS=$(for u in $RERUN_URLS; do printf '%s/api/mcp/oauth/callback\n%s/legal/consent-done.html\n' "${u%/}" "${u%/}"; done | jq -R . | jq -s .)
info "$(t 'return addresses:' 'terugkeeradressen:') $(echo "$WORK_REDIRECTS" | jq -r 'join(", ")')"
# Name and legal links: the same defaults as the pages (legal-render.sh), so screen and pages agree.
FIRST_SITE=$(set -- $RERUN_URLS; echo "${1%/}")
SITES=$(for u in $RERUN_URLS; do printf '%s ' "${u%/}"; done); SITES=${SITES% }
DOMAIN=${FIRST_SITE#https://}; DOMAIN=${DOMAIN%%/*}; DOMAIN=${DOMAIN%%:*}; DOMAIN=${DOMAIN#rerun.}
BRAND=${RERUN_APPS_BRAND:-Rerun Apps by $DOMAIN}
LEGAL=${RERUN_LEGAL_URL:-$FIRST_SITE/legal}; LEGAL=${LEGAL%/}
[[ $LEGAL =~ ^https://[a-z0-9.-]+\.[a-z]{2,}(:[0-9]+)?(/[A-Za-z0-9._~/-]*)?$ ]] || die "$(t 'not a legal pages address:' 'geen adres voor juridische pagina'"'"'s:') $LEGAL"
WORK_NAME="$BRAND - Work"; PERSONAL_NAME="$BRAND - Personal"
info "$(t 'names:' 'namen:') \"$WORK_NAME\", \"$PERSONAL_NAME\" · $(t 'legal pages:' 'juridische pagina'"'"'s:') $LEGAL/"

# Delegated permission ids, looked up by name at Microsoft Graph (never typed by hand).
# Only name and id (hundreds of permissions, with long descriptions otherwise), and in a file:
# as one command-line argument the list is too long for jq ("Argument list too long").
GRAPH_SCOPES=$(az ad sp show --id "$GRAPH_APP" --query 'oauth2PermissionScopes[].{id: id, value: value}' -o json)
GRAPH_SCOPES_FILE=$(mktemp); trap 'rm -f "$GRAPH_SCOPES_FILE"' EXIT
printf '%s' "$GRAPH_SCOPES" > "$GRAPH_SCOPES_FILE"
# $1: the permission names -> requiredResourceAccess JSON.
access_for() {
  for s in $1; do
    id=$(echo "$GRAPH_SCOPES" | jq -r --arg v "$s" '.[] | select(.value == $v) | .id')
    [ -n "$id" ] || die "$(t 'unknown Graph permission:' 'onbekende Graph-permissie:') $s"
    jq -n --arg id "$id" '{id: $id, type: "Scope"}'
  done | jq -s --arg app "$GRAPH_APP" '[{resourceAppId: $app, resourceAccess: .}]'
}

declare -A APP_ID
# $1 display name, $2 signInAudience, $3 the permission names, $4 the old name (before brands),
# $5 its client ID if known (found by ID first: a rename is safe), $6 return addresses (JSON), $7 description
ensure_app() {
  local name="$1" audience="$2" scopes="$3" legacy="$4" cid="$5" redirects="$6" desc="$7" obj appid existing body access cur
  access=$(access_for "$scopes")
  obj=""
  if [ -n "$cid" ]; then
    obj=$(az ad app show --id "$cid" --query id -o tsv 2>/dev/null || true)
    [ -n "$obj" ] || die "$(t "app $cid not found in this tenant: signed in to the right tenant? (az login --tenant ...)" "app $cid niet gevonden in deze tenant: in de juiste tenant ingelogd? (az login --tenant ...)")"
  fi
  [ -n "$obj" ] || obj=$(az ad app list --display-name "$name" --query '[0].id' -o tsv)
  [ -n "$obj" ] || obj=$(az ad app list --display-name "$legacy" --query '[0].id' -o tsv)
  if [ -z "$obj" ]; then
    if [ "$MODE" = plan ]; then todo "$(t 'would create' 'zou aanmaken') \"$name\" ($audience)"; APP_ID[$name]="(new)"; return; fi
    appid=$(az ad app create --display-name "$name" --query appId -o tsv)
    obj=$(az ad app show --id "$appid" --query id -o tsv)
    ok "$(t 'created' 'aangemaakt') \"$name\""
  fi
  appid=$(az ad app show --id "$obj" --query appId -o tsv)
  cur=$(az ad app show --id "$obj" --query '{n: displayName, p: info.privacyStatementUrl}' -o json)
  # plan: still to do (○); run: done below in the same PATCH (✓).
  local mark=todo; [ "$MODE" = run ] && mark=ok
  if [ "$(echo "$cur" | jq -r .n)" != "$name" ]; then $mark "$(t 'name:' 'naam:') \"$(echo "$cur" | jq -r .n)\" -> \"$name\""; fi
  if [ "$(echo "$cur" | jq -r '.p // ""')" != "$LEGAL/privacy.html" ]; then $mark "$(t 'privacy, terms and support links:' 'links naar privacy, voorwaarden en ondersteuning:') $LEGAL/"; fi
  existing=$(az ad app show --id "$obj" --query 'publicClient.redirectUris' -o json)
  # Which Graph permissions change: the app's current list against SCOPES, by name.
  local have want added removed
  have=$(az ad app show --id "$obj" --query "requiredResourceAccess[?resourceAppId=='$GRAPH_APP'].resourceAccess[].id" -o json \
    | jq -r --slurpfile g "$GRAPH_SCOPES_FILE" '.[] as $i | ($g[0][] | select(.id == $i) | .value) // $i' | sort)
  want=$(printf '%s\n' $scopes | sort)
  added=$(comm -13 <(echo "$have") <(echo "$want") | tr '\n' ' ')
  removed=$(comm -23 <(echo "$have") <(echo "$want") | tr '\n' ' ')
  [ -z "${added// /}" ] || todo "$(t 'permissions added:' 'permissies erbij:') $added"
  [ -z "${removed// /}" ] || todo "$(t 'permissions removed:' 'permissies eraf:') $removed"
  [ -n "${added// /}${removed// /}" ] || ok "$(t 'permissions unchanged:' 'permissies ongewijzigd:') $(echo $want)"
  body=$(jq -n --arg aud "$audience" --argjson redir "$(jq -n --argjson a "$existing" --argjson b "$redirects" '($a // []) + $b | unique')" --argjson access "$access" \
    --arg name "$name" --arg desc "$desc" --arg legal "$LEGAL" --arg home "$FIRST_SITE" --arg notes "Managed by rerun-azure-apps.sh $VERSION (rerun-mcp)." \
    '{displayName: $name, description: $desc, notes: $notes,
      info: {marketingUrl: ($legal + "/index.html"), privacyStatementUrl: ($legal + "/privacy.html"),
             termsOfServiceUrl: ($legal + "/terms.html"), supportUrl: ($legal + "/admin.html")},
      signInAudience: $aud, isFallbackPublicClient: true, api: {requestedAccessTokenVersion: 2},
      publicClient: {redirectUris: $redir}, web: {homePageUrl: $home, redirectUris: [], implicitGrantSettings: {enableAccessTokenIssuance: false, enableIdTokenIssuance: false}},
      requiredResourceAccess: $access}')
  if [ "$MODE" = run ]; then
    az rest --method PATCH --url "https://graph.microsoft.com/v1.0/applications/$obj" --headers 'Content-Type=application/json' --body "$body" -o none
    if [ "$(az ad app credential list --id "$obj" --query 'length(@)' -o tsv)" != 0 ]; then
      todo "$(t 'this app has a secret or certificate; Rerun does not use it: delete it in the portal' 'deze app heeft een secret of certificaat; Rerun gebruikt het niet: verwijder het in de portal')"
    fi
    ok "\"$name\": $audience, $(t 'public client, permissions, return addresses, name and legal links set' 'public client, permissies, terugkeeradressen, naam en juridische links gezet')"
  else
    ok "\"$name\" $(t 'exists; would set' 'bestaat; zou zetten'): $audience, public client, $(echo "$redirects" | jq length) $(t 'return addresses' 'terugkeeradressen'), $(t 'name and legal links' 'naam en juridische links')"
  fi
  APP_ID[$name]="$appid"
}

# Graph allows 1024 characters; these stay well below.
WORK_DESC="Connects a Microsoft 365 work or school account to Rerun ($SITES). AI coworkers in Rerun work with that account's mail and calendar as the signed-in user: delegated permissions only, nothing organisation-wide. For IT administrators: $LEGAL/admin.html"
PERSONAL_DESC="Connects a personal Microsoft account (Outlook.com, Hotmail, Live) to Rerun ($SITES). AI coworkers in Rerun work with that account's mail and calendar as the signed-in user. Privacy: $LEGAL/privacy.html"

step "$WORK_NAME  ($(t 'Microsoft 365, any company' 'Microsoft 365, elk bedrijf'))"
ensure_app "$WORK_NAME" AzureADMultipleOrgs "$WORK_SCOPES" "Rerun Mail - Work" "${MS365_WORK_CLIENT_ID:-}" "$WORK_REDIRECTS" "$WORK_DESC"
if [ "$MODE" = run ] && ! az ad sp show --id "${APP_ID[$WORK_NAME]}" >/dev/null 2>&1; then
  az ad sp create --id "${APP_ID[$WORK_NAME]}" -o none && ok "$(t 'added to our own directory too (our staff can sign in)' 'ook in onze eigen directory gezet (ons personeel kan inloggen)')"
fi

step "$PERSONAL_NAME  ($(t 'Outlook.com, Hotmail, Live' 'Outlook.com, Hotmail, Live'))"
ensure_app "$PERSONAL_NAME" PersonalMicrosoftAccount "$SCOPES" "Rerun Mail - Personal" "${MS365_PERSONAL_CLIENT_ID:-}" "$REDIRECTS" "$PERSONAL_DESC"

step "$(t 'For servers/<name>.conf of every Rerun server above' 'Voor servers/<naam>.conf van elke Rerun-server hierboven')"
printf '\n  MS365_WORK_CLIENT_ID=%s\n  MS365_PERSONAL_CLIENT_ID=%s\n\n' "${APP_ID[$WORK_NAME]}" "${APP_ID[$PERSONAL_NAME]}"
info "$(t 'These are app IDs, not secrets: servers/<name>.conf in the config folder. Then per server: scripts/deploy.sh <server> run' 'Dit zijn app-ID'"'"'s, geen geheimen: servers/<naam>.conf in de configmap. Daarna per server: scripts/deploy.sh <server> run')"
[ "$MODE" = plan ] && info "$(t 'Then: bash rerun-azure-apps.sh run' 'Daarna: bash rerun-azure-apps.sh run')"
exit 0
