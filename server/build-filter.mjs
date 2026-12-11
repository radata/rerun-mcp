// Build step of Dockerfile.ms365: writes /etc/ms365-tools.txt, the allow list the containers start
// with (--enabled-tools-file): the server's own mail and calendar preset, plus the shared-mailbox mail
// tools, minus tools-off.txt, plus get-current-user (so a coworker can tell which address a connection
// belongs to).
//
// Shared-mailbox mail tools (`*-shared-mailbox-*`, /users/{mailbox}/...): only registered by a server
// started with --org-mode (the Work container). The Personal container gets the same list, but
// without --org-mode the server drops them itself: personal accounts have no shared mailboxes.
// Which mailboxes they reach is decided per call by Exchange: Full Access (read, drafts) and Send As
// or Send on Behalf (send) of the signed-in user. Shared calendars stay off (not in this list).
import { getCombinedPresetPattern } from '/usr/local/lib/node_modules/@softeria/ms-365-mcp-server/dist/tool-categories.js'
import { readFileSync, writeFileSync } from 'node:fs'

const pkg = '/usr/local/lib/node_modules/@softeria/ms-365-mcp-server'
const preset = getCombinedPresetPattern(['mail', 'calendar'], {})
// The preset is a regex of literal names; refuse anything else rather than guess.
if (/[.*+[\\]/.test(preset.replace(/\(\?:/g, ''))) { console.error('the preset is not a plain list of names any more:', preset); process.exit(1) }
const presetNames = [...new Set(preset.match(/[a-z][a-z0-9-]*[a-z0-9]/g))]

const endpoints = JSON.parse(readFileSync(`${pkg}/dist/endpoints.json`, 'utf8'))

// Fix for this server version: the Outlook delta tools return an @odata.deltaLink but take no
// parameter to pass it back (only `skiptoken`, which refuses a $deltatoken link), so the "index point"
// never gets past the first call (tested 2026-12-11: the second list-mail-folder-messages-delta call
// was refused before Graph). The server's own `deltaToken` flag adds a `token` parameter that turns the
// link into $deltatoken; OneDrive and To Do tools already have it. Set it on the Outlook ones too.
// Drop this once the server sets it itself (the build says so).
const DELTA = ['list-mail-folder-messages-delta', 'list-calendar-view-delta', 'list-calendar-events-delta']
for (const name of DELTA) {
  const e = endpoints.find(x => x.toolName === name)
  if (!e) { console.error('delta tool missing from this server version:', name); process.exit(1) }
  if (e.deltaToken) console.log(`delta fix: ${name} already has deltaToken; this fix can go`)
  e.deltaToken = true
}
writeFileSync(`${pkg}/dist/endpoints.json`, JSON.stringify(endpoints, null, 2))
const shared = endpoints
  .filter(e => /-shared-mailbox(-|$)/.test(e.toolName) && e.pathPattern.startsWith('/users/{user-id}/'))
  .map(e => e.toolName)
// The Work connector's skill points at these by name; refuse a version that lost them.
for (const need of ['list-shared-mailbox-messages', 'get-shared-mailbox-message', 'send-shared-mailbox-mail', 'create-shared-mailbox-draft']) {
  if (!shared.includes(need)) { console.error('shared-mailbox tool missing from this server version:', need); process.exit(1) }
}

const names = [...new Set([...presetNames, ...shared])]
const off = readFileSync('/etc/ms365-tools-off.txt', 'utf8').split('\n').map(l => l.replace(/#.*/, '').trim()).filter(Boolean)
const unknown = off.filter(n => !names.includes(n))
if (unknown.length) { console.error('tools-off.txt names tools this server does not have (renamed?):', unknown.join(' ')); process.exit(1) }
const on = names.filter(n => !off.includes(n))
writeFileSync('/etc/ms365-tools.txt', `^(?:${on.join('|')})$\n^get-current-user$\n`)
console.log(`filter: ${on.length} of ${names.length} tools (${presetNames.length} preset + ${shared.length} shared-mailbox), + get-current-user; off: ${off.join(' ')}`)
