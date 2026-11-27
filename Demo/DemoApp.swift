import SwiftUI
import GroundTruth

@main
struct DemoApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}

enum Screen: String, CaseIterable, Identifiable {
    case report, registry
    var id: String { rawValue }
    var title: String { self == .report ? "Gate report" : "Registry" }
}

struct RootView: View {
    // `-screen registry` on launch opens the registry screen (used for screenshots).
    @State private var screen = Screen(rawValue: UserDefaults.standard.string(forKey: "screen") ?? "") ?? .report
    private let loaded: Result<SourceRegistry, Error> = Result { try Samples.registry() }

    var body: some View {
        NavigationStack {
            Group {
                switch loaded {
                case .success(let registry):
                    if screen == .report {
                        ReportView(registry: registry)
                    } else {
                        RegistryView(registry: registry)
                    }
                case .failure(let error):
                    Text("Registry failed to load: \(String(describing: error))")
                        .padding()
                }
            }
            .navigationTitle("Ground truth")
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("Screen", selection: $screen) {
                        ForEach(Screen.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 240)
                }
            }
        }
    }
}

struct ReportView: View {
    let registry: SourceRegistry

    var body: some View {
        let report = GroundingGate(registry: registry).check(Samples.answer, now: Samples.referenceDate)
        ScrollViewReader { proxy in
            List {
                Section {
                    HStack {
                        Image(systemName: report.passes ? "checkmark.seal.fill" : "xmark.octagon.fill")
                            .foregroundStyle(report.passes ? .green : .red)
                            .font(.title)
                        VStack(alignment: .leading) {
                            Text(report.passes ? "Answer passes" : "Answer blocked").font(.headline)
                            Text("\(report.groundedCount) grounded · \(report.blockedCount) blocked · \(report.unknownCount) unknown")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                } footer: {
                    Text("Constructed sample answer, checked as of \(GroundTruthDates.dayString(Samples.referenceDate)) against the registry tab. The gate checks citations, not meaning.")
                }
                Section("Agent answer, line by line") {
                    ForEach(report.lines, id: \.statement.line) { line in
                        LineRow(line: line)
                    }
                }
                if !report.followUps.isEmpty {
                    Section("Write these down") {
                        ForEach(report.followUps, id: \.self) { Text($0) }
                    }
                    .id("followups")
                }
            }
            .onAppear {
                // `-scroll followups` on launch scrolls to the follow-up list (used for screenshots).
                if UserDefaults.standard.string(forKey: "scroll") == "followups" {
                    proxy.scrollTo("followups", anchor: .bottom)
                }
            }
        }
    }
}

struct LineRow: View {
    let line: CheckedStatement

    private var symbol: (String, Color) {
        switch line.verdict {
        case .grounded: return ("checkmark.circle.fill", .green)
        case .admittedUnknown: return ("questionmark.circle.fill", .blue)
        case .notCurrent: return ("clock.badge.exclamationmark.fill", .orange)
        case .uncited, .unregisteredSource: return ("xmark.circle.fill", .red)
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol.0).foregroundStyle(symbol.1)
            VStack(alignment: .leading, spacing: 4) {
                Text(line.statement.text).font(.subheadline)
                Text(line.verdict.explanation).font(.caption).foregroundStyle(symbol.1)
            }
        }
        .padding(.vertical, 2)
    }
}

struct RegistryView: View {
    let registry: SourceRegistry

    var body: some View {
        let gate = GroundingGate(registry: registry)
        List {
            Section {
                Text("Project SDK \(registry.projectSDK.description) · Apple docs must match: \(registry.sdkMatch.rawValue) · team docs reviewed every \(registry.reviewWindowDays) days")
                    .font(.subheadline)
            }
            Section("Sources an answer may cite") {
                ForEach(registry.sources) { source in
                    let stale = gate.staleReason(for: source, now: Samples.referenceDate)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(source.id).font(.subheadline.monospaced().bold())
                        Text(source.title).font(.subheadline)
                        Text(stale.map { "Not current: \($0.explanation)" } ?? "Current")
                            .font(.caption)
                            .foregroundStyle(stale == nil ? .green : .orange)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }
}
