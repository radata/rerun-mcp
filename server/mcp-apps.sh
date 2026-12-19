#!/usr/bin/env bash
# Rerun - our own MCP apps on this server (instead of Composio).
#
#   bash mcp-apps.sh plan        # shows what it would do, changes nothing
#   bash mcp-apps.sh run         # does it
#   bash mcp-apps.sh plan nl     # same, in Dutch (en is the default)
#
# What it does, idempotent (safe to run twice), all from mcp.conf:
#   1. checks mcp.conf (the Microsoft app IDs come from rerun-azure-apps.sh, once);
#   2. builds and starts the MCP containers (Microsoft 365, Outlook.com), loopback only;
#   3. renders the apps' legal pages (legal-render.sh: privacy, terms, IT administrators) and serves
#      them on <RERUN_APP_URL>/legal/ (container legal, when LEGAL_PORT is set);
#   4. shows the proxy block for their public names and checks they answer;
#   5. puts the apps in Rerun's catalog and hides the apps that only connect through an intermediary.
# Users then only click: Apps -> Microsoft 365 -> Sign in with Microsoft.
#
# Nothing secret on this server: the Microsoft apps are public clients (PKCE), and
# every request carries the signed-in user's own token. Remove an app: stop its
# container and set it to enabled = false in public.services.
set -Eeuo pipefail

MODE="${1:-plan}"
UI_LANG="${2:-en}"
cd "$(dirname "$0")"

case "$UI_LANG" in en|nl) ;; *) UI_LANG=en ;; esac
t() { if [ "$UI_LANG" = nl ]; then printf '%s' "$2"; else printf '%s' "$1"; fi; }

if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
  B=$'\e[1m' D=$'\e[2m' R=$'\e[0m' RED=$'\e[31m' GRN=$'\e[32m' YEL=$'\e[33m' BLU=$'\e[34m'
else
  B='' D='' R='' RED='' GRN='' YEL='' BLU=''
fi
STEP=0 STEPS=5 TODO=0
step() { STEP=$((STEP+1)); printf '\n%s%s[%d/%d]%s %s%s%s\n' "$B" "$BLU" "$STEP" "$STEPS" "$R" "$B" "$*" "$R"; }
ok()   { printf '  %s✓%s %s\n' "$GRN" "$R" "$*"; }
todo() { printf '  %s○%s %s\n' "$YEL" "$R" "$*"; TODO=$((TODO+1)); }
info() { printf '  %s%s%s\n' "$D" "$*" "$R"; }
die()  { printf '\n  %s%s✗ %s%s %s\n\n' "$B" "$RED" "$(t 'Stopped:' 'Gestopt:')" "$R" "$*" >&2; exit 1; }
case "$MODE" in plan|run) ;; *) die "$(t 'use: bash mcp-apps.sh plan|run [en|nl]' 'gebruik: bash mcp-apps.sh plan|run [en|nl]')";; esac

[ -f mcp.conf ] || die "$(t 'mcp.conf not found next to this script' 'mcp.conf niet gevonden naast dit script')"
# shellcheck disable=SC1091
set -a; . ./mcp.conf; set +a
# Older mcp.conf files lack these two: Rerun's folder next to this one, its .env.
RERUN_DIR=${RERUN_DIR:-../rerun}; RERUN_ENV_FILE=${RERUN_ENV_FILE:-$RERUN_DIR/.env}
missing=""
for k in SERVER_NAME RERUN_APP_URL RERUN_DB_CONTAINER MCP_HOST_PATTERN PROXY_KIND MS365_MCP_VERSION MS365_WORK_PORT MS365_PERSONAL_PORT; do
  v=${!k:-}; { [ -z "$v" ] || [[ $v == *"<"* ]]; } && missing="$missing $k"
done
[ -z "$missing" ] || die "$(t 'not filled in, in mcp.conf:' 'niet ingevuld, in mcp.conf:')$missing"
host_of() { printf '%s' "${MCP_HOST_PATTERN//\{app\}/$1}"; }
export MS365_WORK_PUBLIC_URL="https://$(host_of ms365)"
export MS365_PERSONAL_PUBLIC_URL="https://$(host_of outlook)"
dc() { docker compose --env-file mcp.conf "$@"; }

printf '%sRerun MCP apps%s  v%s · %s · %s · %s\n' "$B" "$R" "$(tr -d '[:space:]' < VERSION 2>/dev/null || echo '?')" "$SERVER_NAME" "$RERUN_APP_URL" "$MODE"
[ "$MODE" = plan ] && info "$(t 'plan: nothing is changed' 'plan: er wordt niets veranderd')"

