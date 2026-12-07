const settings = /*SETTINGS*/
const icons = /*ICONS*/
const w = new ListWidget()
w.backgroundColor = new Color("#151922")
w.setPadding(12, 14, 12, 14)

const fm = FileManager.local()
const cache = fm.joinPath(fm.documentsDirectory(),"insomnia-relay-last-timer.json")
const command = args.widgetAction?.id
const changing = command === "add" || command === "subtract"
function valid(x) {
  return x?.ok === true && typeof x.active === "boolean" &&
    (!x.active || Number.isFinite(Date.parse(x.endsAt)))
}
let timer, connected = false
try {
  const req = new Request(settings.origin + (changing ? "/" + command : "/timer"))
  req.method = changing ? "POST" : "GET"
  req.headers = {Authorization:"Bearer " + settings.token}
  req.timeoutInterval = changing ? 21 : 7
  timer = await req.loadJSON()
  if (!valid(timer)) throw Error("Not confirmed")
  connected = true
  try { fm.writeString(cache, JSON.stringify(timer)) } catch (_) {}
} catch (_) {
  try { timer = JSON.parse(fm.readString(cache)) } catch (_) { timer = null }
}
const known = valid(timer)
const end = known && timer.active ? Date.parse(timer.endsAt) : 0
const active = end > Date.now()
function remaining(ms) {
  const m = Math.max(1, Math.ceil(ms / 60000))
  const parts = []
  if (m >= 1440) parts.push(Math.floor(m / 1440) + "d")
  if (m >= 60) parts.push(Math.floor(m / 60) % 24 + "h")
  parts.push(m % 60 + "m")
  return parts.join(" ")
}
const header = w.addStack()
header.centerAlignContent()
const eye = known
  ? Image.fromData(Data.fromBase64String(active ? icons.open : icons.closed))
  : SFSymbol.named("wifi.slash").image
const icon = header.addImage(eye)
icon.imageSize = new Size(26,26)
icon.tintColor = Color.white()
if (!connected && known) {
  header.addSpacer(5)
  const offline = header.addImage(SFSymbol.named("wifi.slash").image)
  offline.imageSize = new Size(11,11)
  offline.tintColor = Color.white()
}
w.addSpacer(3)
if (known) {
  const line = w.addText(active ? remaining(end - Date.now()) : "0m")
  line.font = Font.boldSystemFont(active ? 24 : 18)
  line.minimumScaleFactor = 0.65
  line.textColor = Color.white()
}
if (changing && !connected) {
  const warning = w.addText("⚠")
  warning.font = Font.systemFont(9)
  warning.textColor = new Color("#FFAA82")
}
w.addSpacer()
const controls = w.addStack()
controls.spacing = 6
if (typeof controls.addRefreshButton === "function") controls.addRefreshButton("↻")
if (typeof controls.addButton === "function") {
  controls.addButton("+", {id:"add"})
  controls.addButton("−", {id:"subtract"})
}
w.refreshAfterDate = new Date(active ? Math.min(end, Date.now() + 60000) : Date.now() + 180000)
if (!config.runsInWidget && !changing && !command) await w.presentSmall()
Script.setWidget(w)
Script.complete()
