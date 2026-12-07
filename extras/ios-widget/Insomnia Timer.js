// Set these from the Mac setup. Keep both values out of Git.
const endpoint = "http://YOUR_MAC_TAILSCALE_IP:47819"
const key = "YOUR_PRIVATE_KEY"
const headers = {"Authorization": "Bearer " + key}
const w = new ListWidget()
w.backgroundColor = new Color("#151922")
w.setPadding(12, 14, 12, 14)

function remaining(ms) {
  const m = Math.max(1, Math.ceil(ms / 60000))
  const parts = []
  if (m >= 1440) parts.push(Math.floor(m / 1440) + "d")
  if (m >= 60) parts.push(Math.floor(m / 60) % 24 + "h")
  parts.push(m % 60 + "m")
  return parts.join(" ")
}
const action = args.widgetAction?.id
let data, error = false
if (action === "add" || action === "subtract") {
  try {
    const req = new Request(endpoint + "/action")
    req.method = "POST"
    req.headers = {...headers,"Content-Type":"application/json","X-Insomnia-Widget":"1"}
    req.body = JSON.stringify({action})
    req.timeoutInterval = 22
    data = await req.loadJSON()
    if (data.ok !== true) { error = true; data = null }
  } catch (_) { error = true }
}
if (!data) {
  try {
    const req = new Request(endpoint + "/status")
    req.headers = headers
    req.timeoutInterval = 4
    data = await req.loadJSON()
  } catch (_) {}
}
const reachable = typeof data?.active === "boolean"
const end = reachable && data.active ? Date.parse(data.endsAt) : 0
const active = end > Date.now()
let pic
if (reachable) {
  try {
    const req = new Request(endpoint + (active ? "/eye-open.png" : "/eye-closed.png"))
    req.headers = headers
    req.timeoutInterval = 2
    pic = await req.loadImage()
  } catch (_) {}
}
const icon = w.addImage(pic || SFSymbol.named(active ? "eye" : reachable ? "eye.slash" : "wifi.slash").image)
icon.imageSize = new Size(26, 26)
icon.tintColor = Color.white()
w.addSpacer(3)
if (active) {
  const line = w.addText(remaining(end - Date.now()))
  line.font = Font.boldSystemFont(24)
  line.minimumScaleFactor = 0.65
  line.textColor = Color.white()
} else if (reachable) {
  const zero = w.addText("0m")
  zero.font = Font.boldSystemFont(18)
  zero.textColor = Color.white()
}
if (error) {
  const warning = w.addText("⚠")
  warning.font = Font.systemFont(9)
  warning.textColor = new Color("#FFAA82")
}
w.addSpacer()
const controls = w.addStack()
controls.spacing = 6
if (typeof controls.addRefreshButton === "function") controls.addRefreshButton("↻")
if (active && typeof controls.addButton === "function") {
  controls.addButton("+", {id:"add"})
  controls.addButton("−", {id:"subtract"})
}
w.refreshAfterDate = new Date(active ? Math.min(end, Date.now() + 60000) : Date.now() + 180000)
if (!config.runsInWidget) await w.presentSmall()
Script.setWidget(w)
Script.complete()
