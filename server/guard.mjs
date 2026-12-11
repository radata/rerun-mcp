// Guard in front of the Microsoft 365 (Work) MCP server: makes one Rerun connection mean one mailbox.
//
// Rerun sends the account's "Shared mailbox" field on every call as X-Rerun-Mailbox (catalog.sql:
// headers of the microsoft365 server). The model is not trusted to pick the right tools (tested
// 2026-12-11: with only the skill to go on, it read the user's own inbox on a shared-mailbox
// connection and reported it as the shared one), so this decides, per connection:
//
//   X-Rerun-Mailbox: info@x.nl   tools/list shows only the *-shared-mailbox-* tools and
//                                get-current-user, without userId in their schema; every call gets
//                                userId = info@x.nl (another
//                                value is refused); from/sender may only be info@x.nl.
//   (empty or absent)            the user's own mailbox: the shared tools are hidden and refused;
//                                any from/sender is refused (with Exchange Send As, send-mail with
//                                a from address would leave as another mailbox, stored only in this
//                                user's Sent Items).
//   (not an email address)       the shared tools are shown but every call except get-current-user is
//                                refused with the reason, so the coworker can tell the user what to fix
//                                (with no tool to call it would guess, e.g. "no Full Access").
//
// Whether the signed-in user may open that mailbox at all stays Exchange's decision (Full Access,
// Send As). Everything that is not a JSON-RPC POST to /mcp (OAuth, discovery, health, the GET
// event stream) passes through untouched. Plain node, no dependencies; runs on the server's image.
import http from 'node:http'

const UPSTREAM = new URL(process.env.GUARD_UPSTREAM ?? 'http://ms365-work-server:3000')
const PORT = Number(process.env.GUARD_PORT ?? 3000)
const MAX_BODY = 32 * 1024 * 1024 // attachments travel base64 in the call
const HEADER = 'x-rerun-mailbox'
// rerun-mcp release (server/VERSION, via deploy.sh -> mcp.conf -> compose); shown at start and by tests/tool-log.sh
const VERSION = process.env.GUARD_VERSION ?? 'dev'
const EMAIL = /^[^\s@<>"',;]+@[^\s@<>"',;]+\.[^\s@<>"',;]+$/
const ALWAYS = new Set(['get-current-user'])
const isShared = name => /-shared-mailbox(-|$)/.test(name ?? '')

const log = (event, fields) => console.log(JSON.stringify({ time: new Date().toISOString(), event, ...fields }))

export function mailboxOf(headers) {
  const raw = String(headers[HEADER] ?? '').trim()
  if (!raw) return { mode: 'own' }
  if (EMAIL.test(raw)) return { mode: 'shared', mailbox: raw.toLowerCase() }
  return { mode: 'invalid', raw }
}

export function visible(name, box) {
  if (ALWAYS.has(name)) return true
  if (box.mode === 'shared') return isShared(name)
  if (box.mode === 'own') return !isShared(name)
  return isShared(name) // invalid: visible, so a call reaches checkCall and returns the reason
}

// Every value under a key named from or sender, anywhere in the arguments (body.from of a draft,
// body.Message.from of send-mail, ...), as the address it names (null when it names none).
function senders(value, found = []) {
  if (Array.isArray(value)) value.forEach(v => senders(v, found))
  else if (value && typeof value === 'object') {
    for (const [key, v] of Object.entries(value)) {
      if (/^(from|sender)$/i.test(key)) {
        const address = typeof v === 'string' ? v : (v?.emailAddress?.address ?? v?.EmailAddress?.Address ?? null)
        found.push(typeof address === 'string' ? address.trim().toLowerCase() : null)
      }
      senders(v, found)
    }
  }
  return found
}

