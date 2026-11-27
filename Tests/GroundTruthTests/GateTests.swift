import Foundation
import Testing
@testable import GroundTruth

private func day(_ s: String) -> Date {
    guard let date = GroundTruthDates.day(s) else { fatalError("bad test date \(s)") }
    return date
}

private func registry(
    sdk: String = "27.2", match: SDKMatch = .sameMajor, window: Int = 180, _ sources: [Source]
) throws -> SourceRegistry {
    try SourceRegistry(projectSDK: try #require(SDKVersion(sdk)), sdkMatch: match,
                       reviewWindowDays: window, sources: sources)
}

private let adr = Source(id: "adr-1", kind: .decisionRecord, title: "ADR", location: "docs/adr/1.md",
                         lastReviewed: day("2026-11-01"))

@Suite("GroundingGate")
struct GateTests {
    let now = day("2026-11-27")

    @Test func groundedClaimPasses() throws {
        let report = GroundingGate(registry: try registry([adr])).check("CLAIM: A [source: ADR-1]", now: now)
        #expect(report.lines.first?.verdict == .grounded([adr]))
        #expect(report.passes)
    }

    @Test func uncitedProseBlocks() throws {
        let report = GroundingGate(registry: try registry([adr])).check("CLAIM: A [source: adr-1]\nJust delete DerivedData.", now: now)
        #expect(report.lines.map(\.verdict) == [.grounded([adr]), .uncited])
        #expect(!report.passes)
    }

    @Test func unregisteredSourceBlocks() throws {
        let v = GroundingGate(registry: try registry([adr])).check("CLAIM: A [source: forum-123]", now: now).lines.first?.verdict
        #expect(v == .unregisteredSource("forum-123"))
    }

    @Test func everyCitationMustPassAndFirstFailureWins() throws {
        let gate = GroundingGate(registry: try registry([adr]))
        #expect(gate.check("CLAIM: A [source: adr-1, nope, alsonope]", now: now).lines.first?.verdict == .unregisteredSource("nope"))
    }

