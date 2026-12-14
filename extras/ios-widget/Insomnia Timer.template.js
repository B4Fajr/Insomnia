// Variables used by Scriptable.
// These must be at the very top of the file. Do not edit.
// icon-color: teal; icon-glyph: sf:wand.and.stars;
const settings = /*SETTINGS*/
const icons = /*ICONS*/
const w = new ListWidget()
w.backgroundColor = new Color("#151922")
w.setPadding(10, 12, 10, 12)

const fm = FileManager.local()
const cache = fm.joinPath(fm.documentsDirectory(),"insomnia-relay-last-timer.json")
const command = args.widgetAction?.id
const focusArm = fm.joinPath(fm.documentsDirectory(),"insomnia-focus-confirm.txt")
const cleanDone = fm.joinPath(fm.documentsDirectory(),"insomnia-focus-done.txt")
const switchStart = fm.joinPath(fm.documentsDirectory(),"insomnia-switch-start.txt")
const readNumber = p => { try { return Number(fm.readString(p)) || 0 } catch (_) { return 0 } }
const putNumber = (p,n) => { try { fm.writeString(p,String(n)) } catch (_) {} }
const removeState = p => { try { fm.remove(p) } catch (_) {} }
let switchStarted = readNumber(switchStart)
let doneUntil = readNumber(cleanDone)
let armedUntil = 0
try { armedUntil = Number(fm.readString(focusArm)) || 0 } catch (_) {}
let armed = armedUntil > Date.now()
let action = ["add", "subtract", "power", "toggle-network", "network-options", "use-hotspot", "use-known"].includes(command) ? command : null
const networkPick = typeof command === "string" && /^(use-hotspot|use-known)\/[a-f0-9-]{36}$/.test(command)
if (networkPick) action=command
if (command === "focus") {
  try {
    if (armed) {
      fm.remove(focusArm)
      armed = false
      action = "focus"
    } else {
      fm.writeString(focusArm, String(Date.now() + 20000))
      armed = true
    }
  } catch (_) {}
}
if (doneUntil && doneUntil <= Date.now()) removeState(cleanDone)
if (command === "toggle-network") {
  if (switchStarted && Date.now()-switchStarted<70000) action=null
  else { switchStarted=Date.now(); putNumber(switchStart,switchStarted) }
}
const changing = Boolean(action)
function valid(x) {
  return x?.ok === true && typeof x.active === "boolean" &&
    (!x.active || Number.isFinite(Date.parse(x.endsAt)))
}
let timer, connected = false
try {
  const req = new Request(settings.origin + (changing ? "/" + action : "/timer"))
  req.method = changing ? "POST" : "GET"
  req.headers = {Authorization:"Bearer " + settings.token}
  req.timeoutInterval = changing ? 29 : 5
  timer = await req.loadJSON()
  if (!valid(timer)) throw Error("Not confirmed")
  connected = true
  if (action==="focus") { doneUntil=Date.now()+2500; putNumber(cleanDone,doneUntil) }
  if (switchStarted && (timer.hotspotPhase==="requested-done" || timer.hotspotPhase==="failed")
      && (timer.observedAt || 0) >= switchStarted) {
    removeState(switchStart)
    switchStarted=0
  }
  try {
    let prior = null
    try { prior = JSON.parse(fm.readString(cache)) } catch (_) {}
    if ((timer.observedAt || 0) >= (prior?.observedAt || 0)) {
      const {choices,networkMenu,menuTicket,...statusOnly}=timer
      fm.writeString(cache, JSON.stringify(statusOnly))
    }
    else if (valid(prior) && action !== "power" && action !== "focus") timer = prior
  } catch (_) {}
} catch (_) {
  try { timer = JSON.parse(fm.readString(cache)) } catch (_) { timer = null }
}
const locallySwitching = switchStarted > 0 && Date.now()-switchStarted < 70000
if (switchStarted && !locallySwitching) removeState(switchStart)
const switchPending = locallySwitching || (connected && timer.hotspotPhase === "pending")
const cleanConfirmed = doneUntil > Date.now()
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
const eyeTap = header.addStack()
eyeTap.size = new Size(23, 28)
eyeTap.centerAlignContent()
eyeTap.addSpacer()
const icon = eyeTap.addImage(eye)
icon.imageSize = new Size(22,22)
icon.tintColor = Color.white()
eyeTap.addSpacer()
if (typeof eyeTap.setAction === "function") eyeTap.setAction("Refresh timer", {id:"refresh"})
if (!connected && known) {
  header.addSpacer(5)
  const offline = header.addImage(SFSymbol.named("wifi.slash").image)
  offline.imageSize = new Size(11,11)
  offline.tintColor = Color.white()
}
// Matching top controls; two-tap confirmation for Clean.
header.addSpacer()
const wide = typeof Device !== "undefined" && Device.screenSize().width >= 425
const topSize = wide ? 23 : 19
if (connected || known || switchPending || cleanConfirmed) {
  const phase = timer?.hotspotPhase
  const onHotspot = timer?.networkKind === "hotspot"
  const wifiSymbol = switchPending ? "arrow.triangle.2.circlepath" :
    phase === "failed" && connected ? "exclamationmark" : onHotspot ? "personalhotspot" : "wifi"
  const prefix = timer?.networkPrefix ? " (" + timer.networkPrefix + ")" : ""
  circleAction(header, switchPending || !connected ? "refresh" : "toggle-network",
    switchPending ? "Switching Mac network. Tap to refresh." :
      (onHotspot ? "Mac on Personal Hotspot" : "Mac on Wi-Fi") + prefix, wifiSymbol, onHotspot ? "∞" : "⌁", topSize)
  header.addSpacer(4)
  circleAction(header, cleanConfirmed ? null : connected ? "focus" : "refresh",
    cleanConfirmed ? "Cleanup done" : armed ? "Confirm closing other apps" : "Clean up open apps",
    cleanConfirmed ? "checkmark" : armed ? "questionmark" : "cleaning-broom",
    cleanConfirmed ? "✓" : armed ? "?" : "🧹", topSize)
  header.addSpacer(4)
}
const pct = connected ? timer.batteryPercent : null
if (connected && typeof timer.lowPower === "boolean") {
  const validPct = Number.isInteger(pct) && pct >= 0 && pct <= 100
  const powerLabel = timer.lowPower ? "Turn off Low Power Mode on battery" : "Turn on Low Power Mode on battery"
  const action = {id:"power"}
  if (typeof header.setAction !== "function" && typeof header.addButton === "function") {
    header.addButton("🔋" + (validPct ? String(pct) : ""), action)
  } else {
    const powerTap = header.addStack()
    powerTap.size = new Size(timer.lowPower ? 47 : 40, 30)
    powerTap.centerAlignContent()
    powerTap.addSpacer()
    const ctx = new DrawContext()
    ctx.size = new Size(34, 17)
    ctx.opaque = false
    ctx.respectScreenScale = true
    const shade = timer.lowPower ? "#F4C860" : "#9FAABD"
    const edge = new Path()
    edge.addRoundedRect(new Rect(0.75, 1.5, 29, 14), 3.5, 3.5)
    ctx.addPath(edge)
    ctx.setStrokeColor(new Color(shade))
    ctx.setLineWidth(1)
    ctx.strokePath()
    ctx.setFillColor(new Color(shade))
    ctx.fillRect(new Rect(31.6, 6, 1.8, 5))
    ctx.setFont(Font.mediumSystemFont(10))
    ctx.setTextColor(new Color("#EDF1F7"))
    ctx.setTextAlignedCenter()
    ctx.drawTextInRect(validPct ? pct + "%" : "—", new Rect(2, 2.4, 27, 12))
    if (timer.lowPower) {
      glyph(powerTap,"leaf.fill",10,"#F4C860")
      powerTap.addSpacer(2)
    }
    const badge = powerTap.addImage(ctx.getImage())
    badge.imageSize = new Size(34,17)
    powerTap.addSpacer()
    if (typeof powerTap.setAction === "function") powerTap.setAction(powerLabel, action)
    else if (typeof badge.setAction === "function") badge.setAction(powerLabel, action)
  }
}