# ---- 1. config -------------------------------------------------------------------
step "$(t 'Configuration (mcp.conf)' 'Instellingen (mcp.conf)')"
APPS=()
if [ -n "${MS365_WORK_CLIENT_ID:-}" ]; then APPS+=(ms365-work); ok "Microsoft 365: ${MS365_WORK_PUBLIC_URL}"
else todo "$(t 'MS365_WORK_CLIENT_ID is empty: run rerun-azure-apps.sh in Azure Cloud Shell once, then fill it in' 'MS365_WORK_CLIENT_ID is leeg: draai rerun-azure-apps.sh één keer in Azure Cloud Shell en vul hem in')"; fi
if [ -n "${MS365_PERSONAL_CLIENT_ID:-}" ]; then APPS+=(ms365-personal); ok "Outlook.com: ${MS365_PERSONAL_PUBLIC_URL}"
else todo "$(t 'MS365_PERSONAL_CLIENT_ID is empty (same script)' 'MS365_PERSONAL_CLIENT_ID is leeg (zelfde script)')"; fi
info "$(t 'Microsoft sends users back to' 'Microsoft stuurt gebruikers terug naar') ${RERUN_APP_URL}/api/mcp/oauth/callback"

# ---- 2. containers ---------------------------------------------------------------
step "$(t 'Containers' 'Containers') (@softeria/ms-365-mcp-server ${MS365_MCP_VERSION})"
if [ ${#APPS[@]} -eq 0 ]; then
  todo "$(t 'nothing to start yet (no app IDs)' 'nog niets te starten (geen app-ID'"'"'s)')"
elif [ "$MODE" = run ]; then
  log=$(mktemp)
  if dc build --quiet "${APPS[@]}" >"$log" 2>&1 && dc up -d "${APPS[@]}" >>"$log" 2>&1; then
    ok "$(t 'started:' 'gestart:') ${APPS[*]}"; rm -f "$log"
  else
    tail -20 "$log" | sed 's/^/      /'; rm -f "$log"
    die "$(t 'docker compose failed, see above' 'docker compose mislukt, zie hierboven')"
  fi
else
  for a in "${APPS[@]}"; do
    if docker ps --format '{{.Names}}' | grep -qx "rerun-mcp-$a"; then ok "rerun-mcp-$a $(t 'runs' 'draait')"; else todo "$(t 'would build and start' 'zou bouwen en starten') rerun-mcp-$a"; fi
  done
fi
for a in "${APPS[@]}"; do
  port_var=$( [ "$a" = ms365-work ] && echo MS365_WORK_PORT || echo MS365_PERSONAL_PORT )
  if curl -fsS -m 5 "http://127.0.0.1:${!port_var}/health" >/dev/null 2>&1; then ok "$a $(t 'answers on' 'antwoordt op') 127.0.0.1:${!port_var}"
  elif [ "$MODE" = run ]; then sleep 5; curl -fsS -m 5 "http://127.0.0.1:${!port_var}/health" >/dev/null 2>&1 && ok "$a $(t 'answers on' 'antwoordt op') 127.0.0.1:${!port_var}" || todo "$a $(t 'does not answer yet: docker logs' 'antwoordt nog niet: docker logs') rerun-mcp-$a"; fi
done

# ---- 3. legal pages ----------------------------------------------------------------
# What Microsoft links to from the sign-in screen (privacy statement, terms) and what an IT administrator
# of another organisation reads before approving the Work app. Rendered from LEGAL_* in mcp.conf.
step "$(t 'Legal pages (privacy, terms, IT administrators)' "Juridische pagina's (privacy, voorwaarden, IT-beheerders)")"
LEGAL_URL="${RERUN_APP_URL%/}/legal"
if [ -z "${LEGAL_PORT:-}" ]; then
  todo "$(t 'LEGAL_PORT is not set in mcp.conf: no legal pages. Other organisations need them to approve the Work app' 'LEGAL_PORT staat niet in mcp.conf: geen juridische pagina'"'"'s. Andere organisaties hebben ze nodig om de Work-app goed te keuren')"
else
  tmp=$(mktemp -d)
  if ! open=$(bash legal-render.sh "$tmp"); then rm -rf "$tmp"; die "$(t 'legal-render.sh failed, see above' 'legal-render.sh mislukt, zie hierboven')"; fi
  if [ "$MODE" = run ]; then
    # In place: the container has legal-site/ mounted, a new folder would not reach it.
    mkdir -p legal-site && chmod a+rx legal-site && rm -rf legal-site/legal && cp -R "$tmp/legal" legal-site/
    log=$(mktemp)
    if dc up -d legal >"$log" 2>&1; then ok "$(t 'pages rendered; started: legal' "pagina's gemaakt; gestart: legal")"; rm -f "$log"
    else tail -20 "$log" | sed 's/^/      /'; rm -f "$log"; rm -rf "$tmp"; die "$(t 'docker compose failed, see above' 'docker compose mislukt, zie hierboven')"; fi
  elif docker ps --format '{{.Names}}' | grep -qx rerun-mcp-legal; then ok "$(t 'rerun-mcp-legal runs; would render the pages again' "rerun-mcp-legal draait; zou de pagina's opnieuw maken")"
  else todo "$(t 'would render the pages and start rerun-mcp-legal' "zou de pagina's maken en rerun-mcp-legal starten")"; fi
  rm -rf "$tmp"
  if [ -n "$open" ]; then todo "$(t 'not filled in yet, shown as [KEY] on the pages (mcp.conf):' 'nog niet ingevuld, op de pagina'"'"'s als [KEY] (mcp.conf):') ${open#OPEN }"
  else ok "$(t 'company details filled in' 'bedrijfsgegevens ingevuld')"; fi
  # Compared as text: curl | grep -q can fail under pipefail when grep stops reading first.
  legal_up() { [[ $(curl -fsS -m 5 "http://127.0.0.1:$LEGAL_PORT/legal/index.html" 2>/dev/null) == *rerun-mcp-legal* ]]; }
  if legal_up || { [ "$MODE" = run ] && sleep 3 && legal_up; }; then ok "legal $(t 'answers on' 'antwoordt op') 127.0.0.1:$LEGAL_PORT"
  elif [ "$MODE" = run ]; then todo "legal $(t 'does not answer yet: docker logs rerun-mcp-legal' 'antwoordt nog niet: docker logs rerun-mcp-legal')"; fi
  if [[ $(curl -fsS -m 8 "$LEGAL_URL/index.html" 2>/dev/null) == *rerun-mcp-legal* ]]; then ok "$LEGAL_URL/ $(t 'answers' 'antwoordt')"
  else
    site=${RERUN_APP_URL#https://}; site=${site%%/*}
    if [ "$PROXY_KIND" = caddy-dev ]; then
      todo "$LEGAL_URL/ $(t "does not answer yet. In the proxy's wildcard block, ABOVE the handle for $site, then reload:" "antwoordt nog niet. In het wildcard-blok van de proxy, BOVEN de handle voor $site, en herlaad:")"
      printf '\t@legal {\n\t\thost %s\n\t\tpath /legal /legal/*\n\t}\n\thandle @legal {\n\t\tredir /legal /legal/ 308\n\t\timport dev_proxy %s\n\t}\n' "$site" "$LEGAL_PORT" | sed 's/^/      /'
    else
      todo "$LEGAL_URL/ $(t "does not answer yet. In the proxy's site block for $site (it goes before its reverse_proxy by itself), then reload:" "antwoordt nog niet. In het site-blok van de proxy voor $site (gaat vanzelf voor zijn reverse_proxy), en herlaad:")"
      printf '\t# The Microsoft apps'"'"' privacy, terms and admin page (rerun-mcp, container legal).\n\t@legal path /legal /legal/*\n\thandle @legal {\n\t\tredir /legal /legal/ 308\n\t\treverse_proxy 127.0.0.1:%s\n\t}\n' "$LEGAL_PORT" | sed 's/^/      /'
    fi
  fi
  # The app registrations link to these pages: rerun-azure-apps.sh sets them, in this server's tenant.
  info "$(t 'Microsoft apps (name, privacy, terms, admin return page): in Azure Cloud Shell of the tenant that owns them:' 'Microsoft-apps (naam, privacy, voorwaarden, terugkeerpagina beheerder): in Azure Cloud Shell van de tenant die ze bezit:')"
  info "  RERUN_URLS='${RERUN_APP_URL%/}' RERUN_APPS_BRAND='${LEGAL_BRAND:-Rerun Apps by $(d=${RERUN_APP_URL#https://}; d=${d%%/*}; echo "${d#rerun.}")}' MS365_WORK_CLIENT_ID=${MS365_WORK_CLIENT_ID:-} MS365_PERSONAL_CLIENT_ID=${MS365_PERSONAL_CLIENT_ID:-} bash rerun-azure-apps.sh plan"
fi

# ---- 4. proxy ----------------------------------------------------------------------
step "$(t 'Public names (proxy)' 'Publieke namen (proxy)')"
block() { # $1 app short name, $2 port
  local h; h=$(host_of "$1")
  case "$PROXY_KIND" in
    caddy-dev) printf '\t@%s host %s\n\thandle @%s {\n\t\timport dev_proxy %s\n\t}\n' "$1" "$h" "$1" "$2" ;;
    # caddy-host: one *.apps site per server with a (rerun_apps) map (name -> port), which is also
    # the list of names that get a certificate. A new app is one line in that map.
    *)         printf '%s %s\n' "$h" "$2" ;;
  esac
}
for a in "${APPS[@]}"; do
  short=$( [ "$a" = ms365-work ] && echo ms365 || echo outlook ); port_var=$( [ "$a" = ms365-work ] && echo MS365_WORK_PORT || echo MS365_PERSONAL_PORT )
  url="https://$(host_of "$short")/.well-known/oauth-protected-resource"
  if curl -fsS -m 8 "$url" >/dev/null 2>&1; then ok "$(host_of "$short") $(t 'answers' 'antwoordt')"
  else
    if [ "$PROXY_KIND" = caddy-dev ]; then hint=$(t 'does not answer yet. Add to the proxy, then reload it:' 'antwoordt nog niet. Zet dit in de proxy en herlaad hem:')
    else hint=$(t "does not answer yet. Add this line to (rerun_apps) in the proxy's Caddyfile, then reload it:" "antwoordt nog niet. Zet deze regel in (rerun_apps) in de Caddyfile van de proxy en herlaad hem:"); fi
    todo "$(host_of "$short") $hint"
    block "$short" "${!port_var}" | sed 's/^/      /'
  fi
done
# Rerun only connects to MCP servers that resolve to a PUBLIC address (SSRF guard).
# A local DNS rewrite (AdGuard) that answers a LAN address makes the connect fail with
# "<host> is not a public host": then the Rerun app and engine need extra_hosts.
for short in ms365 outlook; do
  h=$(host_of "$short"); ip=$(getent ahostsv4 "$h" | awk 'NR==1{print $1}')
  if [[ "$ip" =~ ^(10\.|127\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.|169\.254\.|100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.) ]]; then
    if grep -qs "$h:" "$RERUN_DIR/docker-compose.yml"; then ok "$h: $(t "LAN address here, but extra_hosts in $RERUN_DIR/docker-compose.yml" "hier een LAN-adres, maar extra_hosts in $RERUN_DIR/docker-compose.yml")"
    else todo "$h $(t "resolves to $ip here: Rerun refuses that (not a public host). In $RERUN_DIR/docker-compose.yml, app and engine:" "wijst hier naar $ip: Rerun weigert dat (not a public host). In $RERUN_DIR/docker-compose.yml, app en engine:")"
      info "      extra_hosts: [\"$h:${FRONT_DOOR_IP:-<$(t 'public IP of the front door' 'publiek IP van de voordeur')>}\"]"; fi
  fi
done
WILD=$(host_of '*'); FD=${FRONT_DOOR_HOST:-$(t 'the front door' 'de voordeur')}
case "$PROXY_KIND" in
  caddy-dev) info "$(t "dev: inside the $WILD block of the proxy, above its catch-all. DNS: that wildcard already covers it." "dev: in het $WILD-blok van de proxy, boven de catch-all. DNS: die wildcard dekt het al.")" ;;
  *) info "$(t "production: DNS $WILD CNAME $FD, once. A server behind $FD also needs its SNI route there." "productie: DNS $WILD CNAME $FD, één keer. Een server achter $FD heeft daar ook de SNI-route nodig.")" ;;