    @Test func citationsAreCheckedOneAtATimeInOrder() throws {
        let old = Source(id: "old", kind: .runbook, title: "", location: "", lastReviewed: day("2020-01-01"))
        let gate = GroundingGate(registry: try registry([adr, old]))
        // A stale registered source before an unregistered one: the stale one decides.
        #expect(gate.check("CLAIM: A [source: old, nope]", now: now).lines.first?.verdict
                == .notCurrent(old, .reviewOverdue(lastReviewed: day("2020-01-01"), windowDays: 180)))
        #expect(gate.check("CLAIM: A [source: nope, old]", now: now).lines.first?.verdict == .unregisteredSource("nope"))
    }

    @Test func reviewWindowBoundary() throws {
        let gate = GroundingGate(registry: try registry(window: 10, [adr]))
        // Exactly 10 days after review is still current; one second later is overdue.
        let edge = day("2026-11-11")
        #expect(gate.staleReason(for: adr, now: edge) == nil)
        #expect(gate.staleReason(for: adr, now: edge.addingTimeInterval(1))
                == .reviewOverdue(lastReviewed: day("2026-11-01"), windowDays: 10))
    }

    @Test func neverReviewedAndFutureDates() throws {
        let never = Source(id: "n", kind: .runbook, title: "", location: "")
        let future = Source(id: "f", kind: .teamNote, title: "", location: "", lastReviewed: day("2027-01-01"))
        let tomorrow = Source(id: "t", kind: .teamNote, title: "", location: "", lastReviewed: day("2026-11-28"))
        let twoDaysAhead = Source(id: "u", kind: .teamNote, title: "", location: "", lastReviewed: day("2026-11-29"))
        let gate = GroundingGate(registry: try registry([never, future, tomorrow, twoDaysAhead]))
        #expect(gate.staleReason(for: never, now: now) == .neverReviewed)
        #expect(gate.staleReason(for: future, now: now) == .reviewDateInFuture(day("2027-01-01")))
        // Tomorrow's date (a team ahead of UTC entering its local "today") is accepted; two days ahead is not.
        #expect(gate.staleReason(for: tomorrow, now: now) == nil)
        #expect(gate.staleReason(for: twoDaysAhead, now: now) == .reviewDateInFuture(day("2026-11-29")))
    }

    @Test func appleDocsSameMajorRule() throws {
        let gate = GroundingGate(registry: try registry([]))
        func docs(_ v: String?) -> Source {
            Source(id: "d", kind: .appleDocs, title: "", location: "", sdk: v.flatMap(SDKVersion.init))
        }
        #expect(gate.staleReason(for: docs("27.0"), now: now) == nil)
        #expect(gate.staleReason(for: docs("27.2"), now: now) == nil)
        #expect(gate.staleReason(for: docs("26.4"), now: now)
                == .sdkBehindProject(cited: SDKVersion(major: 26, minor: 4), project: SDKVersion(major: 27, minor: 2)))
        #expect(gate.staleReason(for: docs("27.3"), now: now)
                == .sdkAheadOfProject(cited: SDKVersion(major: 27, minor: 3), project: SDKVersion(major: 27, minor: 2)))
        #expect(gate.staleReason(for: docs(nil), now: now) == .sdkNotPinned)
    }

    @Test func appleDocsExactRule() throws {
        let gate = GroundingGate(registry: try registry(match: .exact, []))
        let older = Source(id: "d", kind: .appleDocs, title: "", location: "", sdk: SDKVersion(major: 27, minor: 0))
        let same = Source(id: "e", kind: .appleDocs, title: "", location: "", sdk: SDKVersion(major: 27, minor: 2))
        #expect(gate.staleReason(for: older, now: now)
                == .sdkBehindProject(cited: SDKVersion(major: 27, minor: 0), project: SDKVersion(major: 27, minor: 2)))
        #expect(gate.staleReason(for: same, now: now) == nil)
    }

    @Test func appleDocsIgnoreReviewDatesAndTeamDocsIgnoreSDK() throws {
        let oldReviewedDocs = Source(id: "d", kind: .appleDocs, title: "", location: "",
                                     sdk: SDKVersion(major: 27, minor: 2), lastReviewed: day("2020-01-01"))
        let teamWithOldSDK = Source(id: "t", kind: .teamNote, title: "", location: "",
                                    sdk: SDKVersion(major: 20, minor: 0), lastReviewed: day("2026-11-20"))
        let gate = GroundingGate(registry: try registry([oldReviewedDocs, teamWithOldSDK]))
        #expect(gate.staleReason(for: oldReviewedDocs, now: now) == nil)
        #expect(gate.staleReason(for: teamWithOldSDK, now: now) == nil)
    }

    @Test func bareTagIsNotAGroundedClaim() throws {
        let gate = GroundingGate(registry: try registry([adr]))
        #expect(gate.check("CLAIM: [source: adr-1]", now: now).lines.first?.verdict == .uncited)
        #expect(gate.check("CLAIM: . [source: adr-1]", now: now).lines.first?.verdict == .uncited)
        #expect(gate.check("CLAIM: \u{200B} [source: adr-1]", now: now).lines.first?.verdict == .uncited)
        #expect(gate.check("CLAIM: \u{0301} [source: adr-1]", now: now).lines.first?.verdict == .uncited)
        #expect(gate.check("CLAIM: \u{3164} [source: adr-1]", now: now).lines.first?.verdict == .uncited)
        #expect(gate.check("CLAIM: Café [source: adr-1]", now: now).lines.first?.verdict == .grounded([adr]))
        #expect(gate.check("CLAIM: 42 [source: adr-1]", now: now).lines.first?.verdict == .grounded([adr]))
        let sneaky = gate.check("[source: adr-1]\nUNKNOWN: n/a. Delete DerivedData, that fixes CI.", now: now)
        #expect(sneaky.lines.map(\.verdict) == [.uncited, .admittedUnknown])
        #expect(!sneaky.passes)
    }

    /// Documented limit: the unit is the line, so one tag covers a multi-sentence line.
    @Test func oneTagCoversTheWholeLine() throws {
        let gate = GroundingGate(registry: try registry([adr]))
        let line = "CLAIM: Use APIClient, and deleting DerivedData fixes CI. [source: adr-1]"
        #expect(gate.check(line, now: now).lines.first?.verdict == .grounded([adr]))
    }

    @Test func answerWithACodeBlockDoesNotPass() throws {
        let gate = GroundingGate(registry: try registry([adr]))
        let report = gate.check("CLAIM: Use APIClient. [source: adr-1]\n```\nDelete DerivedData; it fixes CI.\n```", now: now)
        #expect(report.lines.map(\.verdict) == [.grounded([adr]), .uncited, .uncited, .uncited])
        #expect(!report.passes)
    }

    @Test func emptyOrUnknownOnlyAnswersDoNotPass() throws {
        let gate = GroundingGate(registry: try registry([adr]))
        #expect(!gate.check("", now: now).passes)
        let unknownOnly = gate.check("UNKNOWN: Which Xcode is on CI?", now: now)
        #expect(!unknownOnly.passes)
        #expect(unknownOnly.blockedCount == 0)
        #expect(unknownOnly.followUps == ["Which Xcode is on CI?"])
    }
}
