#!/usr/bin/env bash
# Fills in docs/tool-tests.md for this server: the TEST_* addresses come from its mcp.conf
# (servers/<server>.conf in the config folder), so the plan in the repo stays generic.
#
#   bash tests/tool-tests.sh        in the deployed rerun-mcp folder; writes tests/tool-tests.<server>.md
set -euo pipefail
cd "$(dirname "$0")"
val() { grep -E "^$1=" ../mcp.conf | tail -1 | cut -d= -f2- | sed "s/^['\"]//; s/['\"]$//"; }
SERVER=$(val SERVER_NAME); SERVER=${SERVER:-this-server}
VARS=(TEST_SHARED TEST_SHARED_NONE TEST_OUTSIDE)
# Optional: only round 0 (a fresh connection) uses it; unset, that round says so.
OPTIONAL=(TEST_FRESH)
missing=()
for v in "${VARS[@]}"; do [ -n "$(val "$v")" ] || missing+=("$v"); done
[ ${#missing[@]} -eq 0 ] || { echo "not set in mcp.conf: ${missing[*]} (set them in servers/$SERVER.conf of the config folder, deploy again)" >&2; exit 1; }
out=tool-tests.$SERVER.md
text=$(cat tool-tests.md)
for v in "${VARS[@]}"; do text=${text//"\${$v}"/$(val "$v")}; done
for v in "${OPTIONAL[@]}"; do text=${text//"\${$v}"/$(val "$v" | grep . || echo "<$v not set: scripts/rerun-azure-apps.sh test-mailboxes>")}; done
if grep -q '\${TEST_' <<<"$text"; then echo "unknown placeholder left: $(grep -o '\${TEST_[A-Z_]*}' <<<"$text" | sort -u | tr '\n' ' ')" >&2; exit 1; fi
{ echo "<!-- Made by tests/tool-tests.sh on $(date -I) for $SERVER: do not edit, change the config and run it again. -->"; echo "$text"; } > "$out"
echo "$PWD/$out"
for v in "${VARS[@]}" "${OPTIONAL[@]}"; do printf '  %-17s %s\n' "$v" "$(val "$v")"; done
