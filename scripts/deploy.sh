#!/usr/bin/env bash
# Puts the MCP apps (Microsoft 365, Outlook.com) on a Rerun server and runs mcp-apps.sh there.
#
#   bash scripts/deploy.sh <server> [plan|run]     server = a servers/<server>.conf; plan is the default
#   bash scripts/deploy.sh all [plan|run]          every servers/*.conf, one after the other, stops at the
#                                                  first failure; a server with DEPLOY_ALL=no is left out
#
# plan changes no container and no catalog on the server, but it does copy the files over.
# The server gets REMOTE_DIR/rerun-mcp (next to its rerun/), with an mcp.conf made of the
# config folder's mcp.conf (shared) followed by its servers/<server>.conf (that server).
# This repo is the source; what is on a server is a deployed copy of server/: edit here, deploy again.
#
# The config folder is outside the repo: RERUN_MCP_CONF, or ../rerun-mcp-conf next to it.
# The repo itself only has mcp.conf.example and servers/example.conf.
# Started with sh (dash on Debian)? Go on in bash. This line must stay plain POSIX sh.
[ -n "${BASH_VERSION:-}" ] || exec bash "$0" "$@"
set -euo pipefail
# Work from the repo root: this script lives in scripts/.
cd "$(dirname "$0")/.."
CFG=${RERUN_MCP_CONF:-../rerun-mcp-conf}
[ -d "$CFG" ] || { echo "no config folder $CFG: make it from mcp.conf.example and servers/example.conf (or set RERUN_MCP_CONF)" >&2; exit 1; }
CFG=$(cd "$CFG" && pwd)
servers() { ls "$CFG"/servers/*.conf 2>/dev/null | sed 's#.*/##; s#\.conf$##' | tr '\n' ' '; }
# Server and mode in either order; a stray comma is ignored.
SERVER=; MODE=plan
for a in "$@"; do case ${a%,} in plan|run) MODE=${a%,} ;; *) SERVER=${a%,} ;; esac; done
[ -n "$SERVER" ] || { echo "usage: bash scripts/deploy.sh <server>|all [plan|run]   servers: $(servers)" >&2; exit 64; }
# all: every server of the config folder (their names live there, not in this repo).
if [ "$SERVER" = all ]; then
  done_=(); skipped=()
  for s in $(servers); do
    if grep -qE "^DEPLOY_ALL=['\"]?no" "$CFG/servers/$s.conf"; then skipped+=("$s"); continue; fi
    echo; bash "$0" "$s" "$MODE" || { echo; echo "stopped at $s (done: ${done_[*]:-none}; not started: the rest)" >&2; exit 1; }
    done_+=("$s")
  done
  echo; echo "== all ($MODE): ${done_[*]:-none}${skipped[*]:+; left out (DEPLOY_ALL=no): ${skipped[*]}}"
  exit 0
fi
CONF=$CFG/servers/$SERVER.conf; SHARED=$CFG/mcp.conf
[ -f "$CONF" ] || { echo "no $CONF (servers: $(servers)); start from servers/example.conf" >&2; exit 1; }
[ -f "$SHARED" ] || { echo "no $SHARED: copy mcp.conf.example there and fill it in" >&2; exit 1; }

# A key in both files would leave which one wins to whoever reads it: refuse instead.
keys() { sed -n 's/^\([A-Z0-9_]*\)=.*/\1/p' "$1" | sort; }
dup=$(comm -12 <(keys "$SHARED") <(keys "$CONF"))
[ -z "$dup" ] || { echo "in both $SHARED and $CONF: $dup (keep it in one)" >&2; exit 1; }
# Unfilled placeholders (<...>) or empty required values stop here, before anything is copied.
bad=$(cat "$SHARED" "$CONF" | grep -E '^[A-Z0-9_]+=' | grep -E '<|=$' | grep -vE '^MS365_(WORK|PERSONAL)_CLIENT_ID=$' || true)
[ -z "$bad" ] || { echo "not filled in yet:"; echo "$bad" | sed 's/^/  /'; exit 1; } >&2

