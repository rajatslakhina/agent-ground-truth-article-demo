import Foundation

/// Why a registered source is not current enough to ground a claim.
public enum StaleReason: Equatable, Sendable {
    /// Apple docs pinned to an SDK the project has moved past.
    case sdkBehindProject(cited: SDKVersion, project: SDKVersion)
    /// Apple docs for a newer SDK (a beta, say) than the one the project builds with.
    case sdkAheadOfProject(cited: SDKVersion, project: SDKVersion)
    /// Apple docs registered without an SDK version.
    case sdkNotPinned
    /// A team-owned source whose last review is older than the review window.
    case reviewOverdue(lastReviewed: Date, windowDays: Int)
    /// A team-owned source with no review date.
    case neverReviewed
    /// A review date more than a day after the time of the check: usually a typo, never trusted.
    /// (Up to one day ahead is accepted, so a team ahead of UTC can enter today's local date.)
    case reviewDateInFuture(Date)
}

/// The gate's decision for one statement.
public enum Verdict: Equatable, Sendable {
    /// Every cited source is registered and current.
    case grounded([Source])
    /// A claim with no `[source: …]` tag, or a tag with no claim text (no visible letters or digits) in front of it.
    case uncited
    /// A cited id that isn't in the registry (a forum thread, a made-up id).
    case unregisteredSource(String)
    /// A registered source that is out of date.
    case notCurrent(Source, StaleReason)
    /// The agent said it doesn't know. Not a failure: it becomes a follow-up to write down.
    case admittedUnknown

    /// True for verdicts that stop the answer from passing.
    public var blocks: Bool {
        switch self {
        case .grounded, .admittedUnknown: return false
        case .uncited, .unregisteredSource, .notCurrent: return true
        }
    }
}

/// One checked line.
public struct CheckedStatement: Equatable, Sendable {
    public let statement: Statement
    public let verdict: Verdict
}

/// The result of checking one answer.
public struct GateReport: Equatable, Sendable {
    public let lines: [CheckedStatement]

    public var groundedCount: Int { lines.filter { if case .grounded = $0.verdict { return true }; return false }.count }
    public var blockedCount: Int { lines.filter { $0.verdict.blocks }.count }
    public var unknownCount: Int { lines.filter { $0.verdict == .admittedUnknown }.count }

    /// Passes only if nothing blocks and at least one claim is grounded.
    /// An empty answer, or one that is all `UNKNOWN:`, gives you nothing to act on, so it doesn't pass.
    public var passes: Bool { blockedCount == 0 && groundedCount > 0 }

    /// The questions the agent couldn't answer, to be answered once and written down.
    public var followUps: [String] {
        lines.compactMap { $0.verdict == .admittedUnknown ? $0.statement.text : nil }
    }
}

/// Checks that each line of an agent's answer cites a registered, current source.
///
/// It checks citations, not meaning: a claim that cites a real, current source the
/// source doesn't support still passes. A person still reads the cited source.
/// The unit is the line: tags at the end of a line cover everything on it, so ask
/// the agent for one claim per line.
public struct GroundingGate: Sendable {
    public let registry: SourceRegistry

    public init(registry: SourceRegistry) {
        self.registry = registry
    }

    public func check(_ answer: String, now: Date) -> GateReport {
        GateReport(lines: AnswerParser.parse(answer).map {
            CheckedStatement(statement: $0, verdict: verdict(for: $0, now: now))
        })
    }

    /// With several citations, every one must resolve and be current; the first
    /// failure, in citation order, is the verdict.
    public func verdict(for statement: Statement, now: Date) -> Verdict {
        if statement.kind == .unknown { return .admittedUnknown }
        // A bare tag ("[source: adr-0004]", "CLAIM: . [source: adr-0004]") claims nothing,
        // so it can't count as the grounded claim a passing report needs. Text with no
        // visible letters or digits (punctuation, combining marks, invisible characters)
        // counts as no text.
        guard !statement.sourceIDs.isEmpty, Self.hasVisibleLetterOrDigit(statement.text)
        else { return .uncited }
        var sources: [Source] = []
        for id in statement.sourceIDs {
            guard let source = registry.source(id: id) else { return .unregisteredSource(id) }
            if let reason = staleReason(for: source, now: now) { return .notCurrent(source, reason) }
            sources.append(source)
        }
        return .grounded(sources)
    }

    static func hasVisibleLetterOrDigit(_ text: String) -> Bool {
        let wanted: Set<Unicode.GeneralCategory> = [
            .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
            .decimalNumber, .letterNumber, .otherNumber
        ]
        return text.unicodeScalars.contains { scalar in
            !scalar.properties.isDefaultIgnorableCodePoint && wanted.contains(scalar.properties.generalCategory)
        }
    }

    public func staleReason(for source: Source, now: Date) -> StaleReason? {
        if source.kind.isVersionPinned {
            guard let cited = source.sdk else { return .sdkNotPinned }
            let project = registry.projectSDK
            if cited > project { return .sdkAheadOfProject(cited: cited, project: project) }
            switch registry.sdkMatch {
            case .sameMajor where cited.major < project.major,
                 .exact where cited < project:
                return .sdkBehindProject(cited: cited, project: project)
            default:
                return nil
            }
        }
        guard let reviewed = source.lastReviewed else { return .neverReviewed }
        // Dates are calendar days read as UTC midnight; allow one day of slack for time zones ahead of UTC.
        if reviewed > now.addingTimeInterval(86_400) { return .reviewDateInFuture(reviewed) }
        let window = TimeInterval(registry.reviewWindowDays) * 86_400
        if now.timeIntervalSince(reviewed) > window {
            return .reviewOverdue(lastReviewed: reviewed, windowDays: registry.reviewWindowDays)
        }
        return nil
    }
}