esac

# ---- 5. catalog --------------------------------------------------------------------
step "$(t "Rerun's app catalog" 'De app-catalogus van Rerun')"
work_url=""; personal_url=""
[[ " ${APPS[*]} " == *" ms365-work "* ]] && work_url="$MS365_WORK_PUBLIC_URL"
[[ " ${APPS[*]} " == *" ms365-personal "* ]] && personal_url="$MS365_PERSONAL_PUBLIC_URL"
# Gmail: Google's own server, nothing to run here; only the sign-in client in Rerun's .env (patches/008).
gmail=off
if [ ! -f "$RERUN_ENV_FILE" ]; then info "$(t "Gmail skipped: $RERUN_ENV_FILE not found (RERUN_ENV_FILE in mcp.conf)" "Gmail overgeslagen: $RERUN_ENV_FILE niet gevonden (RERUN_ENV_FILE in mcp.conf)")"
else grep -q '^RERUN_GMAIL_MCP_CLIENT_ID=..*' "$RERUN_ENV_FILE" && gmail=on
  [ "$gmail" = on ] || info "$(t "Gmail skipped: RERUN_GMAIL_MCP_CLIENT_ID is empty in $RERUN_ENV_FILE" "Gmail overgeslagen: RERUN_GMAIL_MCP_CLIENT_ID is leeg in $RERUN_ENV_FILE")"; fi
