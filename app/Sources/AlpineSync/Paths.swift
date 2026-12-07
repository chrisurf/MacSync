import Foundation

/// Environment variables: `ALPINESYNC_<key>`, or `MACSYNC_<key>` from before
/// the renaming (like `macsync_fs::env_var`).
enum Env {
    static func value(_ key: String) -> String? {
        let env = ProcessInfo.processInfo.environment
        return env["ALPINESYNC_\(key)"] ?? env["MACSYNC_\(key)"]
    }
}

/// Settings of the app up to 0.5 beta, when it was MacSync with its own
/// bundle identifier: taken over once, so window sizes and choices stay.
enum LegacyDefaults {
    static let oldDomain = "com.alpineperspective.macsync"

    static func migrate() {
        let d = UserDefaults.standard
        guard !d.bool(forKey: "migratedFromMacSync"),
              let old = d.persistentDomain(forName: oldDomain) else { return }
        for (key, value) in old {
            // Launch at login belonged to the old app: offer it again, so the
            // new app registers itself (see AppModel.launch).
            if key == "offeredLaunchAtLogin" { continue }
            let newKey = key.replacingOccurrences(of: "NSWindow Frame MacSync", with: "NSWindow Frame AlpineSync")
            if d.object(forKey: newKey) == nil { d.set(value, forKey: newKey) }
        }
        d.set(true, forKey: "migratedFromMacSync")
    }
}

/// File locations shared with the Rust side (see crates/daemon/src/config.rs).
enum Paths {
    static let home = FileManager.default.homeDirectoryForCurrentUser

    static var config: URL {
        if let p = Env.value("CONFIG") { return URL(fileURLWithPath: p) }
        return home.appendingPathComponent(".config/alpinesync/config.toml")
    }

    static var stateDir: URL {
        if let s = ConfigFile.load()?.string("state_dir") { return URL(fileURLWithPath: expand(s)) }
        return home.appendingPathComponent("Library/Application Support/AlpineSync")
    }

    static var socket: URL { stateDir.appendingPathComponent("daemon.sock") }

    static var logFile: URL { home.appendingPathComponent("Library/Logs/AlpineSync/daemon.log") }

    /// `alpinesync` inside the app bundle (Contents/Helpers, next to the app
    /// executable in Contents/MacOS); falls back to ~/.local/bin for development.
    /// ALPINESYNC_BIN overrides it (development, e.g. target/debug/alpinesync).
    static var binary: URL? {
        if let p = Env.value("BIN"), FileManager.default.isExecutableFile(atPath: p) {
            return URL(fileURLWithPath: p)
        }
        let bundled = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/alpinesync")
        if FileManager.default.isExecutableFile(atPath: bundled.path) { return bundled }
        let dev = home.appendingPathComponent(".local/bin/alpinesync")
        return FileManager.default.isExecutableFile(atPath: dev.path) ? dev : nil
    }

    static func expand(_ p: String) -> String {
        p.hasPrefix("~") ? home.path + p.dropFirst() : p
    }

    static func display(_ p: String) -> String {
        p.hasPrefix(home.path) ? "~" + p.dropFirst(home.path.count) : p
    }

    /// This Mac's name as configured, else the system's.
    static var deviceName: String {
        ConfigFile.load()?.string("device_name") ?? Host.current().localizedName ?? "Mac"
    }

    /// How long previous versions stay in the Alpine Sync trash ("7 Tage").
    static var trashKeepText: String {
        let d = ConfigFile.load()?.int("trash_retention_days", in: "sync") ?? 7
        return d == 1 ? "1 Tag" : "\(d) Tage"
    }

    /// Window title naming this Mac, so screenshots of both Macs can be told apart.
    static func windowTitle(_ title: String) -> String {
        "\(title) · \(deviceName)"
    }
}

/// Minimal reader/writer for the top-level string keys of config.toml.
/// Edits single lines so all other settings and comments stay untouched.
struct ConfigFile {
    var text: String

