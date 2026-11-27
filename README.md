# GroundTruth: make your coding agent show its sources

A small Swift package and iOS demo app for one rule: **every claim in an agent's answer must cite a source in the team's registry, or say `UNKNOWN`.** Anything else is treated as unverified.

Article: [Apple Shut Its Support Forum. Make Your Coding Agent Show Its Sources.](https://medium.com/@er.rajatlakhina/apple-shut-its-support-forum-make-your-coding-agent-show-its-sources-48e6558d508e)

![The demo app's Gate report screen on the iOS Simulator: answer blocked, 1 grounded, 4 blocked, 1 unknown, with a verdict under each of the first five lines of the sample answer. The sixth line is cut off at the bottom, with its verdict below the fold.](Demo/Screenshots/report.png)

![The same screen scrolled down: all six lines with their verdicts, ending with the UNKNOWN question about the CI Mac's Xcode version, and the "Write these down" follow-up list containing that question.](Demo/Screenshots/followups.png)

## What it does

You keep a registry of sources in the repo (`docs/ground-truth.json`): the team's ADRs, runbooks and notes, each with an owner and a last-reviewed date, plus Apple docs pinned to an SDK version. You ask the agent to answer in this format:

```text
CLAIM: Network calls go through APIClient. [source: adr-0004]
UNKNOWN: Which Xcode version is on the new CI Mac?
```

`GroundingGate` then checks every line:

| Line | Verdict | Blocks? |
|---|---|---|
| Cites a registered, current source | `grounded` | No |
| `UNKNOWN: …` | `admittedUnknown` (listed as a follow-up) | No |
| No `[source: …]` tag (with or without the `CLAIM:` prefix), or a tag with no claim text (no visible letters or digits) before it | `uncited` | Yes |
| Cites an id that isn't in the registry | `unregisteredSource` | Yes |
| Cites a team doc past its review window, never reviewed, or with a future review date | `notCurrent` | Yes |
| Cites Apple docs for another SDK, or with no SDK pinned | `notCurrent` | Yes |

A report `passes` only if no line blocks and at least one claim is grounded. With several citations on a line, they are checked one at a time, in order, and the first failure is the verdict.

Apple-docs rule (`sdkMatch` in the registry): `sameMajor` (default) means the same major version as the project and not newer, so 27.0 docs count for a 27.2 project but 26.4 and 27.3 docs don't. `exact` means only the project's major.minor counts.

```swift
import GroundTruth

let registry = try SourceRegistry.decode(from: Data(contentsOf: registryURL))
let report = GroundingGate(registry: registry).check(agentAnswer, now: Date())

for line in report.lines where line.verdict.blocks {
    print("line \(line.statement.line): \(line.verdict.explanation)")
}
print(report.followUps) // questions to answer once and write down
```

## The prompt

Put something like this in CLAUDE.md, AGENTS.md or your agent's system prompt. It isn't specific to Claude or to Swift:

```text
Answer only with CLAIM: and UNKNOWN: lines, one claim per line.
No headings, introduction or summary.
Write each fact about Apple APIs, our build or our codebase as:
CLAIM: <the fact> [source: <id from docs/ground-truth.json>]
If no source in that file supports it, write:
UNKNOWN: <the question you would need answered>
Don't guess. Use Apple docs for the SDK named in docs/ground-truth.json.
```

## Run the demo

1. Clone this repo and open `Demo.xcodeproj`.
2. Pick an iPhone simulator and Build & Run. Verified with Xcode 27.2; it needs Xcode 16 or later for the Swift 6 tools. The demo app targets iOS 17.

No other setup. The **Gate report** tab (scroll down for the follow-up list) checks a sample answer; the **Registry** tab shows each source and whether it is current. Both use a fixed date (2026-11-27) so the screenshots are repeatable.

![The Registry tab: project SDK 27.2, sameMajor rule, 180-day review window, and four sources, two current and two not current.](Demo/Screenshots/registry.png)

The sample registry and answer were written for this demo to hit each verdict once. They don't come from a real team or a real agent session.

Library only: `swift build` and `swift test` (macOS 13+ / iOS 16+, Swift 6 tools).

## Use it on your codebase

1. Add the package. In a `Package.swift`:

   ```swift
   .package(url: "https://github.com/rajatslakhina/agent-ground-truth-article-demo.git", from: "1.0.0"),
   // and in your test target's dependencies:
   .product(name: "GroundTruth", package: "agent-ground-truth-article-demo"),
   ```

   In an Xcode app project, add the same URL under File > Add Package Dependencies and link `GroundTruth` to a test target.
2. Copy `docs/ground-truth.json` and replace the entries with five or ten docs your team trusts. Give each team doc an owner and a `lastReviewed` date; give each Apple doc an `sdk`.
3. Add the prompt above.
4. Run the gate on the agent's final answer. The library takes a string and returns a report; there is no command-line tool. The simplest wiring is a test that reads two paths from environment variables: the agent's answer, and a copy of the registry taken from your reviewed base branch, so an agent can't make its own claim pass by editing the registry in the same run:

   ```swift
   import Foundation
   import Testing
   import GroundTruth

   private let environment = ProcessInfo.processInfo.environment
   // Unset: the test is skipped, so ordinary test runs aren't affected.
   // Set but pointing at a missing file: the test fails rather than silently passing.
   private let answerPath = environment["AGENT_ANSWER"]

   @Test(.enabled(if: answerPath != nil))
   func agentAnswerIsGrounded() throws {
       let answerPath = try #require(answerPath)
       let registryPath = try #require(environment["GROUND_TRUTH_REGISTRY"],
                                       "Point GROUND_TRUTH_REGISTRY at a registry copy from the base branch")
       let registry = try SourceRegistry.decode(from: Data(contentsOf: URL(fileURLWithPath: registryPath)))
       let answer = try String(contentsOfFile: answerPath, encoding: .utf8)
       let report = GroundingGate(registry: registry).check(answer, now: Date())
       for line in report.lines where line.verdict.blocks {
           Issue.record("line \(line.statement.line): \(line.verdict.explanation)")
       }
       #expect(report.passes)
   }
   ```

   Whatever step captures the agent's final answer (your agent tool's end-of-task hook, or a pipeline step that saves the PR description) writes it to a file and runs:

   ```sh
   git fetch --depth=1 origin main
   REGISTRY="$(mktemp)"
   git show origin/main:docs/ground-truth.json > "$REGISTRY"
   AGENT_ANSWER="$PWD/agent-answer.md" GROUND_TRUTH_REGISTRY="$REGISTRY" \
     swift test --filter agentAnswerIsGrounded 2>&1 | tee gate.log
   # `swift test --filter` exits 0 when no test matches, so require the pass line itself.
   grep -q 'Test agentAnswerIsGrounded() passed' gate.log
   ```

   That protects the registry, not the check itself: the test, `Package.swift` and the hook script still come from the working tree (see "What it does not guarantee").

   In an Xcode app project, run the test target with `xcodebuild test` instead, passing the two variables as `TEST_RUNNER_AGENT_ANSWER` and `TEST_RUNNER_GROUND_TRUTH_REGISTRY` environment variables (xcodebuild strips the `TEST_RUNNER_` prefix before the tests see them). As with `swift test`, a skipped or missing test doesn't fail the run, so tee the output to a log and fail the step unless the log shows `agentAnswerIsGrounded()` passed. This route is not verified in this repo, which has no app test target; only the `swift test` route is.

   The Swift snippet was compiled and run against this version of the library in a scratch copy of the package: skipped with `AGENT_ANSWER` unset, failing on the sample answer, failing when `AGENT_ANSWER` points at a missing file, and passing on a one-line grounded answer. The shell snippet was also run verbatim in that copy, against a local stand-in for `origin`: it exits 0 for a grounded answer, and non-zero for the sample answer and when the test has been renamed. The commands and results are in `docs/verification.txt`. `answerFileOnDiskIsChecked` in this repo's tests uses the same file-reading idea on `docs/sample-agent-answer.md`.
5. When the agent writes `UNKNOWN:`, answer the question once and add the answer to a doc in the registry.

## What it does not guarantee

- **It checks citations, not meaning.** A claim that cites a real, current source that doesn't support it still passes. A person still opens the cited doc.
- **The unit is the line.** Tags at the end of a line cover everything on it, so a multi-sentence line, or a one-paragraph answer ending in one valid tag, passes. That's why the prompt asks for one claim per line.
- **It trusts the code that runs it.** The test, `Package.swift` and the hook script come from the working tree. An agent that can edit them in the same run can disable the check, and `swift test --filter` with no matching test doesn't fail. Run the check from base-branch copies (for example a separate CI job that checks out the base branch and takes only the answer file from the change), and fail the step unless the output shows `agentAnswerIsGrounded` actually ran and passed.
- **It trusts the registry file it is given.** If the agent can write `docs/ground-truth.json` in the same run, it can register its own source or bump a review date. Load the registry from the reviewed base branch, as in the wiring above, or fail the run when the registry changed in the same diff.
- **It can't tell a relevant citation from a plausible one.** Keeping the registry short makes a mismatch (the networking ADR cited for a release-branch claim) easy for a reviewer to spot.
- **It doesn't fetch or verify `location`.** A registered link can rot; the review date is the only freshness signal for team docs.
- **It checks a written answer, not actions.** It does not stop an agent from editing code based on an unverified belief.
- **The review window is measured in 24-hour periods** from the `lastReviewed` date, read as UTC midnight. A review date up to one day after the check is accepted, so a team ahead of UTC can enter its local "today"; anything later is treated as a typo and blocks.
- **`UNKNOWN:` lines aren't checked as claims.** An agent could hide a claim in one; they are surfaced as follow-ups for a person to read, not trusted.

## Questions you might have

**Isn't this just RAG?** Retrieval gives the agent better material to answer from. This checks the answer afterwards, against a list your team controls. Use both.

**Xcode already lets agents search Apple's documentation. Why do I need this?** Apple's [Xcode 26.3 announcement](https://www.apple.com/ca/newsroom/2026/02/xcode-26-point-3-unlocks-the-power-of-agentic-coding/) lists searching documentation among the things agents in Xcode can do. That helps an agent find Apple docs. It doesn't make the agent say which doc it used, and it doesn't cover your team's own decisions or whether they've gone stale.

**Why `sameMajor` rather than `exact` by default?** Re-pinning every Apple doc on every point release creates churn that teams stop doing. If your app depends on behaviour that changes in point releases, set `"sdkMatch": "exact"`.

**Can the agent dodge it by writing plain prose?** No. A line without the `CLAIM:` prefix is still checked as a claim, and headings count too. A `[source: …]` tag with no claim text (no visible letters or digits) in front of it is uncited. The ways it can still slip a claim through are listed under "What it does not guarantee".

**Won't this block every normal agent answer?** Yes, unless the agent sticks to the prompt's `CLAIM:`/`UNKNOWN:`-only format. A heading or a "Here's what I found" lead-in counts as an uncited claim, and so does every line of a code block, fence lines included. Keep code in the diff, where the compiler and tests check it. That strictness is deliberate: the gate is for answers you're about to act on, not for chat.

**What does it cost?** A JSON file, a review date per doc and a few lines of prompt. The ongoing cost is writing down answers when the agent says `UNKNOWN`.

**Can I generate the registry file from code?** Use `registry.encoded()`, which writes dates as `"yyyy-MM-dd"` like `decode(from:)` expects. A plain `JSONEncoder` writes dates as numbers.

**Why are ids case-insensitive?** Agents are inconsistent about case (`ADR-0004` vs `adr-0004`). Ids are trimmed and lowercased when the registry is built and when a citation is read; two ids that differ only by case are rejected as duplicates.

## Verification status

See [docs/verification.txt](docs/verification.txt) for the exact commands and results for this version: a clean `swift build -Xswiftc -warnings-as-errors`, `swift test` (35 tests), and a build, install, launch and screenshot of the demo app on an iOS Simulator via `Scripts/simulator-screenshots.sh`. CI runs the same steps on GitHub Actions: the [first run](https://github.com/rajatslakhina/agent-ground-truth-article-demo/actions/runs/45986190614) passed both jobs (library build and 35 tests, and the demo built, launched and screenshotted on an iOS Simulator) with Xcode 26.3 on macos-15.

## Sources

- MacRumors, ['Apple Support Community' Permanently Closing on November 20](https://www.macrumors.com/2026/11/10/apple-support-community-closing-november-20/) (10 Nov 2026)
- MacRumors, [Tomorrow Marks the End of a 28-Year Era at Apple](https://www.macrumors.com/2026/11/19/tomorrow-marks-end-of-28-year-era-at-apple/) (19 Nov 2026)
- MacRumors, [RIP, Apple Support Community](https://www.macrumors.com/2026/11/21/rip-apple-support-community/) (21 Nov 2026)
- Michael Tsai, [Apple Closing Community Support Forum](https://mjtsai.com/blog/2026/11/11/apple-closing-community-support-forum/) (11 Nov 2026)
- Apple Newsroom, [Xcode 26.3 unlocks the power of agentic coding](https://www.apple.com/ca/newsroom/2026/02/xcode-26-point-3-unlocks-the-power-of-agentic-coding/) (Feb 2026)

## License

MIT. See [LICENSE](LICENSE).
