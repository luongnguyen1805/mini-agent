import Foundation

enum RegistrySource: CaseIterable, Hashable {
    case local
    case hosted

    var title: String {
        switch self {
        case .local: "Local"
        case .hosted: "luongnguyen1805.github.io/mini-agent"
        }
    }
}

struct StoreListing: Identifiable, Hashable {
    struct ID: Hashable {
        let source: RegistrySource
        let name: String
    }

    let source: RegistrySource
    let entry: RegistryEntry
    let package: AgentPackage

    var id: ID { ID(source: source, name: entry.name) }
}

/// One `[[package]]` entry of the Registry Index "mini-agent.toml".
struct RegistryEntry: Hashable {
    /// Package name: the installed folder name without ".agent".
    let name: String
    let description: String
    /// Version of the released package.
    let version: PackageVersion
    /// What changed in `version`.
    let updateDescription: String?
    /// Archive location: path relative to the Registry root, or a URL.
    let releaseArchive: String
    /// Manual location, same rules as `releaseArchive`.
    let manual: String?
}

/// Local Registry: a folder with the index "mini-agent.toml", package archives and manuals.
struct LocalRegistry {
    static let indexName = "mini-agent.toml"

    /// "~/Documents/Mini Agent Registry".
    static let standard = LocalRegistry(
        root: URL.documentsDirectory.appending(path: "Mini Agent Registry", directoryHint: .isDirectory)
    )

    let root: URL

    var index: URL { root.appending(path: Self.indexName, directoryHint: .notDirectory) }

    var displayPath: String { "~/Documents/Mini Agent Registry" }

    func load() throws -> [RegistryEntry] {
        guard FileManager.default.fileExists(atPath: index.path) else {
            throw RegistryError.missingIndex(displayPath)
        }
        return try RegistryIndex.parse(String(contentsOf: index, encoding: .utf8))
    }

    /// Location of an archive or manual: an http(s) URL as is, otherwise a file inside the Registry folder.
    /// Returns nil for a path that leaves the Registry folder.
    func resolve(_ location: String) -> URL? {
        if let url = URL(string: location), let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" {
            return url
        }
        let base = root.standardizedFileURL.path
        let url = root.appending(path: location).standardizedFileURL
        guard url.path.hasPrefix(base.hasSuffix("/") ? base : base + "/") else { return nil }
        return url
    }
}

struct RemoteRegistry {
    static let standard = RemoteRegistry(
        index: URL(string: "https://luongnguyen1805.github.io/mini-agent/mini-agent.toml")!
    )

    let index: URL

    func load() async throws -> [RegistryEntry] {
        let request = URLRequest(url: index, timeoutInterval: 5)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode) else {
            throw URLError(.badServerResponse)
        }
        guard let text = String(data: data, encoding: .utf8) else {
            throw URLError(.cannotDecodeContentData)
        }
        return try RegistryIndex.parse(text).map { entry in
            guard let archive = Self.webURL(entry.releaseArchive) else {
                throw URLError(.badURL)
            }
            return RegistryEntry(
                name: entry.name,
                description: entry.description,
                version: entry.version,
                updateDescription: entry.updateDescription,
                releaseArchive: archive.absoluteString,
                manual: entry.manual.flatMap(Self.webURL)?.absoluteString
            )
        }
    }

    private static func webURL(_ location: String) -> URL? {
        guard let url = URL(string: location),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              let host = url.host, !host.isEmpty
        else { return nil }
        return url
    }
}

enum RegistryError: LocalizedError {
    case missingIndex(String)
    case invalidLine(Int, String)
    case missingField(String, line: Int)
    case invalidName(String, line: Int)
    case invalidVersion(String, line: Int)

