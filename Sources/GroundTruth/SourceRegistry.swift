import Foundation

/// How closely an Apple-docs source's SDK must match the project's SDK.
public enum SDKMatch: String, Codable, Sendable {
    /// Same major version and not newer than the project (27.0 docs are current for a 27.2 project).
    case sameMajor
    /// Exactly the project's major.minor (only 27.2 docs are current for a 27.2 project).
    case exact
}

/// The team's ground-truth index: the only sources an agent's answer may cite.
/// Usually decoded from a JSON file checked into the repo, so it is reviewed like code.
public struct SourceRegistry: Sendable {
    public enum Error: Swift.Error, Equatable {
        case duplicateID(String)
        case emptyID
        case invalidReviewWindow(Int)
    }

    public let projectSDK: SDKVersion
    public let sdkMatch: SDKMatch
    /// A team-owned source is overdue once this many days have passed since `lastReviewed`.
    public let reviewWindowDays: Int
    public let sources: [Source]
    private let byID: [String: Source]

    public init(projectSDK: SDKVersion, sdkMatch: SDKMatch = .sameMajor,
                reviewWindowDays: Int, sources: [Source]) throws {
        guard reviewWindowDays >= 1 else { throw Error.invalidReviewWindow(reviewWindowDays) }
        var index: [String: Source] = [:]
        var ordered: [Source] = []
        for source in sources.map({ $0.normalized() }) {
            guard !source.id.isEmpty else { throw Error.emptyID }
            guard index[source.id] == nil else { throw Error.duplicateID(source.id) }
            index[source.id] = source
            ordered.append(source)
        }
        self.projectSDK = projectSDK
        self.sdkMatch = sdkMatch
        self.reviewWindowDays = reviewWindowDays
        self.sources = ordered
        self.byID = index
    }

    /// Looks up a citation. Matching ignores case and surrounding whitespace.
    public func source(id: String) -> Source? {
        byID[Self.normalize(id)]
    }

    static func normalize(_ id: String) -> String {
        id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

extension SourceRegistry: Codable {
    private enum CodingKeys: String, CodingKey {
        case projectSDK, sdkMatch, reviewWindowDays, sources
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            projectSDK: c.decode(SDKVersion.self, forKey: .projectSDK),
            sdkMatch: c.decodeIfPresent(SDKMatch.self, forKey: .sdkMatch) ?? .sameMajor,
            reviewWindowDays: c.decode(Int.self, forKey: .reviewWindowDays),
            sources: c.decode([Source].self, forKey: .sources))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(projectSDK, forKey: .projectSDK)
        try c.encode(sdkMatch, forKey: .sdkMatch)
        try c.encode(reviewWindowDays, forKey: .reviewWindowDays)
        try c.encode(sources, forKey: .sources)
    }

    /// Encodes a registry in the same format `decode(from:)` reads (dates as `"yyyy-MM-dd"`).
    /// A plain `JSONEncoder` would write dates as numbers, which `decode(from:)` rejects.
    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(GroundTruthDates.dayString(date))
        }
        return try encoder.encode(self)
    }

    /// Decodes a registry file. Dates are calendar days (`"2026-11-02"`), read as UTC midnight.
    public static func decode(from data: Data) throws -> SourceRegistry {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withFullDate]
            formatter.timeZone = TimeZone(identifier: "UTC")
            guard let date = formatter.date(from: text) else {
                throw DecodingError.dataCorruptedError(
                    in: container, debugDescription: "Expected yyyy-MM-dd, got \(text)")
            }
            return date
        }
        return try decoder.decode(SourceRegistry.self, from: data)
    }
}
