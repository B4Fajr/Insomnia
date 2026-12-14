import Foundation

/// Local, owner-only IPC. This feature does not listen on a network port.
@MainActor
final class PhoneControls {
    private struct Request: Decodable {
        let command: String
        let expires: TimeInterval
    }
    private struct Reply: Encodable {
        let ok: Bool
        let active: Bool
    }

    private let root = FileManager.default.homeDirectoryForCurrentUser
        .appending(path: "Library/Application Support/Insomnia/PhoneControls", directoryHint: .isDirectory)
    private weak var manager: SessionManager?
    private var task: Task<Void, Never>?

    init(manager: SessionManager) { self.manager = manager }

    func start() {
        guard task == nil else { return }
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
            let values = try root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard values.isDirectory == true, values.isSymbolicLink != true else { return }
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
        } catch {
            Log.error("phone controls directory unavailable: \(error)")
            return
        }
        task = Task { [weak self] in
            while !Task.isCancelled {
                await self?.process()
                try? await Task.sleep(for: .milliseconds(700))
            }
        }
    }

    private func process() async {
        guard let manager,
              let urls = try? FileManager.default.contentsOfDirectory(at: root,
                includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles])
        else { return }
        for url in urls {
            guard UUID(uuidString: url.deletingPathExtension().lastPathComponent) != nil,
                  let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey]),
                  values.isRegularFile == true, values.isSymbolicLink != true
            else { continue }
            if url.pathExtension == "reply" {
                if Date().timeIntervalSince(values.contentModificationDate ?? .distantFuture) > 120 {
                    try? FileManager.default.removeItem(at: url)
                }
                continue
            }
            guard url.pathExtension == "request" else { continue }
            let raw = (values.fileSize ?? 1025) <= 1024 ? try? Data(contentsOf: url) : nil
            do { try FileManager.default.removeItem(at: url) } catch { continue }
            guard let raw, let request = try? JSONDecoder().decode(Request.self, from: raw) else { continue }
            let now = Date().timeIntervalSince1970
            guard request.expires >= now, request.expires <= now + 60 else { continue }

            let ok: Bool
            switch request.command {
            case "on":
                if !manager.isActive { await manager.start(duration: 3600) }
                ok = manager.isActive
            case "add":
                if let previous = manager.session?.endsAt {
                    await manager.extend(by: 3600)
                    ok = (manager.session?.endsAt ?? .distantPast) > previous
                } else {
                    ok = false
                }
            case "subtract":
                if let previous = manager.session?.endsAt {
                    await manager.shorten(by: 3600)
                    ok = manager.session == nil || (manager.session?.endsAt ?? previous) < previous
                } else {
                    ok = true
                }
            case "off":
                if manager.isActive {
                    ok = await manager.end(reason: .user) == .restored && !manager.isActive
                } else {
                    ok = true
                }
            case "status": ok = true
            default: ok = false
            }
            if let data = try? JSONEncoder().encode(Reply(ok: ok, active: manager.isActive)) {
                try? data.write(to: url.deletingPathExtension().appendingPathExtension("reply"), options: .atomic)
            }
        }
    }
}