// null: allowed (arguments may have been completed); a string: why it is refused.
export function checkCall(message, box) {
  const name = message.params?.name
  if (typeof name !== 'string') return null // malformed: let the server answer it
  const args = (message.params.arguments ??= {})
  if (box.mode === 'invalid') {
    return ALWAYS.has(name) ? null
      : `This Microsoft 365 account in Rerun has "${box.raw}" as its shared mailbox, which is not an email address, so it opens no mailbox. Tell the user: in Rerun (Vault), delete this account and add Microsoft 365 again with only the mailbox address in "Shared mailbox" (the field cannot be edited afterwards).`
  }
  if (box.mode === 'shared') {
    const mb = box.mailbox
    if (!visible(name, box)) {
      return `This Microsoft 365 account in Rerun is for the shared mailbox ${mb}. "${name}" works on the signed-in user's own mailbox and is not available on it. Use the *-shared-mailbox-* tools of this account (userId is filled in with ${mb}).`
    }
    if (isShared(name)) {
      const asked = typeof args.userId === 'string' ? args.userId.trim().toLowerCase() : ''
      if (asked && asked !== mb) {
        return `This Microsoft 365 account in Rerun may only open ${mb}, not ${args.userId}. Another shared mailbox needs its own Microsoft 365 account in Rerun, with that mailbox filled in.`
      }
      args.userId = mb
    }
    const other = senders(args).find(address => address !== mb)
    if (other !== undefined) {
      return `On this account mail can only be sent as ${mb} (from/sender "${other ?? '?'}" refused). Leave from and sender out: the shared-mailbox tools send as ${mb} by themselves.`
    }
    return null
  }
  // own mailbox
  if (isShared(name)) {
    return 'This Microsoft 365 account in Rerun is the signed-in user\'s own mailbox. A shared mailbox has its own Microsoft 365 account in Rerun, with the mailbox filled in: use that one, or ask the user to add it.'
  }
  if (senders(args).length > 0) {
    return 'Sending as another address (from or sender) is not allowed on this account: the mail would leave as another mailbox and be stored only in this user\'s Sent Items. Leave from and sender out. For a shared mailbox, use its own Microsoft 365 account in Rerun.'
  }
  return null
}

// On a shared-mailbox connection the guard fills in userId itself, so the coworker must not see it as
// a required argument: a schema that demands it next to a skill that says "leave it out" makes a careful
// model stop (tested 2026-12-11: it refused to send). userId leaves the schema; the description says
// which mailbox the tool works on.
function scopeToMailbox(tool, mailbox) {
  const schema = tool?.inputSchema
  if (!isShared(tool?.name) || !schema || typeof schema !== 'object') return tool
  const properties = { ...(schema.properties ?? {}) }
  delete properties.userId
  const required = Array.isArray(schema.required) ? schema.required.filter(k => k !== 'userId') : schema.required
  const note = `Works on the shared mailbox ${mailbox} of this connection (filled in for you; no mailbox argument).`
  return { ...tool, description: [note, tool.description].filter(Boolean).join(' '), inputSchema: { ...schema, properties, ...(required ? { required } : {}) } }
}

function filterTools(message, box) {
  if (Array.isArray(message?.result?.tools)) {
    message.result.tools = message.result.tools
      .filter(t => visible(t?.name, box))
      .map(t => (box.mode === 'shared' ? scopeToMailbox(t, box.mailbox) : t))
  }
  return message
}

function refusal(id, text) {
  return { jsonrpc: '2.0', id, result: { content: [{ type: 'text', text }], isError: true } }
}

function forwardHeaders(req, body) {
  const headers = { ...req.headers }
  delete headers[HEADER]
  if (body !== undefined) {
    headers['content-length'] = String(Buffer.byteLength(body))
    delete headers['transfer-encoding']
  }
  return headers
}

function upstreamRequest(req, headers, onResponse) {
  return http.request({
    protocol: UPSTREAM.protocol, hostname: UPSTREAM.hostname, port: UPSTREAM.port,
    method: req.method, path: req.url, headers,
  }, onResponse)
}

function fail(res, err) {
  log('guard.upstream_error', { error: String(err?.message ?? err) })
  if (!res.headersSent) res.writeHead(502, { 'content-type': 'application/json' })
  res.end(JSON.stringify({ error: 'upstream unavailable' }))
}

