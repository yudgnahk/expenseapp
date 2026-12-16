#if os(iOS)
import PhotosUI
import SwiftUI

/// Pick up to 5 receipts or transfer screenshots, read them on the device, and check the total.
struct OCRSpikeView: View {
    struct Row: Identifiable {
        var id = UUID()
        var title: String
        var guess: String
        var seconds: Double
        var rows: [String]
    }

    let log: SpikeLog
    @State private var picked: [PhotosPickerItem] = []
    @State private var results: [Row] = []
    @State private var working = false
    @State private var languages = ""

    var body: some View {
        List {
            Section {
                PhotosPicker(selection: $picked, maxSelectionCount: 5, matching: .images) {
                    Text(verbatim: "Pick receipts or transfer screenshots")
                }
                Button { Task { await runSamples() } } label: { Text(verbatim: "Run the 8 built-in samples") }
                if working { ProgressView() }
            } footer: {
                Text(verbatim: "Vision languages on this iPhone: \(languages)")
            }
            ForEach(results) { result in
                Section(result.title) {
                    LabeledContent { Text(verbatim: result.guess) } label: { Text(verbatim: "Amount guessed") }
                    LabeledContent { Text(verbatim: String(format: "%.2f s", result.seconds)) } label: { Text(verbatim: "Time") }
                    DisclosureGroup { Text(verbatim: result.rows.joined(separator: "\n")).font(.caption.monospaced()) } label: {
                        Text(verbatim: "Recognized text (\(result.rows.count) rows)")
                    }
                }
            }
        }
        .navigationTitle(Text(verbatim: "OCR"))
        .onAppear { languages = ReceiptOCR.supportedLanguages().joined(separator: ", ") }
        .onChange(of: picked) { _, items in Task { await run(items) } }
    }

    private func run(_ items: [PhotosPickerItem]) async {
        working = true
        defer { working = false }
        for (i, item) in items.enumerated() {
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let image = ReceiptOCR.cgImage(from: data) else { continue }
            await read(image, title: "Photo \(i + 1)", expected: nil)
        }
    }

    private func runSamples() async {
        working = true
        defer { working = false }
        for sample in SyntheticReceipt.samples {
            guard let image = sample.render() else { continue }
            await read(image, title: "Sample \(sample.id)", expected: "\(sample.expected.minor) \(sample.expected.currency.code)")
        }
    }

    private func read(_ image: CGImage, title: String, expected: String?) async {
        do {
            let result = try await ReceiptOCR.recognize(image)
            let guess = ReceiptAmountGuesser.guess(rows: result.rows)
            let text = guess.map { "\($0.money.minor) \($0.money.currency.code) (\($0.reason))" } ?? "none"
            results.insert(Row(title: title, guess: text, seconds: result.seconds, rows: result.rows), at: 0)
            var fields = ["source": title, "guess": text, "seconds": String(format: "%.2f", result.seconds),
                          "rows": result.rows.joined(separator: " | ")]
            if let expected { fields["expected"] = expected }
            try? log.append(SpikeEvent(spike: "ocr", fields: fields))
        } catch {
            results.insert(Row(title: title, guess: "error: \(error)", seconds: 0, rows: []), at: 0)
        }
    }
}
#endif
