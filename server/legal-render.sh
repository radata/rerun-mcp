#!/usr/bin/env bash
# The legal pages of this server's Microsoft apps: privacy statement, terms of use, a page for IT
# administrators of other organisations, and the page Microsoft returns to after an admin approved the
# Work app. English at /legal/<page>.html, Dutch at /legal/nl/<page>.html, served by the legal container
# (docker-compose.yml) on <RERUN_APP_URL>/legal/ through the proxy. mcp-apps.sh runs this; by hand:
#
#   set -a; . ./mcp.conf; set +a; bash legal-render.sh /tmp/out
#
# Reads from the environment (mcp.conf, LEGAL_* keys: see servers/example.conf of the repo). Renders into
# <out-dir>/legal/. Prints the keys still open, missing or a [placeholder], as one line: OPEN KEY KEY ...
# (nothing when complete). An open key is shown on the page as [KEY], so the pages work before the
# company details are known, and nobody mistakes a placeholder for the real text.
set -euo pipefail
# bash 5.2: & in a ${x//a/b} replacement means "the match"; these values are text, never patterns.
shopt -u patsub_replacement 2>/dev/null || true
OUT=${1:?usage: legal-render.sh <out-dir>}
SRC="$(cd "$(dirname "$0")" && pwd)/legal"

esc() { local s=$1; s=${s//&/&amp;}; s=${s//</&lt;}; s=${s//>/&gt;}; s=${s//\"/&quot;}; printf '%s' "$s"; }
urlenc() { local s=$1 i c o=""; for ((i = 0; i < ${#s}; i++)); do c=${s:i:1}
  case $c in [A-Za-z0-9.~_-]) o+=$c ;; *) printf -v c '%%%02X' "'$c"; o+=$c ;; esac; done; printf '%s' "$o"; }

OPEN=()
declare -A T      # token -> HTML-escaped value
declare -A DROP   # optional token left empty: the template lines holding it go
# $1 token, $2 key, $3 required|optional, $4 default
put() {
  local v=${!2:-}; [ -n "$v" ] || v=${4:-}
  if [[ $v == \[* ]] || { [ -z "$v" ] && [ "$3" = required ]; }; then OPEN+=("$2"); [ -n "$v" ] || v="[$2]"; fi
  if [ -z "$v" ]; then DROP[$1]=1; else T[$1]=$(esc "$v"); fi
}

SITE=${RERUN_APP_URL:?RERUN_APP_URL not set (mcp.conf)}; SITE=${SITE%/}
DOMAIN=${SITE#https://}; DOMAIN=${DOMAIN%%/*}; DOMAIN=${DOMAIN%%:*}; DOMAIN=${DOMAIN#rerun.}
put BRAND        LEGAL_BRAND      optional "Rerun Apps by $DOMAIN"
BRAND_TEXT=${LEGAL_BRAND:-Rerun Apps by $DOMAIN}
T[WORK_APP]=$(esc "$BRAND_TEXT - Work"); T[PERSONAL_APP]=$(esc "$BRAND_TEXT - Personal")
put COMPANY      LEGAL_COMPANY    required
put CONTACT      LEGAL_CONTACT    required
put HOSTING      LEGAL_HOSTING    required
put AI           LEGAL_AI         required
put ADDRESS      LEGAL_ADDRESS    optional
put KVK          LEGAL_KVK        optional
put PROCESSORS   LEGAL_PROCESSORS optional
put UPDATED      LEGAL_UPDATED    optional "${RERUN_MCP_VERSION:0:10}"
put WORK_CLIENT_ID MS365_WORK_CLIENT_ID required
T[SITE]=$(esc "$SITE"); T[VERSION]=$(esc "${RERUN_MCP_VERSION:-}")
# Admin consent for the whole organisation (v2: every permission the app registration lists).
# Microsoft returns to consent-done.html, which rerun-azure-apps.sh registers as a return address.
T[CONSENT_URL]=$(esc "https://login.microsoftonline.com/organizations/v2.0/adminconsent?client_id=${MS365_WORK_CLIENT_ID:-}&scope=$(urlenc https://graph.microsoft.com/.default)&redirect_uri=$(urlenc "$SITE/legal/consent-done.html")")

LAYOUT=$(<"$SRC/layout.html")
rm -rf "$OUT/legal"; mkdir -p "$OUT/legal/nl"
for lang in en nl; do
  if [ $lang = en ]; then dir="$OUT/legal"; sw=nl/; T[LANG]=en; T[OTHER_LANG]=nl; T[OTHER_LANG_NAME]=Nederlands; T[UPDATED_LABEL]=Updated
    T[NAV]='<a href="index.html">About</a><a href="privacy.html">Privacy</a><a href="terms.html">Terms</a><a href="admin.html">IT admins</a>'
  else dir="$OUT/legal/nl"; sw=../; T[LANG]=nl; T[OTHER_LANG]=en; T[OTHER_LANG_NAME]=English; T[UPDATED_LABEL]=Bijgewerkt
    T[NAV]='<a href="index.html">Over</a><a href="privacy.html">Privacy</a><a href="terms.html">Voorwaarden</a><a href="admin.html">IT-beheer</a>'; fi
  for f in "$SRC/$lang"/*.html; do
    page=$(basename "$f"); body=$(<"$f")
    title=$(sed -n '1s/^<!-- title: \(.*\) -->$/\1/p' "$f"); body=${body#*$'\n'}
    for k in "${!DROP[@]}"; do body=$(printf '%s\n' "$body" | grep -vF "{{$k}}" || true); done
    html=${LAYOUT//\{\{BODY\}\}/$body}
    html=${html//\{\{TITLE\}\}/$(esc "$title")}; html=${html//\{\{SWITCH\}\}/$sw$page}
    for k in "${!T[@]}"; do html=${html//\{\{$k\}\}/${T[$k]}}; done
    [[ $html != *'{{'* ]] || { echo "legal-render: unfilled token in $lang/$page: $(grep -o '{{[A-Z_]*}}' <<<"$html" | sort -u | tr '\n' ' ')" >&2; exit 1; }
    printf '%s\n' "$html" > "$dir/$page"
  done
done
chmod -R a+rX "$OUT/legal"
[ ${#OPEN[@]} -eq 0 ] || echo "OPEN ${OPEN[*]}"