# shellcheck disable=SC1090
SSH_HOST=; SSH_PORT=22; DOCKER_USER=; REMOTE_DIR=; source "$CONF"
DIR=$REMOTE_DIR/rerun-mcp
if [ "$SSH_HOST" = local ]; then on() { bash -c "$*"; }; WHERE="this machine"
else on() { ssh -p "$SSH_PORT" "$DOCKER_USER@$SSH_HOST" "$@"; }; WHERE="$DOCKER_USER@$SSH_HOST:$SSH_PORT"; fi

STAGE=$(mktemp -d); trap 'rm -rf "$STAGE"' EXIT
{ echo "# Made by deploy.sh on $(date -I) from rerun-mcp: mcp.conf + servers/$SERVER.conf of its config folder."
  echo "# This is a deployed copy: edit the config folder and deploy again, not this file."
  echo; cat "$SHARED"; echo; echo "# ---- servers/$SERVER.conf"; cat "$CONF"
  # The public URLs, from MCP_HOST_PATTERN (mcp-apps.sh derives the same): with them in the file,
  # a plain docker compose in the deployed folder renders without mcp-apps.sh.
  pat=$(sed -n 's/^MCP_HOST_PATTERN=//p' "$CONF")
  echo; echo "# ---- derived by deploy.sh"
  echo "RERUN_MCP_VERSION=$(tr -d '[:space:]' < server/VERSION)"
  echo "MS365_WORK_PUBLIC_URL=https://${pat//\{app\}/ms365}"
  echo "MS365_PERSONAL_PUBLIC_URL=https://${pat//\{app\}/outlook}"
  if grep -qE "^MCP_PUBLIC_DNS=['\"]?yes" "$CONF"; then
    echo "COMPOSE_FILE=docker-compose.yml:docker-compose.public-dns.yml"; fi; } > "$STAGE/mcp.conf"
# docker compose reads .env by itself: plain docker compose ps / logs / down work in that folder.
ln -s mcp.conf "$STAGE/.env"
# Everything in server/ goes, so a new file there cannot be forgotten here.
cp -R server/. "$STAGE/"
# The coworker test plan (generic; tests/tool-tests.sh fills in the TEST_* addresses of mcp.conf) and
# the tool list tests/tool-log.sh --coverage counts against.
cp docs/tool-tests.md tools/ms365.md "$STAGE/tests/"
echo "== $SERVER: $WHERE  ~/$DIR  (rerun-mcp $(tr -d '[:space:]' < server/VERSION))"

# The loopback ports must be free, or already ours (LEGAL_PORT only when set).
for v in MS365_WORK_PORT MS365_PERSONAL_PORT LEGAL_PORT; do
  p=$(sed -n "s/^$v=//p" "$CONF" | tr -d "\"'")
  [ -n "$p" ] || continue
  owner=$(on "docker ps --format '{{.Names}} {{.Ports}}' | grep -F '127.0.0.1:$p->' | cut -d' ' -f1" || true)
  if [ -n "$owner" ] && [[ $owner != rerun-mcp-* ]]; then echo "port $p is taken by $owner: change $v in $CONF" >&2; exit 1; fi
  if [ -z "$owner" ] && on "ss -Hltn 'sport = :$p' | grep -q ."; then echo "port $p is in use on $SERVER: change $v in $CONF" >&2; exit 1; fi
done
echo "   ports free (or already ours)"

on "mkdir -p ~/$DIR && cd ~/$DIR && tar -xzf -" < <(tar -C "$STAGE" -cz .)
echo "   files copied"
# The deployed folder holds exactly server/ + mcp.conf (+ legal-site/): whatever else is there is left over from
# an older layout (a removed or renamed file) and goes, so nobody runs a stale copy by mistake.
# legal-site/ is made on the server (mcp-apps.sh renders the legal pages into it) and mounted by the
# legal container: it stays.
KEEP="$(ls -A "$STAGE" | tr '\n' ' ') legal-site"
gone=$(on "cd ~/$DIR && for f in \$(ls -A); do case ' $KEEP ' in *\" \$f \"*) ;; *) rm -rf -- \"\$f\" && echo \"\$f\" ;; esac; done" | tr '\n' ' ')
[ -z "${gone// /}" ] || echo "   removed, no longer part of it: $gone"
on "cd ~/$DIR && bash mcp-apps.sh $MODE"