psql_db() { docker exec -i "$RERUN_DB_CONTAINER" psql -h localhost -U postgres -d postgres -v ON_ERROR_STOP=1 -qtA "$@"; }
if [ "$(docker inspect -f '{{.State.Running}}' "$RERUN_DB_CONTAINER" 2>/dev/null)" != true ]; then
  todo "$(t "Rerun's database ($RERUN_DB_CONTAINER) is not running: start Rerun, then run this again. The MCP containers are up; only the catalog waits." "Rerun's database ($RERUN_DB_CONTAINER) draait niet: start Rerun en draai dit opnieuw. De MCP-containers draaien; alleen de catalogus wacht.")"
  exit 1
fi
composio=$(psql_db -c "select count(*) from public.services s where s.enabled and s.manifest ? 'authMethods' and jsonb_array_length(s.manifest->'authMethods')>0 and not exists (select 1 from jsonb_array_elements(s.manifest->'authMethods') m where m->>'kind' not in ('composio','managed','app'))")
if [ "$MODE" = run ]; then
  # Rerun compiles an app's skill into each account when it connects and keeps that copy: a changed
  # skill here reaches new accounts only. Existing ones get it when renamed (pencil; Microsoft 365, whose
  # skill names the account) or connected again (Outlook.com, Gmail). Say so when the skills changed.
  skills_sum="select md5(string_agg(slug || coalesce(manifest->>'skills',''), '|' order by slug)) from public.services where slug in ('microsoft-365','outlook-com','gmail-personal')"
  skills_before=$(psql_db -At -c "$skills_sum" 2>/dev/null || true)
  psql_db -v app_url="${RERUN_APP_URL%/}" -v work_url="$work_url" -v personal_url="$personal_url" -v gmail="$gmail" < catalog.sql | sed 's/^/  /'
  if [ "$(psql_db -At -c "$skills_sum" 2>/dev/null || true)" != "$skills_before" ]; then
    todo "$(t 'the coworker instructions (skills) changed: existing accounts keep the old text until renamed (Microsoft 365: Vault -> the account -> pencil, save) or connected again (Outlook.com, Gmail)' 'de instructies voor coworkers (skills) zijn gewijzigd: bestaande accounts houden de oude tekst tot ze hernoemd worden (Microsoft 365: Vault -> het account -> potlood, opslaan) of opnieuw verbonden (Outlook.com, Gmail)')"
  fi
  ok "$(t 'catalog updated; apps hidden that only connect through an intermediary (Composio, Rerun hub):' 'catalogus bijgewerkt; apps verborgen die alleen via een tussenpartij verbinden (Composio, Rerun-hub):') $composio"
