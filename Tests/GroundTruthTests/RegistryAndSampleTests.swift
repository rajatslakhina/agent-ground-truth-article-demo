import Foundation
import Testing
@testable import GroundTruth

@Suite("SDKVersion, registry and sample")
struct RegistryAndSampleTests {
    @Test func sdkParsing() {
        #expect(SDKVersion("27") == SDKVersion(major: 27, minor: 0))
        #expect(SDKVersion(" 27.2.1 ") == SDKVersion(major: 27, minor: 2))
        for bad in ["", "27.", ".2", "27.2.1.0", "-1", "27.x", "２７"] {
            #expect(SDKVersion(bad) == nil, "\(bad) should not parse")
        }
        #expect(SDKVersion(major: 26, minor: 9) < SDKVersion(major: 27, minor: 0))
    }

    @Test func duplicateIDsAreRejectedCaseInsensitively() {
        let a = Source(id: "ADR-1", kind: .decisionRecord, title: "", location: "")
        let b = Source(id: " adr-1 ", kind: .runbook, title: "", location: "")
        #expect(throws: SourceRegistry.Error.duplicateID("adr-1")) {
            try SourceRegistry(projectSDK: SDKVersion(major: 27), reviewWindowDays: 30, sources: [a, b])
        }
    }

    @Test func emptyIDAndBadWindowAreRejected() {
        #expect(throws: SourceRegistry.Error.emptyID) {
            try SourceRegistry(projectSDK: SDKVersion(major: 27), reviewWindowDays: 30,
                               sources: [Source(id: "  ", kind: .teamNote, title: "", location: "")])
        }
        #expect(throws: SourceRegistry.Error.invalidReviewWindow(0)) {
            try SourceRegistry(projectSDK: SDKVersion(major: 27), reviewWindowDays: 0, sources: [])
        }
    }

    @Test func jsonRejectsBadDatesVersionsAndDuplicates() {
        let badDate = #"{"projectSDK":"27.2","reviewWindowDays":30,"sources":[{"id":"a","kind":"runbook","title":"","location":"","lastReviewed":"27/11/2026"}]}"#
        let badSDK = #"{"projectSDK":"twenty-seven","reviewWindowDays":30,"sources":[]}"#
        let dup = #"{"projectSDK":"27.2","reviewWindowDays":30,"sources":[{"id":"a","kind":"runbook","title":"","location":""},{"id":"A","kind":"runbook","title":"","location":""}]}"#
        for json in [badDate, badSDK] {
            do {
                _ = try SourceRegistry.decode(from: Data(json.utf8))
                Issue.record("expected a decoding error")
            } catch DecodingError.dataCorrupted {
                // expected: the bad value itself was rejected
            } catch {
                Issue.record("unexpected error \(error)")
            }
        }
        #expect(throws: SourceRegistry.Error.duplicateID("a")) {
            try SourceRegistry.decode(from: Data(dup.utf8))
        }
    }

    @Test func encodedRegistryRoundTrips() throws {
        let sample = try Samples.registry()
        let again = try SourceRegistry.decode(from: try sample.encoded())
        #expect(again.sources == sample.sources)
        #expect(again.projectSDK == sample.projectSDK)
        #expect(again.sdkMatch == sample.sdkMatch)
        #expect(again.reviewWindowDays == sample.reviewWindowDays)
    }

    @Test func missingSdkMatchDefaultsToSameMajor() throws {
        let json = #"{"projectSDK":"27.2","reviewWindowDays":30,"sources":[]}"#
        #expect(try SourceRegistry.decode(from: Data(json.utf8)).sdkMatch == .sameMajor)
    }

    @Test func checkedInRegistryFileMatchesTheSample() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("docs/ground-truth.json")
        let file = try SourceRegistry.decode(from: Data(contentsOf: url))
        let sample = try Samples.registry()
        #expect(file.sources == sample.sources)
        #expect(file.projectSDK == sample.projectSDK)
        #expect(file.reviewWindowDays == sample.reviewWindowDays)
        #expect(file.sdkMatch == sample.sdkMatch)
    }

    /// The CI pattern from the README: read the registry and an agent's answer from disk, check it.
    @Test func answerFileOnDiskIsChecked() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let registry = try SourceRegistry.decode(from: Data(contentsOf: root.appendingPathComponent("docs/ground-truth.json")))
        let answer = try String(contentsOf: root.appendingPathComponent("docs/sample-agent-answer.md"), encoding: .utf8)
        #expect(answer.trimmingCharacters(in: .whitespacesAndNewlines) == Samples.answer)
        let report = GroundingGate(registry: registry).check(answer, now: Samples.referenceDate)
        #expect(report.blockedCount == 4)
        #expect(!report.passes)
    }

    /// The exact sequence the demo app shows and the article describes.
    @Test func sampleAnswerVerdicts() throws {
        let registry = try Samples.registry()
        let report = GroundingGate(registry: registry).check(Samples.answer, now: Samples.referenceDate)
        let adr = try #require(registry.source(id: "adr-0004"))
        let runbook = try #require(registry.source(id: "runbook-release"))
        let nav = try #require(registry.source(id: "apple-navigationstack-26"))
        #expect(report.lines.map(\.verdict) == [
            .grounded([adr]),
            .notCurrent(runbook, .reviewOverdue(lastReviewed: try #require(GroundTruthDates.day("2026-03-02")), windowDays: 180)),
            .notCurrent(nav, .sdkBehindProject(cited: SDKVersion(major: 26, minor: 4), project: SDKVersion(major: 27, minor: 2))),
            .unregisteredSource("discussions-thread-8841"),
            .uncited,
            .admittedUnknown
        ])
        #expect(report.groundedCount == 1)
        #expect(report.blockedCount == 4)
        #expect(report.unknownCount == 1)
        #expect(!report.passes)
        #expect(report.followUps == ["Which Xcode version the new CI Mac has installed."])
        let xcodeNotes = try #require(registry.source(id: "apple-xcode-27-2-notes"))
        #expect(GroundingGate(registry: registry).staleReason(for: xcodeNotes, now: Samples.referenceDate) == nil)
    }
}
