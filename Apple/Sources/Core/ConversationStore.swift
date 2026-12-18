import Foundation

actor ConversationStore {
    private let fileURL: URL
    private let decoder = JSONDecoder()
    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()

    init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            self.fileURL = support
                .appendingPathComponent("Proactiview", isDirectory: true)
                .appendingPathComponent("conversations.json")
        }
    }

    func load() throws -> [Conversation] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return [] }
        return try decoder.decode([Conversation].self, from: Data(contentsOf: fileURL))
    }

    func save(_ conversations: [Conversation]) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try encoder.encode(conversations).write(to: fileURL, options: [.atomic, .completeFileProtection])
    }

    func mergeImported(_ imported: [Conversation]) throws -> [Conversation] {
        var merged = try load()
        var existingIDs = Set(merged.map(\.id))
        merged.append(contentsOf: imported.filter { existingIDs.insert($0.id).inserted })
        try save(merged)
        return merged
    }

    func importArchive(_ data: Data) throws -> PortableArchive {
        guard data.count <= PortableArchive.maximumBytes else { throw ArchiveError.archiveTooLarge }
        let archive = try decoder.decode(PortableArchive.self, from: data)
        try archive.validate()
        return archive
    }
}
