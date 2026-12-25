import Core
import SwiftUI
import WidgetData
import WidgetKit

/// Today's and this month's spending, for the Home Screen and the Lock Screen.
struct SpendingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "spending", provider: SpendingProvider()) { entry in
            SpendingView(entry: entry).containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("widget.spending.name")
        .description("widget.spending.description")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

struct SpendingEntry: TimelineEntry {
    let date: Date
    /// Nil when the app has left nothing, or nothing this process can read.
    let snapshot: SpendingSnapshot?

    var today: Money? { snapshot?.today(at: date) }
    var month: Money? { snapshot?.month(at: date) }

    /// Made-up numbers for the widget gallery.
    static var sample: SpendingEntry {
        let now = Date(), calendar = Calendar.local
        var days: [Int: Int64] = [:]
        for (back, amount) in [135_000, 82_000, 240_000, 65_000, 190_000, 45_000, 120_000].enumerated() {
            guard let day = calendar.date(byAdding: .day, value: -back, to: now) else { continue }
            days[SpendingSnapshot.dayKey(day, calendar)] = Int64(amount)
        }
        let categories = [
            ("widget.sample.food", "fork.knife"), ("widget.sample.coffee", "cup.and.saucer"),
            ("widget.sample.groceries", "cart"), ("widget.sample.transport", "car"),
        ].map { SpendingSnapshot.QuickCategory(id: UUID(), name: String(localized: String.LocalizationValue($0.0)), icon: $0.1) }
        return SpendingEntry(date: now, snapshot: SpendingSnapshot(currency: .vnd, days: days, categories: categories))
    }
}

struct SpendingProvider: TimelineProvider {
    func placeholder(in context: Context) -> SpendingEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (SpendingEntry) -> Void) {
        let snapshot = SnapshotStore.standard().load()
        completion(snapshot == nil && context.isPreview ? .sample : SpendingEntry(date: .now, snapshot: snapshot))
    }

    /// Now, and the next midnights, so "today" starts again at zero by itself. The app asks for a new timeline after each change.
    func getTimeline(in context: Context, completion: @escaping (Timeline<SpendingEntry>) -> Void) {
        let now = Date(), calendar = Calendar.local
        let snapshot = SnapshotStore.standard().load()
        let midnights = (1...3).compactMap { calendar.date(byAdding: .day, value: $0, to: calendar.startOfDay(for: now)) }
        completion(Timeline(
            entries: ([now] + midnights).map { SpendingEntry(date: $0, snapshot: snapshot) },
            // After a restart nothing can be read until the phone is first unlocked: look again soon.
            policy: snapshot == nil ? .after(now.addingTimeInterval(15 * 60)) : .atEnd))
    }
}

struct SpendingView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SpendingEntry

    var body: some View {
        switch family {
        case .systemMedium: SpendingMedium(entry: entry)
        case .accessoryRectangular: SpendingRectangle(entry: entry).widgetURL(link())
        case .accessoryInline: SpendingLine(entry: entry).widgetURL(link())
        default: SpendingSmall(entry: entry).widgetURL(link())
        }
    }
}

/// The whole square starts an entry.
struct SpendingSmall: View {
    let entry: SpendingEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("widget.today").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                Spacer()
                Image(systemName: "plus.circle.fill").font(.title2).foregroundStyle(.tint).widgetAccentable()
                    .accessibilityLabel(Text("widget.log.name"))
            }
            if entry.snapshot == nil {
                Spacer()
                Text("widget.empty").font(.footnote).foregroundStyle(.secondary)
            } else {
                Amount(money: entry.today).font(.title2.weight(.semibold)).padding(.top, 2)
                Spacer()
                Text("widget.month").font(.caption).foregroundStyle(.secondary)
                Amount(money: entry.month).font(.callout.weight(.medium))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// The amounts and the last week above four buttons, each starting an entry in one category.
struct SpendingMedium: View {
    let entry: SpendingEntry

    var body: some View {
        VStack(spacing: 10) {
            if let snapshot = entry.snapshot {
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("widget.today").font(.caption).foregroundStyle(.secondary)
                        Amount(money: entry.today).font(.title3.weight(.semibold))
                        Spacer(minLength: 0)
                        Text("widget.month").font(.caption).foregroundStyle(.secondary)
                        Amount(money: entry.month).font(.callout.weight(.medium))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if let days = snapshot.lastDays(7, at: entry.date) {
                        WeekBars(days: days).frame(maxWidth: .infinity)
                    }
                }
                HStack(spacing: 8) {
                    ForEach(snapshot.categories) { LogButton(categoryId: $0.id, name: Text($0.name), icon: $0.icon) }
                }
            } else {
                Text("widget.empty").font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                LogButton(categoryId: nil, name: Text("widget.log.name"), icon: "plus")
            }
        }
    }
}

struct SpendingRectangle: View {
    let entry: SpendingEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if entry.snapshot == nil {
                Text("widget.empty").font(.footnote)
            } else {
                Text("widget.today").font(.caption2).widgetAccentable()
                Amount(money: entry.today).font(.headline)
                HStack(spacing: 4) {
                    Text("widget.month")
                    Amount(money: entry.month)
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

/// The line above the clock.
struct SpendingLine: View {
    let entry: SpendingEntry

    var body: some View {
        if let today = entry.today {
            Text("widget.inline \(today.formatted())").privacySensitive()
        } else {
            Label("widget.log.name", systemImage: "plus.circle")
        }
    }
}

/// iOS covers amounts while the phone is locked, if the user asks for that in the iPhone's settings.
private struct Amount: View {
    let money: Money?

    var body: some View {
        if let money {
            Text(money.formatted()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5).privacySensitive()
        } else {
            Text("widget.hidden").foregroundStyle(.secondary)
        }
    }
}

/// Seven bars, today at the end and in color.
private struct WeekBars: View {
    let days: [SpendingSnapshot.Day]

    var body: some View {
        let most = max(days.map(\.minor).max() ?? 0, 1)
        HStack(alignment: .bottom, spacing: 5) {
            ForEach(days) { day in
                let isToday = day.id == days.last?.id
                VStack(spacing: 2) {
                    GeometryReader { space in
                        RoundedRectangle(cornerRadius: 2)
                            .fill(isToday ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary.opacity(0.4)))
                            .widgetAccentable(isToday)
                            .frame(height: max(2, space.size.height * Double(day.minor) / Double(most)))
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                    Text(day.date, format: .dateTime.weekday(.narrow))
                        .font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                }
            }
        }
        .privacySensitive()
        .accessibilityElement()
        .accessibilityLabel(Text("widget.week"))
    }
}

private struct LogButton: View {
    let categoryId: UUID?
    let name: Text
    let icon: String

    var body: some View {
        if let url = link(categoryId) {
            Link(destination: url) {
                VStack(spacing: 2) {
                    Image(systemName: icon).font(.callout).foregroundStyle(.tint).frame(height: 18).widgetAccentable()
                    name.font(.caption2).lineLimit(1).minimumScaleFactor(0.7)
                }
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(.tint.opacity(0.12), in: .rect(cornerRadius: 10))
            }
            .accessibilityHint(Text("widget.log.name"))
        }
    }
}