w.addSpacer(3)
if (known) {
  const timerTap = w.addStack()
  timerTap.size = new Size(0, 28)
  timerTap.centerAlignContent()
  const line = timerTap.addText(active ? remaining(end - Date.now()) : "0m")
  timerTap.addSpacer()
  if (connected && timer.networkPrefix) {
    const net = timerTap.addText(timer.networkPrefix)
    net.font = Font.semiboldSystemFont(9)
    net.textColor = new Color("#C9D0DD")
    net.lineLimit = 1
  }
  if (typeof timerTap.setAction === "function") timerTap.setAction("Refresh timer", {id:"refresh"})
  line.font = Font.boldSystemFont(active ? 22 : 18)
  line.lineLimit = 1
  line.minimumScaleFactor = 0.65
  line.textColor = Color.white()
}
function glyph(stack, name, size, color) {
  const image = stack.addImage(SFSymbol.named(name).image)
  image.imageSize = new Size(size, size)
  image.tintColor = new Color(color)
}
function circleAction(row, id, label, symbol, fallback, size, badge) {
  if (!id && typeof row.setAction !== "function") {
    glyph(row,symbol,12,"#E4EAF3")
    return
  }
  if (typeof row.setAction !== "function") {
    if (id === "refresh" && typeof row.addRefreshButton === "function") row.addRefreshButton(fallback)
    else if (typeof row.addButton === "function") row.addButton(fallback, {id})
    return
  }
  const tap = row.addStack()
  tap.size = new Size(size, size)
  tap.cornerRadius = size / 2
  tap.borderWidth = 1
  tap.borderColor = new Color("#8995A7")
  tap.centerAlignContent()
  tap.addSpacer()
  if (symbol === "cleaning-broom") {
    const broom = tap.addImage(cleaningBroom())
    broom.imageSize = new Size(size < 30 ? 14 : 20, size < 30 ? 14 : 20)
  } else glyph(tap, symbol, badge ? 9 : size < 30 ? 12 : 16, "#E4EAF3")
  if (badge) {
    tap.addSpacer(1)
    const mark = tap.addText(badge)
    mark.font = Font.semiboldSystemFont(8)
    mark.textColor = new Color("#E4EAF3")
  }
  tap.addSpacer()
  if (id) tap.setAction(label, {id})
}
function cleaningBroom() {
  const ctx = new DrawContext()
  ctx.size = new Size(20, 20)
  ctx.opaque = false
  ctx.respectScreenScale = true
  const p = new Path()
  // Handle and flared, flat-ended sweep head with separate bristle lines.
  p.move(new Point(17.7, 2.0))
  p.addLine(new Point(10.5, 9.2))
  p.move(new Point(9.2, 8.5))
  p.addLine(new Point(12.0, 11.3))
  p.addLine(new Point(8.4, 17.8))
  p.addLine(new Point(2.1, 11.5))
  p.addLine(new Point(9.2, 8.5))
  p.closeSubpath()
  p.move(new Point(7.2, 11.0))
  p.addLine(new Point(4.5, 13.7))
  p.move(new Point(9.3, 13.1))
  p.addLine(new Point(6.6, 15.8))
  ctx.addPath(p)
  ctx.setLineWidth(1.35)
  ctx.setStrokeColor(new Color("#E4EAF3"))
  ctx.strokePath()
  return ctx.getImage()
}
if (connected && command === "network-options") {
  w.addSpacer()
  const choices = timer.choices || {}
  let shown = 0
  for (const [title,id,item] of [["Hotspot","use-hotspot",choices.hotspot],["Wi-Fi","use-known",choices.known]]) {
    if (!item?.name) continue
    const line = w.addStack()
    line.centerAlignContent()
    line.setPadding(3,5,3,5)
    line.cornerRadius = 6
    line.borderColor = new Color("#717E91")
    line.borderWidth = .8
    const label = line.addText(title + " · " + item.name + (item.selected ? " ✓" : ""))
    label.font = Font.mediumSystemFont(11)
    label.textColor = new Color("#EDF1F7")
    label.lineLimit = 1
    label.minimumScaleFactor = .7
    line.addSpacer()
    if (typeof line.setAction === "function" && timer.menuTicket) line.setAction(title + " " + item.name,{id:id+"/"+timer.menuTicket})
    if (++shown === 1 && choices.hotspot?.name && choices.known?.name) w.addSpacer(4)
  }
  if (!shown) {
    const hint = w.addText(timer.networkMenu === "permission" ? "Allow access on Mac" :
      timer.networkMenu === "listed" ? "No networks available" : "Wi-Fi menu unavailable")
    hint.font = Font.mediumSystemFont(10)
    hint.textColor = new Color("#EDF1F7")
    hint.lineLimit = 1
    hint.minimumScaleFactor = .7
  }
} else {
w.addSpacer()
const controls = w.addStack()
controls.centerAlignContent()
const diameter = wide ? 38 : 34
circleAction(controls, "subtract", "Subtract one hour", "minus", "−", diameter)
controls.addSpacer()
circleAction(controls, "add", "Add one hour", "plus", "+", diameter)
 }
if (changing && !connected) {
  const warning = w.addText(action === "power" ? "Power change not confirmed" : "!")
  warning.font = Font.mediumSystemFont(8)
  warning.textColor = new Color("#FFAA82")
}
w.refreshAfterDate = new Date(cleanConfirmed ? doneUntil : switchPending ? Date.now() + 4500 : armed ? armedUntil : (active ? Math.min(end, Date.now() + 60000) : Date.now() + 180000))
if (!config.runsInWidget && !changing && !command) await w.presentSmall()
Script.setWidget(w)
Script.complete()
