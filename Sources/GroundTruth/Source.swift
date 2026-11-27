import Foundation

/// What kind of ground truth a source is. The kind decides how "current" is judged.
public enum SourceKind: String, Codable, Sendable, CaseIterable {
    /// Apple documentation or release notes. Current means pinned to an SDK
    /// that matches the project's SDK under the registry's `SDKMatch` rule.
    case appleDocs
    /// An architecture decision record (ADR) the team owns.
    case decisionRecord
    /// A runbook or checklist the team owns.
    case runbook
    /// Any other written-down team answer.
    case teamNote

    /// Apple docs are judged by SDK version; team-owned sources by review date.
    public var isVersionPinned: Bool { self == .appleDocs }
}

/// One entry in the team's ground-truth index.
///
/// `sdk` is only read for `.appleDocs`; `lastReviewed` is only read for team-owned kinds.
public struct Source: Codable, Hashable, Sendable, Identifiable {
    /// Lowercased and trimmed when the registry is built, so citations match case-insensitively.
    public let id: String
    public let kind: SourceKind
    public let title: String
    /// A URL or a repository path. Not fetched or checked by this library.
    public let location: String
    public let sdk: SDKVersion?
    public let owner: String?
    public let lastReviewed: Date?

    public init(
        id: String,
        kind: SourceKind,
        title: String,
        location: String,
        sdk: SDKVersion? = nil,
        owner: String? = nil,
        lastReviewed: Date? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.location = location
        self.sdk = sdk
        self.owner = owner
        self.lastReviewed = lastReviewed
    }

    func normalized() -> Source {
        Source(id: SourceRegistry.normalize(id), kind: kind, title: title, location: location,
               sdk: sdk, owner: owner, lastReviewed: lastReviewed)
    }
}
