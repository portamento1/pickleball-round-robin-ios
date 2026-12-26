import Foundation

/// Atomic JSON file storage for the active session and saved rosters.
public final class LocalPersistence: @unchecked Sendable {
    public static let sessionFileName = "session.json"
    public static let rostersFileName = "rosters.json"
    public static let folderName = "PickleballRoundRobin"

    private let fileManager: FileManager
    private let baseURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private let lock = NSLock()

    /// - Parameter baseURL: Directory that will hold `session.json` and `rosters.json`.
    ///   Pass a temp directory in tests. When `nil`, Application Support is used.
    public init(baseURL: URL? = nil, fileManager: FileManager = .default) {
        self.fileManager = fileManager
        if let baseURL {
            self.baseURL = baseURL
        } else {
            let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? fileManager.temporaryDirectory
            self.baseURL = support.appendingPathComponent(Self.folderName, isDirectory: true)
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    public var directoryURL: URL { baseURL }

    public func loadSession() throws -> SessionState? {
        try load(SessionState.self, fileName: Self.sessionFileName)
    }

    public func saveSession(_ state: SessionState) throws {
        try save(state, fileName: Self.sessionFileName)
    }

    public func loadRosters() throws -> [SavedRoster] {
        try load([SavedRoster].self, fileName: Self.rostersFileName) ?? []
    }

    public func saveRosters(_ rosters: [SavedRoster]) throws {
        try save(rosters, fileName: Self.rostersFileName)
    }

    public func clearSession() throws {
        lock.lock()
        defer { lock.unlock() }
        let url = baseURL.appendingPathComponent(Self.sessionFileName)
        if fileManager.fileExists(atPath: url.path) {
            try fileManager.removeItem(at: url)
        }
    }

    private func ensureDirectory() throws {
        if !fileManager.fileExists(atPath: baseURL.path) {
            try fileManager.createDirectory(at: baseURL, withIntermediateDirectories: true)
        }
    }

    private func load<T: Decodable>(_ type: T.Type, fileName: String) throws -> T? {
        lock.lock()
        defer { lock.unlock() }
        let url = baseURL.appendingPathComponent(fileName)
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        let data = try Data(contentsOf: url)
        return try decoder.decode(T.self, from: data)
    }

    private func save<T: Encodable>(_ value: T, fileName: String) throws {
        lock.lock()
        defer { lock.unlock() }
        try ensureDirectory()
        let data = try encoder.encode(value)
        let destination = baseURL.appendingPathComponent(fileName)
        let temp = baseURL.appendingPathComponent(".\(fileName).\(UUID().uuidString).tmp")
        try data.write(to: temp, options: [.atomic])
        if fileManager.fileExists(atPath: destination.path) {
            _ = try fileManager.replaceItemAt(destination, withItemAt: temp)
        } else {
            try fileManager.moveItem(at: temp, to: destination)
        }
    }
}
