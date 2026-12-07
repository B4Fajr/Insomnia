const actions = new Map([["GET /timer","status"],["POST /add","add"],["POST /subtract","subtract"]])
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
    const action = actions.get(req.method + " " + path)
    if (!action || !matches(req, env.PHONE_TOKEN)) return json({error:"not found"},404)
    return bridge.fetch(new Request("https://internal/" + action, {method:"POST"}))
  }
}
export class Bridge {
  constructor(ctx) { this.ctx = ctx; this.pending = new Map() }
  async fetch(req) {
    const path = new URL(req.url).pathname.slice(1)
    if (path === "mac") {
      for (const old of this.ctx.getWebSockets()) old.close(1000, "Replaced")
      const [client, server] = Object.values(new WebSocketPair())
      this.ctx.acceptWebSocket(server)
      return new Response(null, {status:101, webSocket:client})
    }
    if (!["status","add","subtract"].includes(path)) return json({error:"not found"},404)
    const socket = this.ctx.getWebSockets().find(s => s.readyState === 1)
    if (!socket) return json({error:"Mac offline"},503)
    if (this.pending.size >= 4 || (path !== "status" && [...this.pending.values()].some(x => x.action !== "status")))
      return json({error:"busy"},409)
    const id = crypto.randomUUID()
    return new Promise(resolve => {
      const finish = response => { clearTimeout(timer); this.pending.delete(id); resolve(response) }
      const timer = setTimeout(() => finish(json({error:"Mac did not confirm"},504)), 18000)
      this.pending.set(id, {socket, action:path, finish})
      try { socket.send(JSON.stringify({id, action:path})) }
      catch { finish(json({error:"Mac offline"},503)) }
    })
  }
  webSocketMessage(socket, message) {
    if (typeof message !== "string" || message.length > 400) return
    let p; try { p = JSON.parse(message) } catch { return }
    if (!p || typeof p.id !== "string") return
    const pending = this.pending.get(p.id)
    if (!pending || pending.socket !== socket) return
    if (p.ok !== true || typeof p.active !== "boolean" || (p.active && !Number.isFinite(Date.parse(p.endsAt)))) {
      pending.finish(json({error:"Mac did not confirm"},503)); return
    }
    pending.finish(json({ok:true, active:p.active, endsAt:p.active ? p.endsAt : null}))
  }
  webSocketClose(socket) {
    for (const p of this.pending.values()) if (p.socket === socket) p.finish(json({error:"Mac disconnected"},503))
  }
  webSocketError(socket) { this.webSocketClose(socket) }
}
