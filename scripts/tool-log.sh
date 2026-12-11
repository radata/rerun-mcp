#!/usr/bin/env bash
# Runs tests/tool-log.sh of a deployed server from here (locally or over ssh), so the coworker tests
# can be followed from the repo too. The script itself lives in server/tests/ and is deployed.
#
#   bash scripts/tool-log.sh <server> [since] [--coverage]      server = a servers/<server>.conf
set -euo pipefail
cd "$(dirname "$0")/.."
CONF_DIR=${RERUN_MCP_CONF:-../rerun-mcp-conf}
SERVER=${1:-}; CONF="$CONF_DIR/servers/$SERVER.conf"
[ -n "$SERVER" ] && [ -f "$CONF" ] || { echo "usage: bash scripts/tool-log.sh <server> [since] [--coverage]; servers: $(ls "$CONF_DIR/servers" | sed 's/\.conf$//' | tr '\n' ' ')" >&2; exit 64; }
shift
val() { grep -E "^$1=" "$CONF" | tail -1 | cut -d= -f2- | sed "s/^['\"]//; s/['\"]$//"; }
SSH_HOST=$(val SSH_HOST); DIR="$(val REMOTE_DIR)/rerun-mcp"
args=$(printf '%q ' "$@")
if [ "$SSH_HOST" = local ]; then bash ~/"$DIR"/tests/tool-log.sh "$@"
else port=$(val SSH_PORT); ssh -p "${port:-22}" -o BatchMode=yes "$(val DOCKER_USER)@$SSH_HOST" "bash ~/$DIR/tests/tool-log.sh $args"; fi
