import AppKit
import ApplicationServices
import Darwin
import Foundation

struct Row: Codable, Equatable {
    let id: String
    let kind: String
    let selected: Bool
}
struct Choice: Codable {
    let id: String
    let label: String
    let selected: Bool
}
struct Choices: Codable {
    let hotspot: Choice?
    let known: Choice?
    let timestamp: Date
}
struct Plan: Codable {
    let code: String
    var target: String? = nil
    var remember: String? = nil
    var choices: Choices? = nil
}
func next(_ rows: [Row], hotspot: String, previous: String?) -> Plan {
    let selected = rows.filter(\.selected)
    guard selected.count == 1, let current = selected.first else { return Plan(code:"no-current-network") }
    if current.kind == "hotspot" {
        guard current.id == hotspot else { return Plan(code:"wrong-hotspot") }
        let known = rows.filter { $0.kind == "wifi" }
        guard let choice = known.first(where: { $0.id == previous }) ?? known.first else {
            return Plan(code:"known-wifi-unavailable")
        }
        return Plan(code:"ready",target:choice.id)
    }
    guard rows.filter({$0.kind == "hotspot" && $0.id == hotspot}).count == 1 else {
        return Plan(code:"hotspot-unavailable")
    }
    return Plan(code:"ready",target:hotspot,remember:current.id)
}
func visibleChoices(_ rows: [Row], hotspot: String) -> Choices {
    func choice(_ row: Row?) -> Choice? {
        guard let row, row.id.hasPrefix("wifi-network-") else { return nil }
        let raw = row.id.dropFirst("wifi-network-".count)
        let label = String(raw.unicodeScalars.filter {
            !CharacterSet.controlCharacters.contains($0) && !CharacterSet.illegalCharacters.contains($0)
        }.prefix(32))
        return label.isEmpty ? nil : Choice(id:row.id,label:label,selected:row.selected)
    }
    let matching = rows.filter { $0.kind == "hotspot" && $0.id == hotspot }
    return Choices(hotspot:choice(matching.count == 1 ? matching.first : nil),
        known:choice(rows.first(where:{$0.kind == "wifi" && $0.id != hotspot})),timestamp:Date())
}
func attr(_ el: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(el,name as CFString,&value) == .success ? value : nil
}
func string(_ el: AXUIElement,_ key: String) -> String { attr(el,key) as? String ?? "" }
func enabledAction(_ el: AXUIElement, _ action: String) -> Bool {
    var names: CFArray?
    return AXUIElementCopyActionNames(el,&names) == .success && (names as? [String])?.contains(action) == true
}
func press(_ el: AXUIElement) -> Bool {
    enabledAction(el,"AXPress") && AXUIElementPerformAction(el,kAXPressAction as CFString) == .success
}
func walk(_ root: AXUIElement,_ maxDepth: Int = 7) -> [AXUIElement] {
    var found: [AXUIElement]=[]
    func visit(_ el: AXUIElement,_ depth: Int) {
        if found.count >= 400 || depth > maxDepth || found.contains(where:{CFEqual($0,el)}) { return }
        found.append(el)
        for key in ["AXChildren","AXWindows","AXMenuBar","AXExtrasMenuBar"] {
            if let list=attr(el,key) as? [AXUIElement] { for child in list { visit(child,depth+1) } }
            else if let val=attr(el,key), CFGetTypeID(val)==AXUIElementGetTypeID() {
                visit(unsafeBitCast(val,to:AXUIElement.self),depth+1)
            }
        }
    }
    visit(root,0)
    return found
}
func rows(_ nodes: [AXUIElement]) -> [(Row,AXUIElement)] {
    var results:[(Row,AXUIElement)]=[]
    var section: String?
    for el in nodes {
        let id=string(el,"AXIdentifier"), desc=string(el,"AXDescription")
        let role=string(el,"AXRole")
        let labels = [string(el,"AXTitle"),desc,string(el,"AXValue")].map {
            $0.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        }
        if ["AXHeading","AXStaticText","AXDisclosureTriangle","AXButton"].contains(role) {
            if labels.contains("personal hotspot") { section="hotspot" }
            else if labels.contains("known network") || labels.contains("known networks") { section="wifi" }
            else if labels.contains("other network") || labels.contains("other networks") { section=nil }
        }
        guard id.hasPrefix("wifi-network-"), enabledAction(el,"AXPress"),
              let state=attr(el,"AXValue") else { continue }
        let selected=(state as? NSNumber)?.boolValue ?? ["on","1"].contains((state as? String ?? "").lowercased())
        let type: String
        if desc.range(of:", Personal Hotspot,",options:.caseInsensitive) != nil { type="hotspot" }
        else if section=="wifi" { type="wifi" }
        else { continue }
        if !results.contains(where:{$0.0.id==id}) { results.append((Row(id:id,kind:type,selected:selected),el)) }
    }
    return results
}
func menu(_ app: AXUIElement) -> [(Row,AXUIElement)] {
    var tree=walk(app)
    if tree.contains(where:{string($0,"AXIdentifier") == "wifi-header"}) && !rows(tree).isEmpty { return rows(tree) }
    // Never press a generic Wi-Fi toggle. Open only the dedicated menu-bar item.
    let ids = ["com.apple.menuextra.wifi", "com.apple.controlcenter.wifi", "com.apple.controlcenter.wifi.statusitem"]
    let menuItems=tree.filter { ids.contains(string($0,"AXIdentifier").lowercased()) && enabledAction($0,"AXPress") }
    var opened=false
    if menuItems.count == 1, let item=menuItems.first { opened=press(item) }
    if !opened {
        let ccIDs = ["com.apple.menuextra.controlcenter","com.apple.controlcenter","com.apple.controlcenter.statusitem"]
        let ccItems=tree.filter {
            ccIDs.contains(string($0,"AXIdentifier").lowercased()) &&
            ["AXMenuBarItem","AXMenuExtra","AXButton"].contains(string($0,"AXRole")) &&
            enabledAction($0,"AXPress")
        }
        if ccItems.count==1, let cc=ccItems.first { opened=press(cc) }
    }
    var openedDetails=false
    for _ in 0..<16 {
        if !opened && !openedDetails && !tree.contains(where:{
            ["wifi","wifi-header","wifi-module"].contains(string($0,"AXIdentifier").lowercased())
        }) { break }
        Thread.sleep(forTimeInterval:0.12)
        tree=walk(app)
        let observed=rows(tree)
        if !observed.isEmpty { return observed }
        if !openedDetails {
            let expanders = tree.filter { el in
                let name=string(el,"AXDescription").replacingOccurrences(of:"‑",with:"-").lowercased()
                let id=string(el,"AXIdentifier").lowercased()
                return ["wifi","wifi-header","wifi-module"].contains(id) || name=="wi-fi"
            }
            for el in expanders {
                var names: CFArray?
                if AXUIElementCopyActionNames(el,&names) == .success,
                   let action=(names as? [String])?.first(where:{
                       ["show details","axshowdetails"].contains($0.lowercased())
                   }), AXUIElementPerformAction(el,action as CFString) == .success {
                    openedDetails=true
                    break
                }
            }
        }
    }
    return []
}
let dir=FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Insomnia Widget/relay/instant-switch",isDirectory:true)
let fm=FileManager.default
let config=fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Insomnia/config.json")
let args=CommandLine.arguments
func emit(_ p: Plan,_ id:String) {
    let file=dir.appendingPathComponent(id+".json")
    if let data=try? JSONEncoder().encode(p) {
        try? data.write(to:file,options:.atomic)
        try? fm.setAttributes([.posixPermissions:0o600], ofItemAtPath:file.path)
    }
}
if args.contains("--self-test") {
    let iphone=Row(id:"phone",kind:"hotspot",selected:false)
    for name in ["home","campus","cafe"] {
        let wifi=Row(id:name,kind:"wifi",selected:true)
        let plan=next([wifi,iphone],hotspot:"phone",previous:"old")
        precondition(plan.target=="phone" && plan.remember==name)
        let after=next([Row(id:name,kind:"wifi",selected:false),Row(id:"phone",kind:"hotspot",selected:true)],hotspot:"phone",previous:name)
        precondition(after.target==name)
    }
    let onPhone=Row(id:"phone",kind:"hotspot",selected:true)
    let campus=Row(id:"campus",kind:"wifi",selected:false)
    let guest=Row(id:"guest",kind:"other",selected:false)
    precondition(next([onPhone,guest,campus],hotspot:"phone",previous:"home").target=="campus")
    precondition(next([onPhone,guest],hotspot:"phone",previous:"home").code=="known-wifi-unavailable")
    precondition(next([Row(id:"home",kind:"wifi",selected:true),iphone],hotspot:"other-phone",previous:nil).code=="hotspot-unavailable")
    let choices=visibleChoices([Row(id:"wifi-network-mock-other",kind:"other",selected:false),
        Row(id:"wifi-network-campus",kind:"wifi",selected:false),Row(id:"wifi-network-home",kind:"wifi",selected:false),
        Row(id:"wifi-network-iPhone",kind:"hotspot",selected:true)],hotspot:"wifi-network-iPhone")
    precondition(choices.known?.label=="campus" && choices.hotspot?.selected==true)
    precondition(visibleChoices([],hotspot:"wifi-network-iPhone").hotspot == nil)
    print("Verified only displayed exact hotspot and first Known Network; ignored unknown networks.")
    exit(0)
}
if args.count != 3 || !["--check","--describe-menu","--scan","--use-hotspot","--use-known"].contains(args[1]) {
    let opts=[kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String:true] as CFDictionary
    let ok=AXIsProcessTrustedWithOptions(opts)
    let mac = NSApplication.shared
    mac.setActivationPolicy(.accessory)
    mac.activate(ignoringOtherApps:true)
    let alert=NSAlert()
    alert.messageText=ok ? "Insomnia Network Switch is authorized" : "Allow Insomnia Network Switch"
    alert.informativeText=ok ? "No network was changed." : "In System Settings → Privacy & Security → Accessibility, enable Insomnia Network Switch. It uses the Mac’s Wi-Fi menu and stores no Wi-Fi passwords."
    alert.addButton(withTitle:"OK")
    _ = alert.runModal()
    exit(0)
}
let id=args[2]
guard UUID(uuidString:id) != nil else { exit(64) }
guard AXIsProcessTrusted() else { emit(Plan(code:"permission"),id); exit(0) }
if args[1]=="--check" { emit(Plan(code:"authorized"),id); exit(0) }
guard let data=try? Data(contentsOf:config),
      let dict=(try? JSONSerialization.jsonObject(with:data)) as? [String:Any],
      let name=(dict["hotspotSSID"] as? String)?.trimmingCharacters(in:.whitespacesAndNewlines), !name.isEmpty,
      let center=NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.controlcenter").first else {
    emit(Plan(code:"no-hotspot-configuration"),id); exit(0)
}
let treeRoot=AXUIElementCreateApplication(center.processIdentifier)
if args[1]=="--describe-menu" {
    let relevant=walk(treeRoot).compactMap { el -> String? in
        let ident=string(el,"AXIdentifier"),role=string(el,"AXRole")
        let desc=string(el,"AXDescription")
        guard ident.lowercased().contains("wifi") || ident.lowercased().contains("controlcenter") ||
              role=="AXMenuBarItem" || role=="AXMenuBar" || role=="AXWindow" else { return nil }
        var keys: CFArray?
        _=AXUIElementCopyActionNames(el,&keys)
        let actions=(keys as? [String] ?? []).joined(separator:",")
        return "\(role)|\(ident)|\(desc)|\(actions)"
    }
    let f=dir.appendingPathComponent(id+".txt")
    try? relevant.joined(separator:"\n").write(to:f,atomically:true,encoding:.utf8)
    exit(0)
}
let observed=menu(treeRoot)
guard !observed.isEmpty else { emit(Plan(code:"wifi-menu-unavailable"),id); exit(0) }
let choiceFile=dir.appendingPathComponent("menu-choices.json")
let current=visibleChoices(observed.map{$0.0},hotspot:"wifi-network-"+name)
if args[1]=="--scan" {
    do {
        try JSONEncoder().encode(current).write(to:choiceFile,options:.atomic)
        try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:choiceFile.path)
        emit(Plan(code:"listed",choices:current),id)
    } catch { emit(Plan(code:"options-not-saved"),id) }
    exit(0)
}
guard let cached=try? Data(contentsOf:choiceFile), let saved=try? JSONDecoder().decode(Choices.self,from:cached),
      Date().timeIntervalSince(saved.timestamp) < 75 else { emit(Plan(code:"choices-expired"),id);exit(0) }
let isHotspot = args[1] == "--use-hotspot"
guard let chosen = isHotspot ? saved.hotspot : saved.known,
      let latest = isHotspot ? current.hotspot : current.known,
      latest.id == chosen.id,
      let target=observed.first(where:{$0.0.id==chosen.id}) else {
    emit(Plan(code:"choice-changed"),id); exit(0)
}
if latest.selected { emit(Plan(code:"already-selected"),id); exit(0) }
guard string(target.1,"AXIdentifier")==chosen.id, press(target.1) else {
    emit(Plan(code:"mac-did-not-select"),id);exit(0)
}
try? fm.removeItem(at:choiceFile)
emit(Plan(code:"selected"),id)
