// Build step of Dockerfile.ms365: writes /etc/ms365-tools.txt, the allow list the containers start
// with (--enabled-tools-file): the server's own mail and calendar preset, minus tools-off.txt, plus
// get-current-user (so a coworker can tell which address a connection belongs to).
import { getCombinedPresetPattern } from '/usr/local/lib/node_modules/@softeria/ms-365-mcp-server/dist/tool-categories.js'
import { readFileSync, writeFileSync } from 'node:fs'

const preset = getCombinedPresetPattern(['mail', 'calendar'], {})
// The preset is a regex of literal names; refuse anything else rather than guess.
if (/[.*+[\\]/.test(preset.replace(/\(\?:/g, ''))) { console.error('the preset is not a plain list of names any more:', preset); process.exit(1) }
const names = [...new Set(preset.match(/[a-z][a-z0-9-]*[a-z0-9]/g))]
const off = readFileSync('/etc/ms365-tools-off.txt', 'utf8').split('\n').map(l => l.replace(/#.*/, '').trim()).filter(Boolean)
const unknown = off.filter(n => !names.includes(n))
if (unknown.length) { console.error('tools-off.txt names tools the preset does not have (renamed?):', unknown.join(' ')); process.exit(1) }
const on = names.filter(n => !off.includes(n))
writeFileSync('/etc/ms365-tools.txt', `^(?:${on.join('|')})$\n^get-current-user$\n`)
console.log(`filter: ${on.length} of ${names.length} preset tools, + get-current-user; off: ${off.join(' ')}`)
