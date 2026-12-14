const validTicket = t => typeof t === "string" && /^[a-f0-9-]{36}$/.test(t)
function cleanChoice(x) {
  if (typeof x?.name !== "string" || !x.name || [...x.name].length > 24 || /[\p{C}]/u.test(x.name)) return null
  return {name:x.name,selected:x.selected === true}
}
const actions = new Map([["GET /timer","status"],["POST /add","add"],["POST /subtract","subtract"],["POST /power","power"],["POST /focus","focus"],["POST /toggle-network","toggle-network"],["POST /network-options","network-options"],["POST /use-hotspot","use-hotspot"],["POST /use-known","use-known"]])
const json = (data, status = 200) => Response.json(data, {status, headers: {"Cache-Control":"no-store"}})
function matches(req, token) {
  if (typeof token !== "string" || token.length < 32) return false
  const a = req.headers.get("Authorization") || ""
  const b = "Bearer " + token
  if (a.length !== b.length) return false
  let n = 0
  for (let i = 0; i < b.length; i++) n |= a.charCodeAt(i) ^ b.charCodeAt(i)
  return n === 0
}
export default {
  async fetch(req, env) {
    const path = new URL(req.url).pathname
    const bridge = env.BRIDGE.getByName("single-owner")
    if (path === "/mac" && req.method === "GET" && req.headers.get("Upgrade")?.toLowerCase() === "websocket" && matches(req, env.MAC_TOKEN))
      return bridge.fetch(new Request("https://internal/mac", {headers:{Upgrade:"websocket"}}))
    const pick = req.method === "POST" ? /^\/(use-hotspot|use-known)\/([a-f0-9-]{36})$/.exec(path) : null
    const action = pick?.[1] || actions.get(req.method + " " + path)
    if (!action || !matches(req, env.PHONE_TOKEN)) return json({error:"not found"},404)
    return bridge.fetch(new Request("https://internal/" + action + (pick ? "?ticket=" + pick[2] : ""), {method:"POST"}))
  }
}
export class Bridge {
  constructor(ctx) { this.ctx = ctx; this.pending = new Map() }
  async fetch(req) {
    const url = new URL(req.url)
    const path = url.pathname.slice(1)
    const ticket=url.searchParams.get("ticket")
    if (["use-hotspot","use-known"].includes(path) && !validTicket(ticket)) return json({error:"Open Wi-Fi list again"},409)
    if (path === "mac") {
      for (const old of this.ctx.getWebSockets()) old.close(1000, "Replaced")
      const [client, server] = Object.values(new WebSocketPair())
      this.ctx.acceptWebSocket(server)
      return new Response(null, {status:101, webSocket:client})
    }
    if (!["status","add","subtract","power","focus","network-options","use-hotspot","use-known","toggle-network"].includes(path)) return json({error:"not found"},404)
    const socket = this.ctx.getWebSockets().find(s => s.readyState === 1)
    if (!socket) return json({error:"Mac offline"},503)
    if (this.pending.size >= 12)
      return json({error:"busy"},409)
    const id = crypto.randomUUID()
    return new Promise(resolve => {
      const finish = response => { clearTimeout(timer); this.pending.delete(id); resolve(response) }
      const timer = setTimeout(() => finish(json({error:"Mac did not confirm"},504)), 27000)
      this.pending.set(id, {socket, action:path, finish})
      try { socket.send(JSON.stringify({id, action:path,...(ticket?{ticket}:{})})) }
      catch { finish(json({error:"Mac offline"},503)) }
    })
  }
  webSocketMessage(socket, message) {
    if (typeof message !== "string" || message.length > 1300) return
    let p; try { p = JSON.parse(message) } catch { return }
    if (!p || typeof p.id !== "string") return
    const pending = this.pending.get(p.id)
    if (!pending || pending.socket !== socket) return
    if (p.ok !== true || typeof p.active !== "boolean" || (p.active && !Number.isFinite(Date.parse(p.endsAt)))) {
      pending.finish(json({error:"Mac did not confirm"},503)); return
    }
    const battery = Number.isInteger(p.batteryPercent) && p.batteryPercent >= 0 && p.batteryPercent <= 100
      ? {batteryPercent:p.batteryPercent} : {}
    pending.finish(json({ok:true, active:p.active, endsAt:p.active ? p.endsAt : null, ...battery,
      ...(typeof p.lowPower === "boolean" ? {lowPower:p.lowPower} : {}),
      ...(typeof p.wifi === "boolean" ? {wifi:p.wifi} : {}),
      ...(["wifi","hotspot"].includes(p.networkKind) ? {networkKind:p.networkKind} : {}),
      ...(typeof p.hotspotReady === "boolean" ? {hotspotReady:p.hotspotReady} : {}),
      ...(["listed","permission","wifi-menu-unavailable","no-hotspot-configuration","no-response","options-not-saved"].includes(p.networkMenu)
        ? {networkMenu:p.networkMenu} : {}),
      ...(p.networkMenu === "listed" && p.choices ? {choices:{hotspot:cleanChoice(p.choices.hotspot),known:cleanChoice(p.choices.known)},...(validTicket(p.menuTicket)?{menuTicket:p.menuTicket}:{})} : {}),
      ...(["pending","requested-done","failed"].includes(p.hotspotPhase) ? {hotspotPhase:p.hotspotPhase} : {}),
      ...(typeof p.networkPrefix === "string" && [...p.networkPrefix].length <= 3 && !/[\p{C}]/u.test(p.networkPrefix)
        ? {networkPrefix:p.networkPrefix} : {}),
      ...(Number.isSafeInteger(p.observedAt) ? {observedAt:p.observedAt} : {})
    }))
  }
  webSocketClose(socket) {
    for (const p of this.pending.values()) if (p.socket === socket) p.finish(json({error:"Mac disconnected"},503))
  }
  webSocketError(socket) { this.webSocketClose(socket) }
}