else
  [ "$composio" -gt 0 ] && todo "$(t 'would hide' 'zou verbergen') $composio $(t 'apps that only connect through an intermediary' 'apps die alleen via een tussenpartij verbinden')" || ok "$(t 'no intermediary-only apps visible' 'geen tussenpartij-apps zichtbaar')"
  apps="microsoft-365 outlook-com"; [ "$gmail" = on ] && apps="$apps gmail-personal"
  for s in $apps; do
    e=$(psql_db -c "select enabled from public.services where slug='$s'")
    [ "$e" = t ] && ok "$s $(t 'is in the catalog' 'staat in de catalogus')" || todo "$(t 'would add' 'zou toevoegen') $s"
  done
fi

# ---- done --------------------------------------------------------------------------
printf '\n'
if [ "$TODO" -eq 0 ]; then
  printf '%s%s✓ %s%s\n' "$B" "$GRN" "$(t 'Ready. In Rerun: Apps -> Microsoft 365, Outlook.com or Gmail -> Sign in.' 'Klaar. In Rerun: Apps -> Microsoft 365, Outlook.com of Gmail -> Sign in.')" "$R"
else
  printf '%s%s○ %s %s%s\n' "$B" "$YEL" "$TODO" "$(t 'point(s) open, see above.' 'punt(en) open, zie hierboven.')" "$R"
  [ "$MODE" = plan ] && info "$(t 'Then: bash mcp-apps.sh run' 'Daarna: bash mcp-apps.sh run')"
fi
# Open points are reported above, not a failure: deploy.sh all goes on to the next server.
exit 0
