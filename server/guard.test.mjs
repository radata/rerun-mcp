// Tests for guard.mjs against a fake upstream, no network. From the repo root:
//   node server/guard.test.mjs
// or, without node on the machine, in the image (after a deploy built it):
//   docker run --rm --network none -v "$PWD/server:/t:ro" --entrypoint node rerun-mcp-ms365:<version> /t/guard.test.mjs
import http from 'node:http'
import assert from 'node:assert/strict'

const TOOLS = ['get-current-user', 'list-mail-messages', 'send-mail', 'list-shared-mailbox-messages', 'send-shared-mailbox-mail'].map(name => ({
  name,
  description: 'Upstream description.',
  inputSchema: name.includes('shared-mailbox')
    ? { type: 'object', properties: { userId: { type: 'string' }, body: { type: 'object' } }, required: ['body', 'userId'] }
    : { type: 'object', properties: { body: { type: 'object' } } },
}))
let seen = []
const up = http.createServer((req, res) => {
  let b = ''
  req.on('data', c => (b += c))
  req.on('end', () => {
    if (req.url === '/health') { res.end('ok'); return }
    const m = JSON.parse(b)
    seen.push({ m, headers: req.headers })
    const reply = m.method === 'tools/list'
      ? { jsonrpc: '2.0', id: m.id, result: { tools: TOOLS } }
      : { jsonrpc: '2.0', id: m.id, result: { content: [{ type: 'text', text: 'upstream:' + m.params?.name }] } }
    if (req.headers.accept?.includes('event-stream') && m.method === 'tools/list') {
      res.writeHead(200, { 'content-type': 'text/event-stream' })
      res.end('event: message\ndata: ' + JSON.stringify(reply) + '\n\n')
    } else {
      res.writeHead(200, { 'content-type': 'application/json' })
      res.end(JSON.stringify(reply))
    }
  })
}).listen(0)
await new Promise(r => up.on('listening', r))
process.env.GUARD_UPSTREAM = `http://127.0.0.1:${up.address().port}`
const { createGuard } = await import(new URL('./guard.mjs', import.meta.url))
const g = createGuard().listen(0)
await new Promise(r => g.on('listening', r))
const base = `http://127.0.0.1:${g.address().port}`

const call = async (body, mailbox, accept = 'application/json') => {
  const r = await fetch(`${base}/mcp`, {
    method: 'POST',
    headers: { 'content-type': 'application/json', accept, ...(mailbox !== undefined ? { 'x-rerun-mailbox': mailbox } : {}) },
    body: JSON.stringify(body),
  })
  const t = await r.text()
  return t.startsWith('event') ? JSON.parse(t.split('data: ')[1]) : JSON.parse(t)
}
const list = (mb, acc) => call({ jsonrpc: '2.0', id: 1, method: 'tools/list' }, mb, acc).then(r => r.result.tools.map(t => t.name).join(','))
const tc = (name, args, mb) => call({ jsonrpc: '2.0', id: 2, method: 'tools/call', params: { name, arguments: args } }, mb)
const refused = r => r.result.isError === true
const passed = r => r.result.isError === undefined

// tools/list per mode, as JSON and as an event stream
assert.equal(await list('Test@X.eu'), 'get-current-user,list-shared-mailbox-messages,send-shared-mailbox-mail')
assert.equal(await list('test@x.eu', 'application/json, text/event-stream'), 'get-current-user,list-shared-mailbox-messages,send-shared-mailbox-mail')
assert.equal(await list(undefined), 'get-current-user,list-mail-messages,send-mail')
assert.equal(await list(''), 'get-current-user,list-mail-messages,send-mail')
assert.equal(await list('not an address'), 'get-current-user,list-shared-mailbox-messages,send-shared-mailbox-mail')

// shared mailbox connection: userId leaves the schema of the shared tools, the description names the mailbox
{
  const r = await call({ jsonrpc: '2.0', id: 9, method: 'tools/list' }, 'Test@X.eu', 'application/json, text/event-stream')
  const send = r.result.tools.find(t => t.name === 'send-shared-mailbox-mail')
  assert.deepEqual(send.inputSchema.required, ['body'], 'userId not required')
  assert.equal(send.inputSchema.properties.userId, undefined, 'userId not offered')
  assert.ok(send.inputSchema.properties.body, 'other arguments kept')
  assert.match(send.description, /^Works on the shared mailbox test@x\.eu .*Upstream description\.$/)
  const own = (await call({ jsonrpc: '2.0', id: 10, method: 'tools/list' }, undefined)).result.tools.find(t => t.name === 'send-mail')
  assert.equal(own.description, 'Upstream description.', 'own connection: tools untouched')
}
// shared mailbox connection
seen = []
let r = await tc('list-shared-mailbox-messages', {}, 'Test@X.eu')
assert.ok(passed(r))
assert.equal(seen[0].m.params.arguments.userId, 'test@x.eu', 'userId filled in')
assert.equal(seen[0].headers['x-rerun-mailbox'], undefined, 'header not forwarded')
assert.ok(passed(await tc('list-shared-mailbox-messages', { userId: 'TEST@x.eu' }, 'test@x.eu')), 'same mailbox, other case')
assert.ok(refused(await tc('list-shared-mailbox-messages', { userId: 'other@x.eu' }, 'test@x.eu')), 'other mailbox')
assert.ok(refused(await tc('list-mail-messages', {}, 'test@x.eu')), 'own-mailbox tool')
assert.ok(refused(await tc('send-shared-mailbox-mail', { body: { Message: { from: { emailAddress: { address: 'boss@x.eu' } } } } }, 'test@x.eu')), 'foreign from')
assert.ok(passed(await tc('send-shared-mailbox-mail', { body: { Message: { from: { emailAddress: { address: 'Test@x.eu' } } } } }, 'test@x.eu')), 'own from')
assert.ok(passed(await tc('get-current-user', {}, 'test@x.eu')), 'get-current-user')

// own mailbox connection
r = await tc('list-mail-messages', {}, undefined)
assert.equal(r.result.content[0].text, 'upstream:list-mail-messages')
assert.ok(refused(await tc('list-shared-mailbox-messages', { userId: 'a@x.eu' }, undefined)), 'shared tool on own')
assert.ok(refused(await tc('send-mail', { body: { Message: { from: { emailAddress: { address: 'work@x.eu' } } } } }, undefined)), 'send-mail with from')
assert.ok(refused(await tc('create-draft-email', { body: { sender: { emailAddress: { address: 'work@x.eu' } } } }, '')), 'draft with sender')
assert.ok(passed(await tc('send-mail', { body: { Message: { subject: 'hi', toRecipients: [] } } }, undefined)), 'plain send')
assert.ok(passed(await tc('list-mail-messages', { filter: "from/emailAddress/address eq 'a@b.c'" }, undefined)), 'from inside a filter string')

// invalid mailbox value
assert.ok(refused(await tc('list-mail-messages', {}, 'nonsense')))
r = await tc('list-shared-mailbox-messages', {}, 'Work info@x.eu')
assert.ok(refused(r), 'invalid: shared tool shown but refused')
assert.match(r.result.content[0].text, /"Work info@x\.eu".*not an email address/, 'reason names the field value')
assert.ok(passed(await tc('get-current-user', {}, 'nonsense')))

// pass-through
assert.equal(await (await fetch(`${base}/health`)).text(), 'ok')
console.log('ALL GUARD TESTS PASSED')
process.exit(0)
