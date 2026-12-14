import WebSocket from 'ws'
import {readFile,unlink} from 'node:fs/promises'
import {execFile} from 'node:child_process'
import {promisify} from 'node:util'
import {fileURLToPath} from 'node:url'
import path from 'node:path'
import os from 'node:os'
import {randomUUID} from 'node:crypto'
import {setTimeout as sleep} from 'node:timers/promises'
const run = promisify(execFile)
const dir = path.dirname(fileURLToPath(import.meta.url))
const cfg = JSON.parse(await readFile(process.argv[2] || path.join(dir,'mac.json'),'utf8'))
const cli = path.join(dir,'..','insomnia-control')
const helper = path.join(dir,'focus-mode')
const wifiApp = path.join(os.homedir(),'Applications/Insomnia Wi-Fi Status.app/Contents/MacOS/WiFiStatus')
const journal = path.join(os.homedir(),'Library/Application Support/Insomnia/session.json')
const app = cfg.app || path.join(os.homedir(),'Applications/Insomnia.app/Contents/MacOS/Insomnia')
const endpoint = new URL('/mac',cfg.origin)
if (endpoint.protocol !== "https:" && !(cfg.mock === true && endpoint.hostname === "127.0.0.1")) throw Error("An HTTPS relay is required")
endpoint.protocol = endpoint.protocol === "https:" ? "wss:" : "ws:"
let simulated = Date.now() + 7200000
async function readTimer() {
  if (cfg.mock === true) return {active:simulated > Date.now(),endsAt:new Date(simulated).toISOString()}
  try { await run('/usr/bin/pgrep',['-fx',app],{timeout:2000}) }
  catch (e) { if (e.code === 1) return {active:false,endsAt:null}; throw e }
  try {
    const {endsAt} = JSON.parse(await readFile(journal,'utf8'))
    if (!Number.isFinite(Date.parse(endsAt))) throw Error("Invalid session")
    return {active:Date.parse(endsAt)>Date.now(),endsAt}
  } catch (e) { if (e.code === 'ENOENT') return {active:false,endsAt:null}; throw e }
}
async function readBattery() {
  if (cfg.mock === true) return 67
  try {
    const {stdout} = await run('/usr/bin/pmset', ['-g','batt'], {timeout:1500})
    const match = stdout.match(/InternalBattery[^\n]*?\b(\d{1,3})%/)
    const level = match ? Number(match[1]) : null
    return level !== null && level <= 100 ? level : null
  } catch { return null }
}
let queue = Promise.resolve()
let queued = 0
let mockLowPower = false
async function powerState() {
  if (cfg.mock === true) return mockLowPower
  try {
    const {stdout} = await run('/usr/bin/pmset',['-g','custom'],{timeout:1200})
    const battery = stdout.split(/^Battery Power:\s*$/mi)[1]?.split(/^AC Power:\s*$/mi)[0]
    const m = battery?.match(/^\s*lowpowermode\s+([01])\s*$/mi)
    return m ? m[1] === '1' : null
  } catch { return null }
}
let netCached = {expires:0,value:{}}
let lastNetworkKind = null
async function networkState() {
  if (cfg.mock === true) return {wifi:true,networkPrefix:'Test'.slice(0,3),networkKind:'wifi'}
  if (Date.now() < netCached.expires) return netCached.value
  try {
    const [{stdout}, icon] = await Promise.all([
      run(wifiApp,['--status'],{timeout:1200}),
      run(path.join(dir,'network-menu','network-icon-kind'),[],{timeout:3400}).then(x=>x.stdout.trim()).catch(()=>null)
    ])
    const [state, prefix] = stdout.trim().split('\t')
    const networkPrefix = [...(prefix ?? '').replace(/[\p{C}]/gu,'')].slice(0,3).join('')
    const value = state === '1' ? {wifi:true,...(networkPrefix && {networkPrefix})} : {wifi:false}
    if (icon==='wifi'||icon==='hotspot') {
      value.networkKind=icon
      lastNetworkKind={value:icon,expires:Date.now()+18000}
    } else if (state==='1' && lastNetworkKind?.expires>Date.now()) value.networkKind=lastNetworkKind.value
    netCached = {expires:Date.now()+6000,value}
    return value
  } catch { return {} }
}
const wifiConfig = path.join(os.homedir(),'Library/Application Support/Insomnia/config.json')
let hotspotPhase = null, hotspotTime = 0, menuTicket = null, menuScanBusy = false
const instantApp=path.join(os.homedir(),'Applications/Insomnia Network Switch.app')
const replyDir=path.join(dir,'instant-switch')
let hotspotCapability={until:0,value:null}
async function helperRequest(action) {
  const id=randomUUID()
  const file=path.join(replyDir,id+'.json')
  try {
    await run('/usr/bin/open',['-n','-g','-j','-a',instantApp,'--args',action,id],{timeout:2500})
    for (let i=0;i<40;i++) {
      try {
        const result=JSON.parse(await readFile(file,'utf8'))
        if (typeof result.code === 'string') return result
      } catch {}
      await sleep(100)
    }
    return {code:'no-response'}
  } catch { return {code:'no-response'} }
  finally { await unlink(file).catch(()=>{}) }
}
let openingMenu = null
async function instantRequest(action) {
  const first = await helperRequest(action)
  if (action === '--check' || first.code !== 'wifi-menu-unavailable') return first
  if (!openingMenu) {
    openingMenu = run(path.join(dir,'network-menu','open-wifi-menu'),[],{timeout:6500})
      .then(() => true, () => false)
      .finally(() => { openingMenu=null })
  }
  if (!await openingMenu) return first
  for (let i=0;i<3;i++) {
    const next=await helperRequest(action)
    if (next.code !== 'wifi-menu-unavailable') return next
    await sleep(200)
  }
  return first
}
async function savedHotspot() {
  if (cfg.mock === true) return true
  if (Date.now()<hotspotCapability.until) return hotspotCapability.value
  try {
    const data=JSON.parse(await readFile(wifiConfig,'utf8'))
    if (!(typeof data.hotspotSSID === 'string' && data.hotspotSSID.trim())) return null
    const ok=(await instantRequest('--check')).code==='authorized'
    hotspotCapability={until:Date.now()+(ok?60000:6000),value:ok||null}
    return hotspotCapability.value
  } catch { return null }
}
async function executeHotspot(action) {
  try {
    const result = cfg.mock === true ? 'selected' : (await instantRequest(action === 'use-hotspot' ? '--use-hotspot' : '--use-known')).code
    hotspotPhase = ['selected','already-selected'].includes(result) ? 'requested-done' : 'failed'
    if (result === 'permission') hotspotCapability={until:0,value:null}
  } catch { hotspotPhase = 'failed' }
  hotspotTime = Date.now()
  netCached.expires = 0
}
async function executeNetworkToggle() {
  try {
    const helper=path.join(dir,'network-menu','local-toggle.mjs')
    const result=cfg.mock === true ? {code:'connected'} :
      JSON.parse((await run(process.execPath,[helper,'--toggle'],{timeout:58000})).stdout)
    hotspotPhase=result.code==='connected'?'requested-done':'failed'
    if (result.code==='connected' && ['known','hotspot'].includes(result.direction)) {
      lastNetworkKind={value:result.direction==='known'?'wifi':'hotspot',expires:Date.now()+18000}
    }
    if(result.code==='permission') hotspotCapability={until:0,value:null}
  } catch { hotspotPhase='failed' }
  hotspotTime=Date.now()
  netCached.expires=0
}
async function change(action) {
  if (action === 'power') {
    if (cfg.mock === true) { mockLowPower = !mockLowPower; return }
    const state = await powerState()
    if (state === null) throw Error('Power status unavailable')
    await run('/usr/bin/sudo',['-n','/usr/bin/pmset','-b','lowpowermode',state?'0':'1'],{timeout:3500})
    if (await powerState() !== !state) throw Error('Power mode not confirmed')
  } else if (action === 'focus') {
    if (cfg.mock !== true) await run(helper,[],{timeout:3500})
  } else if (cfg.mock === true) {
    simulated = Math.max(Date.now(), simulated + (action === 'add' ? 3600000 : -3600000))
  } else {
    await run(cli,[action],{timeout:8500})
  }
}
const seen = new Set()
async function answer(ws, raw) {
  if (raw.length > 250) return
  let p
  try { p=JSON.parse(raw.toString()) } catch { return }
  if (!p || !/^[a-f0-9-]{36}$/.test(p.id) || !['status','add','subtract','power','focus','network-options','use-hotspot','use-known','toggle-network'].includes(p.action) || seen.has(p.id)) return
  seen.add(p.id)
  if (seen.size > 128) seen.delete(seen.values().next().value)
  let result = {id:p.id, ok:false}
  try {
    const snapshot = async (fastNet=false) => {
      const [timer, batteryPercent, lowPower, net, hotspot] = await Promise.all([readTimer(), readBattery(), powerState(), fastNet ? netCached.value : networkState(), savedHotspot()])
      return {id:p.id, ok:true, ...timer, observedAt:Date.now(), ...(batteryPercent === null ? {} : {batteryPercent}),
        ...(typeof lowPower === 'boolean' ? {lowPower} : {}), ...net, hotspotReady:Boolean(hotspot),
        ...(hotspotPhase && Date.now()-hotspotTime<90000 ? {hotspotPhase} : {})}
    }
    if (p.action === 'status') result = await snapshot()
    else if (p.action === 'network-options') {
      if (hotspotPhase === 'pending' || menuScanBusy) throw Error('Wi-Fi picker busy')
      menuScanBusy=true
      try {
      const resultData=cfg.mock===true ? {code:'listed',choices:{hotspot:{label:'Test Phone'},known:{label:'Campus Wi-Fi',selected:true}}} : await instantRequest('--scan')
      result={...await snapshot(), networkMenu:resultData.code}
      if (resultData.code === 'listed') {
        const norm = x => x && typeof x.label==='string' ? {name:[...x.label.replace(/[\p{C}]/gu,'')].slice(0,24).join(''),selected:x.selected===true} : null
        menuTicket={value:randomUUID(),at:Date.now()}
        result.menuTicket=menuTicket.value
        result.choices={hotspot:norm(resultData.choices?.hotspot), known:norm(resultData.choices?.known)}
      } else menuTicket=null
      } finally { menuScanBusy=false }
    }
    else if (p.action==='toggle-network') {
      if (hotspotPhase === 'pending' || menuScanBusy || !await savedHotspot()) throw Error('Network switch unavailable')
      if (hotspotPhase === 'pending' || menuScanBusy) throw Error('Network switch busy')
      menuTicket=null
      hotspotPhase='pending'
      hotspotTime=Date.now()
      try {
        result=await snapshot(true)
        if (ws.readyState !== WebSocket.OPEN) throw Error('Phone disconnected before acknowledge')
        ws.send(JSON.stringify(result))
        setTimeout(() => {void executeNetworkToggle()},600)
        return
      } catch(error) {
        hotspotPhase='failed'
        throw error
      }
    }
    else if (['use-hotspot','use-known'].includes(p.action)) {
      const target = await savedHotspot()
      if (!target) throw Error('No configured network saved in macOS')
      if (hotspotPhase === 'pending' || menuScanBusy || !menuTicket || p.ticket !== menuTicket.value || Date.now()-menuTicket.at >= 65000) throw Error('Open the Wi-Fi list again')
      {
        menuTicket=null
        hotspotPhase = 'pending'
        hotspotTime = Date.now()
        try {
          result = await snapshot()
          if (ws.readyState !== WebSocket.OPEN) throw Error('Phone disconnected before acknowledge')
          ws.send(JSON.stringify(result))
          // Report acceptance over the existing link before the network can change.
          setTimeout(() => { void executeHotspot(p.action) },600)
          return
        } catch (error) {
          hotspotPhase = 'failed'
          throw error
        }
      }
    }
    else {
      if (queued >= 8) throw Error('Queue full')
      queued++
      const received = Date.now()
      const current = queue.then(async () => {
        if (ws.readyState !== WebSocket.OPEN || Date.now()-received>15500) throw Error('Expired before apply')
        await change(p.action)
        return snapshot()
      })
      queue = current.then(() => {}, () => {})
      try { result = await current } finally { queued-- }
    }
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
