import Foundation

/// A constructed example used by the demo app and the tests. The registry and the
/// answer were written for this demo to exercise each verdict once; they are not
/// taken from a real team or a real agent session.
public enum Samples {
    /// The fixed "now" the demo checks against, so screenshots and tests are repeatable.
    public static let referenceDate = GroundTruthDates.day("2026-11-27") ?? Date(timeIntervalSince1970: 0)

    /// The same registry as `docs/ground-truth.json` in this repo.
    public static let registryJSON = """
    {
      "projectSDK": "27.2",
      "sdkMatch": "sameMajor",
      "reviewWindowDays": 180,
      "sources": [
        { "id": "adr-0004", "kind": "decisionRecord",
          "title": "All networking goes through APIClient",
          "location": "docs/adr/0004-api-client.md",
          "owner": "platform-team", "lastReviewed": "2026-09-14" },
        { "id": "runbook-release", "kind": "runbook",
          "title": "Cutting a release build",
          "location": "docs/runbooks/release.md",
          "owner": "release-captain", "lastReviewed": "2026-03-02" },
        { "id": "apple-navigationstack-26", "kind": "appleDocs",
          "title": "NavigationStack (iOS 26 SDK)",
          "location": "https://developer.apple.com/documentation/swiftui/navigationstack",
          "sdk": "26.4" },
        { "id": "apple-xcode-27-2-notes", "kind": "appleDocs",
          "title": "Xcode 27.2 release notes",
          "location": "https://developer.apple.com/documentation/xcode-release-notes",
          "sdk": "27.2" }
      ]
    }
    """

    /// An answer in the format the prompt asks for, to the question
    /// "Why does the release build fail on the new CI Mac, and how do I fix it?"
    public static let answer = """
    - CLAIM: Network calls in the failing target must go through APIClient, not URLSession directly. [source: adr-0004]
    - CLAIM: Release builds are cut from a release/* branch after the Tuesday freeze. [source: runbook-release]
    - CLAIM: NavigationStack restores its path the same way it did last year. [source: apple-navigationstack-26]
    - CLAIM: Resetting the keychain fixes this, per an old Support Community thread. [source: discussions-thread-8841]
    - The usual fix is to delete DerivedData and rebuild.
    - UNKNOWN: Which Xcode version the new CI Mac has installed.
    """

    public static func registry() throws -> SourceRegistry {
        try SourceRegistry.decode(from: Data(registryJSON.utf8))
    }
}
