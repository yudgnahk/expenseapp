import Core
import Foundation
import Persistence

/// Exporting the entries to a CSV file and bringing them back.
extension AppModel {
    /// Nil when the file could not be made.
    func exportCSV(separator: CSVText.Separator) async -> (data: Data, count: Int)? {
        do {
            return try await store.exportCSV(separator: separator, categoryName: Self.name)
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    func importCSV(_ data: Data, isPreview: Bool) async throws -> CSVImportReport {
        let report = try await store.importCSV(data, isPreview: isPreview, categoryName: Self.name)
        if !isPreview {
            categories = try await store.categories()
            paymentMethods = try await store.paymentMethods()
        }
        return report
    }

    private nonisolated static let name: @Sendable (CategoryRecord) -> String = { categoryName(key: $0.systemKey, custom: $0.name) }
}