    var errorDescription: String? {
        switch self {
        case .missingIndex(let path):
            "No \(LocalRegistry.indexName) in \(path)."
        case .invalidLine(let line, let reason):
            "\(LocalRegistry.indexName), line \(line): \(reason)."
        case .missingField(let field, let line):
            "\(LocalRegistry.indexName), package at line \(line): missing \(field)."
        case .invalidName(let name, let line):
            "\(LocalRegistry.indexName), line \(line): invalid package name \"\(name)\"."
        case .invalidVersion(let version, let line):
            "\(LocalRegistry.indexName), package at line \(line): invalid version \"\(version)\" (expected {Major}.{Minor})."
        }
    }
}

/// Reader for the Registry Index: `[[package]]` tables with string fields.
/// Other tables, and keys outside `[[package]]`, are ignored.
enum RegistryIndex {
    static func parse(_ text: String) throws -> [RegistryEntry] {
        var entries: [RegistryEntry] = []
        var names = Set<String>()
        var fields: [String: String]?
        var entryLine = 0

        func finishEntry() throws {
            guard let current = fields else { return }
            fields = nil
            guard let name = current["name"] else { throw RegistryError.missingField("name", line: entryLine) }
            guard let archive = current["release-archive"] else {
                throw RegistryError.missingField("release-archive", line: entryLine)
            }
            guard let versionText = current["version"] else {
                throw RegistryError.missingField("version", line: entryLine)
            }
            guard isValidPackageName(name) else { throw RegistryError.invalidName(name, line: entryLine) }
            guard let version = PackageVersion(versionText) else {
                throw RegistryError.invalidVersion(versionText, line: entryLine)
            }
            // The first entry of a name wins.
            guard names.insert(name).inserted else { return }
            entries.append(RegistryEntry(
                name: name,
                description: current["description"] ?? "",
                version: version,
                updateDescription: current["update-description"].flatMap { $0.isEmpty ? nil : $0 },
                releaseArchive: archive,
                manual: current["manual"]
            ))
        }

        for (offset, rawLine) in text.components(separatedBy: .newlines).enumerated() {
            let lineNumber = offset + 1
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }

            if line.hasPrefix("[") {
                // Table headers hold no strings, so a "#" starts a comment.
                let header = line.split(separator: "#", maxSplits: 1)[0].trimmingCharacters(in: .whitespaces)
                try finishEntry()
                if header == "[[package]]" {
                    fields = [:]
                    entryLine = lineNumber
                }
                continue
            }

            guard fields != nil else { continue }
            let (key, value) = try keyValue(line, lineNumber: lineNumber)
            if let value {
                fields?[key] = value
            } else if stringKeys.contains(key) {
                throw RegistryError.invalidLine(lineNumber, "\(key) must be a string")
            }
        }
        try finishEntry()
        return entries
    }

    private static let stringKeys: Set = [
        "name", "description", "version", "update-description", "release-archive", "manual",
    ]

    /// A package name becomes a folder name: no path separators, not hidden.
    static func isValidPackageName(_ name: String) -> Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty
            && !name.contains("/")
            && !name.contains(":")
            && !name.contains("\0")
            && !name.hasPrefix(".")
    }

    /// Splits `key = value`; the value is nil when it is not a string.
    static func keyValue(_ line: String, lineNumber: Int) throws -> (String, String?) {
        guard let equals = line.firstIndex(of: "=") else {
            throw RegistryError.invalidLine(lineNumber, "expected key = value")
        }
        var key = line[..<equals].trimmingCharacters(in: .whitespaces)
        if key.count >= 2, key.first == "\"" || key.first == "'", key.last == key.first {
            key = String(key.dropFirst().dropLast())
        }
        guard !key.isEmpty else { throw RegistryError.invalidLine(lineNumber, "missing key") }

        let rest = Substring(line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces))
        guard let quote = rest.first, quote == "\"" || quote == "'" else { return (key, nil) }

        let (value, remainder) = try quote == "\""
            ? basicString(rest.dropFirst(), lineNumber: lineNumber)
            : literalString(rest.dropFirst(), lineNumber: lineNumber)
        let trailing = remainder.trimmingCharacters(in: .whitespaces)
        guard trailing.isEmpty || trailing.hasPrefix("#") else {
            throw RegistryError.invalidLine(lineNumber, "unexpected text after value")
        }
        return (key, value)
    }

    /// Reads a basic string after its opening quote; returns the value and the text after the closing quote.
    private static func basicString(_ text: Substring, lineNumber: Int) throws -> (String, Substring) {
        var value = ""
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            index = text.index(after: index)
            switch character {
            case "\"":
                return (value, text[index...])
            case "\\":
                guard index < text.endIndex else { break }
                let escape = text[index]
                index = text.index(after: index)
                switch escape {
                case "\"": value.append("\"")
                case "\\": value.append("\\")
                case "n": value.append("\n")
                case "t": value.append("\t")
                case "r": value.append("\r")
                case "b": value.append("\u{08}")
                case "f": value.append("\u{0C}")
                case "u", "U":
                    let length = escape == "u" ? 4 : 8
                    guard let end = text.index(index, offsetBy: length, limitedBy: text.endIndex),
                          let code = UInt32(text[index..<end], radix: 16),
                          let scalar = Unicode.Scalar(code)
                    else {
                        throw RegistryError.invalidLine(lineNumber, "invalid unicode escape")
                    }
                    value.unicodeScalars.append(scalar)
                    index = end
                default:
                    throw RegistryError.invalidLine(lineNumber, "invalid escape \\\(escape)")
                }
            default:
                value.append(character)
            }
        }
        throw RegistryError.invalidLine(lineNumber, "unterminated string")
    }

    /// Reads a literal string (no escapes) after its opening quote.
    private static func literalString(_ text: Substring, lineNumber: Int) throws -> (String, Substring) {
        guard let close = text.firstIndex(of: "'") else {
            throw RegistryError.invalidLine(lineNumber, "unterminated string")
        }
        return (String(text[..<close]), text[text.index(after: close)...])
    }
}

