import Foundation

extension Verdict {
    /// A one-line, human-readable reason, used by the demo app and handy in CI logs.
    public var explanation: String {
        switch self {
        case .grounded(let sources):
            return "Grounded in " + sources.map(\.id).joined(separator: ", ")
        case .uncited:
            return "No source cited: treat as unverified"
        case .unregisteredSource(let id):
            return "Cites \(id), which is not in the team's registry"
        case .notCurrent(let source, let reason):
            return "\(source.id): \(reason.explanation)"
        case .admittedUnknown:
            return "Agent said it doesn't know: write the answer down"
        }
    }
}

extension StaleReason {
    public var explanation: String {
        switch self {
        case .sdkBehindProject(let cited, let project):
            return "docs are for SDK \(cited), project builds with \(project)"
        case .sdkAheadOfProject(let cited, let project):
            return "docs are for SDK \(cited), newer than the project's \(project)"
        case .sdkNotPinned:
            return "Apple docs with no SDK version"
        case .reviewOverdue(let date, let days):
            return "last reviewed \(GroundTruthDates.dayString(date)), review window is \(days) days"
        case .neverReviewed:
            return "never reviewed"
        case .reviewDateInFuture(let date):
            return "review date \(GroundTruthDates.dayString(date)) is in the future"
        }
    }
}

/// Calendar-day formatting in UTC, matching how registry files store dates.
public enum GroundTruthDates {
    public static func day(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate]
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter.date(from: text)
    }

    public static func dayString(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate]
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter.string(from: date)
    }
}