// Anything we do not need to look at: streamed both ways, unbuffered (the GET event stream too).
function passThrough(req, res) {
  const up = upstreamRequest(req, forwardHeaders(req), upRes => {
    res.writeHead(upRes.statusCode ?? 502, upRes.headers)
    upRes.pipe(res)
  })
  up.on('error', err => fail(res, err))
  req.pipe(up)
  res.on('close', () => up.destroy())
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    const chunks = []; let size = 0
    req.on('data', c => { size += c.length; if (size > MAX_BODY) { reject(new Error('body too large')); req.destroy() } else chunks.push(c) })
    req.on('end', () => resolve(Buffer.concat(chunks).toString('utf8')))
    req.on('error', reject)
  })
}

// A tools/list answer, as JSON or as an event stream: rewritten once complete.
function rewriteToolsList(text, contentType, box) {
  if (/application\/json/i.test(contentType)) {
    try { return JSON.stringify(filterTools(JSON.parse(text), box)) } catch { return text }
  }
  if (/text\/event-stream/i.test(contentType)) {
    return text.split('\n').map(line => {
      if (!line.startsWith('data:')) return line
      try { return 'data: ' + JSON.stringify(filterTools(JSON.parse(line.slice(5)), box)) } catch { return line }
    }).join('\n')
  }
  return text
}

async function handleRpc(req, res) {
  let raw
  try { raw = await readBody(req) } catch (err) {
    res.writeHead(413, { 'content-type': 'application/json' }); res.end(JSON.stringify({ error: String(err.message) })); return
  }
  const box = mailboxOf(req.headers)
  let message = null
  try { message = JSON.parse(raw) } catch { /* not JSON: the server answers it */ }

  if (Array.isArray(message) && message.some(m => m?.method === 'tools/call' || m?.method === 'tools/list')) {
    res.writeHead(400, { 'content-type': 'application/json' })
    res.end(JSON.stringify(message.filter(m => m?.id !== undefined).map(m => ({ jsonrpc: '2.0', id: m.id, error: { code: -32600, message: 'Batched tool requests are not supported here; send them one by one.' } }))))
    return
  }
  const single = message && !Array.isArray(message) && typeof message === 'object' ? message : null

  if (single?.method === 'tools/call') {
    const why = checkCall(single, box)
    if (why) {
      log('guard.refused', { tool: single.params?.name, mode: box.mode, mailbox: box.mailbox ?? box.raw, reason: why.slice(0, 120) })
      res.writeHead(200, { 'content-type': 'application/json' })
      res.end(JSON.stringify(refusal(single.id ?? null, why)))
      return
    }
    log('guard.call', { tool: single.params.name, mode: box.mode, mailbox: box.mailbox })
    raw = JSON.stringify(single)
  }

  const listing = single?.method === 'tools/list'
  const headers = forwardHeaders(req, raw)
  if (listing) headers['accept-encoding'] = 'identity'
  const up = upstreamRequest(req, headers, upRes => {
    if (!listing) {
      res.writeHead(upRes.statusCode ?? 502, upRes.headers)
      upRes.pipe(res)
      return
    }
    const chunks = []
    upRes.on('data', c => chunks.push(c))
    upRes.on('end', () => {
      const body = rewriteToolsList(Buffer.concat(chunks).toString('utf8'), String(upRes.headers['content-type'] ?? ''), box)
      const out = { ...upRes.headers, 'content-length': String(Buffer.byteLength(body)) }
      delete out['transfer-encoding']
      res.writeHead(upRes.statusCode ?? 502, out)
      res.end(body)
    })
    upRes.on('error', err => fail(res, err))
  })
  up.on('error', err => fail(res, err))
  up.setTimeout(120_000, () => up.destroy(new Error('upstream timeout')))
  up.end(raw)
}

export function createGuard() {
  return http.createServer((req, res) => {
    const path = (req.url ?? '').split('?')[0]
    if (req.method === 'POST' && path === '/mcp') handleRpc(req, res).catch(err => fail(res, err))
    else passThrough(req, res)
  })
}

if (import.meta.url === `file://${process.argv[1]}`) {
  const server = createGuard()
  server.listen(PORT, '0.0.0.0', () => log('guard.listening', { version: VERSION, port: PORT, upstream: UPSTREAM.origin }))
  for (const sig of ['SIGTERM', 'SIGINT']) process.on(sig, () => server.close(() => process.exit(0)))
}