    static func load() -> ConfigFile? {
        (try? String(contentsOf: Paths.config, encoding: .utf8)).map(ConfigFile.init)
    }

    func string(_ key: String) -> String? {
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let l = line.trimmingCharacters(in: .whitespaces)
            if l.hasPrefix("[") { break } // top-level keys only
            guard l.hasPrefix(key), let eq = l.firstIndex(of: "=") else { continue }
            guard l[..<eq].trimmingCharacters(in: .whitespaces) == key else { continue }
            let v = l[l.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            guard v.count >= 2, v.first == "\"", v.last == "\"" else { return nil }
            return String(v.dropFirst().dropLast())
                .replacingOccurrences(of: "\\\"", with: "\"")
                .replacingOccurrences(of: "\\\\", with: "\\")
        }
        return nil
    }

    var port: Int {
        guard let l = string("listen"), let p = l.split(separator: ":").last.flatMap({ Int($0) }) else { return 47123 }
        return p
    }

    mutating func set(_ key: String, _ value: String) {
        let escaped = value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let newLine = "\(key) = \"\(escaped)\""
        var lines = text.components(separatedBy: "\n")
        if let i = lines.firstIndex(where: {
            let l = $0.trimmingCharacters(in: .whitespaces)
            return l.hasPrefix(key) && l.dropFirst(key.count).trimmingCharacters(in: .whitespaces).hasPrefix("=")
        }) {
            lines[i] = newLine
        } else if let i = lines.firstIndex(where: { $0.hasPrefix("[") }) {
            lines.insert(newLine, at: i)
        } else {
            lines.append(newLine)
        }
        text = lines.joined(separator: "\n")
    }

    /// Boolean `key` in the table `[section]`.
    func bool(_ key: String, in section: String) -> Bool? {
        switch raw(key, in: section) {
        case "true": return true
        case "false": return false
        default: return nil
        }
    }

    /// Integer `key` in the table `[section]`.
    func int(_ key: String, in section: String) -> Int? {
        raw(key, in: section).flatMap { Int($0) }
    }

    /// Unquoted value of `key` in `[section]`, without a trailing comment.
    private func raw(_ key: String, in section: String) -> String? {
        var inside = false
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let l = line.trimmingCharacters(in: .whitespaces)
            if l.hasPrefix("[") { inside = l == "[\(section)]"; continue }
            guard inside, let eq = l.firstIndex(of: "="), l[..<eq].trimmingCharacters(in: .whitespaces) == key else { continue }
            let v = l[l.index(after: eq)...].split(separator: "#").first ?? ""
            return v.trimmingCharacters(in: .whitespaces)
        }
        return nil
    }

    /// Set the integer `key` in `[section]`, adding the line (or the table) if missing.
    mutating func set(_ key: String, _ value: Int, in section: String) {
        setRaw(key, String(value), in: section)
    }

    mutating func set(_ key: String, _ value: Bool, in section: String) {
        setRaw(key, value ? "true" : "false", in: section)
    }

    private mutating func setRaw(_ key: String, _ value: String, in section: String) {
        let newLine = "\(key) = \(value)"
        var lines = text.components(separatedBy: "\n")
        var header: Int?
        for (i, line) in lines.enumerated() {
            let l = line.trimmingCharacters(in: .whitespaces)
            if l.hasPrefix("[") {
                if header != nil { break } // end of our table
                if l == "[\(section)]" { header = i }
                continue
            }
            guard header != nil, let eq = l.firstIndex(of: "="),
                  l[..<eq].trimmingCharacters(in: .whitespaces) == key else { continue }
            lines[i] = newLine
            text = lines.joined(separator: "\n")
            return
        }
        if let h = header {
            lines.insert(newLine, at: h + 1)
        } else {
            if lines.last?.isEmpty == false { lines.append("") }
            lines.append(contentsOf: ["[\(section)]", newLine])
        }
        text = lines.joined(separator: "\n")
    }

    func save() throws {
        try text.write(to: Paths.config, atomically: true, encoding: .utf8)
    }
}
