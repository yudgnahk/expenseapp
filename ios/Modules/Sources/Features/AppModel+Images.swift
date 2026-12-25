import AutoLog
import Foundation
import ImageReading
import Observation

/// Hands what the screenshot shortcut found to the screens. The shortcut runs in the app's own process, so memory is
/// enough, and nothing read from an image is written down before the user picks it.
@MainActor
@Observable
public final class ScanInbox {
    public static let shared = ScanInbox()

    public private(set) var scan: ImageScan?
    @ObservationIgnored private var arrivedAt = Date.distantPast

    public func put(_ scan: ImageScan, now: Date = Date()) {
        arrivedAt = now
        self.scan = scan
    }

    public func clear() { scan = nil }

    /// An older one would only surprise the user who opens the app for something else.
    var hasFreshScan: Bool {
        if scan != nil, Date().timeIntervalSince(arrivedAt) > 600 { clear() }
        return scan != nil
    }
}

extension AppModel {
    enum PhotoReading {
        case found(ImageScan)
        case nothing, oneTimeCode, unreadable
    }

    private var images: ImageLogger { ImageLogger(database: store.database) }

    func readPhoto(_ data: Data) async -> PhotoReading {
        do {
            switch try await TextScanner.read(data, defaultCurrency: primaryCurrency) {
            case .nothing: return .nothing
            case .oneTimeCode: return .oneTimeCode
            case .payments(let payments, let isReceipt): return .found(try await images.compare(payments, isReceipt: isReceipt))
            }
        } catch {
            return .unreadable
        }
    }

    /// False when nothing was saved.
    func log(_ payments: [ImagePayment], isReceipt: Bool) async -> Bool {
        do {
            return try await images.save(payments, isReceipt: isReceipt) > 0
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }
}
