import WebSocket from 'ws'
import {readFile} from 'node:fs/promises'
import {execFile} from 'node:child_process'
import {promisify} from 'node:util'
import {fileURLToPath} from 'node:url'
import path from 'node:path'
import os from 'node:os'
const run = promisify(execFile)
const dir = path.dirname(fileURLToPath(import.meta.url))
const cfg = JSON.parse(await readFile(process.argv[2] || path.join(dir,'mac.json'),'utf8'))
const journal = path.join(os.homedir(),'Library/Application Support/Insomnia/session.json')
const app = '/Applications/Insomnia.app/Contents/MacOS/Insomnia'
const binary = cfg.app ?? app
const endpoint = new URL('/mac',cfg.origin)
if (endpoint.protocol !== "https:") throw Error("An HTTPS relay is required")
endpoint.protocol = "wss:"
async function readTimer() {
  try { await run('/usr/bin/pgrep',['-fx',binary],{timeout:2000}) }
  catch (e) { if (e.code === 1) return {active:false,endsAt:null}; throw e }
  try {
    const {endsAt} = JSON.parse(await readFile(journal,'utf8'))
    if (!Number.isFinite(Date.parse(endsAt))) throw Error("Invalid session")
    return {active:Date.parse(endsAt)>Date.now(),endsAt}
  } catch (e) { if (e.code === 'ENOENT') return {active:false,endsAt:null}; throw e }
}
let busy = false
const seen = new Set()
async function answer(ws, raw) {
  if (raw.length > 250) return
  let p
  try { p=JSON.parse(raw.toString()) } catch { return }
  if (!p || !/^[a-f0-9-]{36}$/.test(p.id) || !['status','add','subtract'].includes(p.action) || seen.has(p.id)) return
  seen.add(p.id)
  if (seen.size > 128) seen.delete(seen.values().next().value)
  let result = {id:p.id, ok:false}
  try {
    if (p.action !== 'status') {
      if (busy) throw Error('busy')
      busy = true
      try {
        const {stdout} = await run('/usr/libexec/PlistBuddy',[
          '-c','Print :InsomniaSessionCommandVersion',path.join(path.dirname(binary),'..','Info.plist')
        ],{timeout:2000})
        const version = Number(stdout.trim())
        if (!Number.isInteger(version) || version < 2) throw Error('Install the relay-capable Insomnia build')
        await run(binary,['--session',p.action === 'add' ? 'extend' : 'shorten','3600'],{timeout:14000})
      } finally { busy = false }
    }
    result = {id:p.id, ok:true, ...await readTimer()}
  } catch { }
  if (ws.readyState === WebSocket.OPEN) ws.send(JSON.stringify(result))
}
let delay = 1000
function connect() {
  const ws = new WebSocket(endpoint, {headers:{Authorization:'Bearer '+cfg.token}, handshakeTimeout:12000,maxPayload:2048,followRedirects:false})
  let heartbeat
  ws.on('open',() => {
    delay = 1000
    console.log(new Date().toISOString(),'connected')
    let alive = true
    ws.on('pong',() => { alive=true })
    heartbeat = setInterval(() => { if (!alive) ws.terminate(); else {alive=false;ws.ping()} },45000)
  })
  ws.on('message',raw => { void answer(ws,raw).catch(() => {}) })
  ws.on('error',()=>{})
  ws.on('close',() => {
    clearInterval(heartbeat)
    setTimeout(connect,delay)
    delay = Math.min(delay*2,30000)
  })
}
connect()
