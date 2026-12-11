#!/usr/bin/env bash
# What the Microsoft 365 (Work) coworker tools really did on this server: from the logs of the guard
# (rerun-mcp-ms365-work) and of the server behind it (rerun-mcp-ms365-work-server), not from what a
# coworker says it did. Read only. Runs in the deployed rerun-mcp folder.
#
#   bash tests/tool-log.sh [since] [--coverage]
#
#   since       how far back: 30m, 2h, 1d, 2026-12-11T09:00 (default 1h)
#   --coverage  also: which tools of tests/ms365.md answered with success at least once in that
#               time, and which not yet (the list to work through in tests/tool-tests.md)
#
# Per call: time, guard decision (call/refused, own/shared/invalid, mailbox), then what Graph did
# (tool, method, path, status, error code) and as whom (the signed-in account).
# The containers' logs start at their last deploy.
set -euo pipefail
cd "$(dirname "$0")"

SINCE=1h; COVERAGE=0
for a in "$@"; do
  case $a in
    --coverage) COVERAGE=1 ;;
    -h|--help) sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) SINCE=$a ;;
  esac
done
SERVER=$(grep -E '^SERVER_NAME=' ../mcp.conf 2>/dev/null | tail -1 | cut -d= -f2- || true); SERVER=${SERVER:-$(hostname)}

# docker takes hours, not days: 1d -> 24h, 7d -> 168h
[[ $SINCE =~ ^([0-9]+)d$ ]] && SINCE="$(( BASH_REMATCH[1] * 24 ))h"

TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
for c in guard:rerun-mcp-ms365-work server:rerun-mcp-ms365-work-server; do
  docker logs --since "$SINCE" "${c#*:}" > "$TMP/${c%%:*}.log" 2> "$TMP/err" || { echo "docker logs ${c#*:}: $(head -1 "$TMP/err")" >&2; exit 1; }
  cat "$TMP/err" >> "$TMP/${c%%:*}.log"   # the containers log to stderr too
done
GUARD_VERSION=$(docker logs rerun-mcp-ms365-work 2>&1 | grep -o '"event":"guard.listening","version":"[^"]*' | tail -1 | sed 's/.*"//' || true)
export GUARD_VERSION=${GUARD_VERSION:-unknown}
grep -o '`[a-z0-9-]*` |' ms365.md | tr -d '` |' | sort -u > "$TMP/tools.txt"
python3 -I - "$TMP" "$COVERAGE" "$SERVER" "$SINCE" <<'PY'
import json, sys, os
tmp, coverage, server, since = sys.argv[1], sys.argv[2] == '1', sys.argv[3], sys.argv[4]

def lines(name):
    with open(os.path.join(tmp, name), encoding='utf-8', errors='replace') as f:
        for raw in f:
            raw = raw.strip()
            if raw.startswith('{'):
                try: yield json.loads(raw)
                except ValueError: pass

events = []
for d in lines('guard.log'):
    if d.get('event') in ('guard.call', 'guard.refused'):
        events.append((d.get('time', ''), 'guard', d))
for d in lines('server.log'):
    m = d.get('message')
    if isinstance(m, dict) and m.get('event') == 'tool.call':
        events.append((d.get('timestamp', ''), 'graph', m))
events.sort(key=lambda e: e[0])

print(f'{server} (guard {os.environ.get("GUARD_VERSION", "unknown")}), since {since}: {sum(1 for e in events if e[1] == "guard")} guard decisions, '
      f'{sum(1 for e in events if e[1] == "graph")} Graph calls\n')
for t, kind, d in events:
    clock = t[11:19]
    if kind == 'guard':
        verdict = 'REFUSED' if d['event'] == 'guard.refused' else 'call'
        where = d.get('mailbox') or ''
        line = f'{clock}  guard  {verdict:<7} {d.get("tool",""):<38} {d.get("mode",""):<7} {where}'
        if verdict == 'REFUSED': line += f'\n{"":10}{d.get("reason","")[:110]}'
        print(line)
    else:
        path = (d.get('target_resource') or {}).get('id', '') or ''
        path = path.replace('%40', '@')[:60]
        err = d.get('error_code') or ''
        who = d.get('user_principal_name') or ''
        print(f'{clock}  graph  {d.get("http_status","")!s:<7} {d.get("tool",""):<38} {d.get("http_method",""):<6} {path} {err} [{who}]')

if coverage:
    tools = [t.strip() for t in open(os.path.join(tmp, 'tools.txt')) if t.strip()]
    ok = {d.get('tool') for _, k, d in events if k == 'graph' and d.get('status') == 'success'}
    failed = {d.get('tool') for _, k, d in events if k == 'graph' and d.get('status') != 'success'} - ok
    refused = {d.get('tool') for _, k, d in events if k == 'guard' and d['event'] == 'guard.refused'}
    done = [t for t in tools if t in ok]
    todo = [t for t in tools if t not in ok]
    print(f'\nCoverage: {len(done)} of {len(tools)} tools answered with success')
    if failed: print('  only failed so far: ' + ', '.join(sorted(failed)))
    if refused: print('  refused by the guard (tested the guard, not the tool): ' + ', '.join(sorted(refused)))
    print('  not yet:')
    for t in todo: print(f'    {t}')
PY