/// Package version "{Major}.{Minor}"; ordered by Major, then Minor, as numbers.
struct PackageVersion: Comparable, Hashable, CustomStringConvertible {
    let major: Int
    let minor: Int

    init?(_ text: String) {
        guard let match = text.wholeMatch(of: #/(\d+)\.(\d+)/#),
              let major = Int(match.1), let minor = Int(match.2)
        else {
            return nil
        }
        self.major = major
        self.minor = minor
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.major, lhs.minor) < (rhs.major, rhs.minor)
    }

    var description: String { "\(major).\(minor)" }
}

/// "package.toml" at the package root: `version` and `update-description`.
struct PackageManifest: Hashable {
    static let fileName = "package.toml"

    let version: PackageVersion
    let updateDescription: String?
    /// `interface` value; Folder when missing.
    let interface: PackageInterface

    /// nil when the file is missing, unreadable, or has no valid version.
    init?(packageFolder: URL) {
        let file = packageFolder.appending(path: Self.fileName, directoryHint: .notDirectory)
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        var fields: [String: String] = [:]
        for (offset, rawLine) in text.components(separatedBy: .newlines).enumerated() {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            // Top-level keys only: stop at the first table.
            if line.hasPrefix("[") { break }
            guard let pair = try? RegistryIndex.keyValue(line, lineNumber: offset + 1), let value = pair.1 else { continue }
            fields[pair.0] = value
        }
        guard let version = fields["version"].flatMap(PackageVersion.init) else { return nil }
        self.version = version
        updateDescription = fields["update-description"].flatMap { $0.isEmpty ? nil : $0 }
        interface = PackageInterface(manifestValue: fields["interface"].flatMap { $0.isEmpty ? nil : $0 })
    }
}

/// Reads the summary of a manual page from its `<meta name="description" content="...">`.
enum ManualPage {
    static func description(at url: URL) -> String? {
        guard let html = try? String(contentsOf: url, encoding: .utf8),
              let match = html.firstMatch(of: #/<meta\s+name="description"\s+content="([^"]*)"/#)
        else {
            return nil
        }
        return String(match.1)
    }
}
