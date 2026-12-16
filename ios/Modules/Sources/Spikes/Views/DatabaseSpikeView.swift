#if os(iOS)
import Core
import Persistence
import SwiftUI

/// Runs the spike 6 stress test on the iPhone itself, on a scratch database.
struct DatabaseSpikeView: View {
    let log: SpikeLog
    @State private var result = ""
    @State private var working = false

    var body: some View {
        List {
            Section {
                Button { Task { await run() } } label: { Text(verbatim: "Two connections, 2 x 300 writes") }
                    .disabled(working)
                if working { ProgressView() }
                if !result.isEmpty { Text(verbatim: result) }
            } footer: {
                Text(verbatim: "Uses a scratch database in the temporary folder, not your data.")
            }
        }
        .navigationTitle(Text(verbatim: "Shared database"))
    }

    private func run() async {
        working = true
        defer { working = false }
        let dir = FileManager.default.temporaryDirectory.appending(path: "db-spike-\(UUID().uuidString)")
        let started = Date()
        do {
            let first = try AppDatabase.openShared(directory: dir)
            let second = try AppDatabase.openShared(directory: dir)
            try await withThrowingTaskGroup(of: Void.self) { group in
                for db in [first, second] {
                    let store = TransactionStore(database: db)
                    group.addTask {
                        for i in 0..<300 {
                            try await store.add([TransactionRecord(money: Money(minor: Int64(1_000 + i), currency: .vnd))])
                        }
                    }
                }
                try await group.waitForAll()
            }
            let count = try await TransactionStore(database: first).recent(limit: 1_000).count
            result = "\(count) of 600 rows saved in \(String(format: "%.2f", Date().timeIntervalSince(started))) s"
        } catch {
            result = "failed: \(error)"
        }
        try? log.append(SpikeEvent(spike: "database", fields: ["result": result]))
        try? FileManager.default.removeItem(at: dir)
    }
}
#endif
