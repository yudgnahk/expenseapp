import Core
import Persistence
import SwiftUI
import UniformTypeIdentifiers

/// Takes the entries out of the app as a CSV file, and brings them back.
struct CSVView: View {
    let model: AppModel
    // Where people write 12,50 their spreadsheet expects semicolons between the columns.
    @State private var separator: CSVText.Separator = Locale.current.decimalSeparator == "," ? .semicolon : .comma
    @State private var file: CSVFile?
    @State private var isExporting = false
    @State private var isPicking = false
    @State private var isWorking = false
    @State private var pending: PendingImport?
    @State private var message: String?

    var body: some View {
        Form {
            if let message { Section { Text(verbatim: message) } }
            Section {
                Picker(selection: $separator) {
                    ForEach(CSVText.Separator.allCases, id: \.self) { Text(l: $0.nameKey).tag($0) }
                } label: {
                    Text(l: "csv.separator")
                }
                Button { Task { await export() } } label: { Text(l: "csv.export") }
                    .fileExporter(isPresented: $isExporting, document: file, contentType: .commaSeparatedText,
                                  defaultFilename: "expenses-" + Self.today) { result in
                        if case .failure(let error) = result { message = error.localizedDescription }
                        file = nil
                    }
            } footer: {
                Text(l: "csv.export.footer")
            }
            Section {
                Button { isPicking = true } label: { Text(l: "csv.import") }
                    .fileImporter(isPresented: $isPicking, allowedContentTypes: [.commaSeparatedText, .tabSeparatedText, .plainText]) {
                        picked($0)
                    }
            } footer: {
                Text(l: "csv.import.footer")
            }
        }
        .disabled(isWorking)
        .overlay { if isWorking { ProgressView() } }
        .navigationTitle(Text(l: "csv.title"))
        .sheet(item: $pending) { pending in
            CSVPreview(report: pending.report) { Task { await load(pending.data) } }
        }
    }

    private static var today: String { Date().formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day()) }

    private func export() async {
        message = nil
        isWorking = true
        defer { isWorking = false }
        guard let made = await model.exportCSV(separator: separator) else {
            message = L("csv.export.failed")
            return
        }
        guard made.count > 0 else {
            message = L("csv.export.empty")
            return
        }
        file = CSVFile(data: made.data)
        isExporting = true
    }

    private func picked(_ result: Result<URL, any Error>) {
        message = nil
        do {
            let url = try result.get()
            // Files outside the app open only between these two calls.
            let isScoped = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            Task { await preview(data) }
        } catch {
            message = error.localizedDescription
        }
    }

    private func preview(_ data: Data) async {
        isWorking = true
        defer { isWorking = false }
        do {
            pending = PendingImport(data: data, report: try await model.importCSV(data, isPreview: true))
        } catch {
            message = explain(error)
        }
    }

    private func load(_ data: Data) async {
        isWorking = true
        defer { isWorking = false }
        do {
            let report = try await model.importCSV(data, isPreview: false)
            message = String(format: L("csv.done"), report.added + report.restored)
        } catch {
            message = explain(error)
        }
    }

    private func explain(_ error: any Error) -> String {
        switch error {
        case CSVText.Failure.notUTF8: L("csv.error.encoding")
        case CSVText.Failure.openQuote(let line): String(format: L("csv.error.quote"), line)
        case CSVImportFailure.missingColumns(let names): String(format: L("csv.error.columns"), names.joined(separator: ", "))
        default: error.localizedDescription
        }
    }
}

private struct PendingImport: Identifiable {
    let id = UUID()
    let data: Data
    let report: CSVImportReport
}

/// What the file would change, before anything changes.
private struct CSVPreview: View {
    let report: CSVImportReport
    let onImport: () -> Void
    @Environment(\.dismiss) private var dismiss

    private var changes: Int { report.added + report.restored }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    row("csv.preview.new", report.added)
                    if report.restored > 0 { row("csv.preview.restored", report.restored) }
                    row("csv.preview.there", report.alreadyThere)
                    if !report.badRows.isEmpty { row("csv.preview.bad", report.badRows.count) }
                } footer: {
                    Text(l: changes == 0 ? "csv.preview.nothing" : "csv.preview.footer")
                }
                if !report.newCategories.isEmpty { names("csv.preview.categories", report.newCategories) }
                if !report.newWallets.isEmpty { names("csv.preview.wallets", report.newWallets) }
                if !report.badRows.isEmpty {
                    Section {
                        ForEach(report.badRows.prefix(50), id: \.line) { bad in
                            LabeledContent { Text(l: bad.problem.nameKey) } label: {
                                Text(verbatim: String(format: L("csv.line"), bad.line))
                            }
                        }
                    } header: {
                        Text(l: "csv.preview.bad")
                    }
                }
            }
            .navigationTitle(Text(l: "csv.preview.title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Text(l: "common.cancel") }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                        onImport()
                    } label: {
                        Text(l: "csv.preview.confirm")
                    }
                    .disabled(changes == 0)
                }
            }
        }
    }

    private func row(_ key: LocalizedStringKey, _ count: Int) -> some View {
        LabeledContent { Text(count, format: .number) } label: { Text(l: key) }
    }

    private func names(_ key: LocalizedStringKey, _ names: [String]) -> some View {
        Section {
            // Two cards can have the same name.
            ForEach(Array(names.enumerated()), id: \.offset) { Text(verbatim: $0.element) }
        } header: {
            Text(l: key)
        }
    }
}

/// Hands the bytes to the system's save dialog, so no copy is left in the app's folders.
struct CSVFile: FileDocument {
    static let readableContentTypes = [UTType.commaSeparatedText]
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

extension CSVText.Separator {
    var nameKey: LocalizedStringKey {
        switch self {
        case .comma: "csv.separator.comma"
        case .semicolon: "csv.separator.semicolon"
        case .tab: "csv.separator.tab"
        }
    }
}

extension EntryCSV.Problem {
    var nameKey: LocalizedStringKey {
        switch self {
        case .date: "csv.problem.date"
        case .type: "csv.problem.type"
        case .amount: "csv.problem.amount"
        case .currency: "csv.problem.currency"
        case .cells: "csv.problem.cells"
        case .repeatedID: "csv.problem.repeatedID"
        }
    }
}
