import AppIntents
import SwiftUI
import WidgetData
import WidgetKit

@main
struct ExpenseWidgets: WidgetBundle {
    var body: some Widget {
        SpendingWidget()
        LogWidget()
        LogControl()
    }
}

/// A "+" for the Lock Screen. It needs nothing from the app, so it works even where the app can't share its data.
struct LogWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "log", provider: NoDataProvider()) { _ in
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "plus").font(.title.weight(.semibold))
            }
            .accessibilityElement()
            .accessibilityLabel(Text("widget.log.name"))
            .widgetURL(link())
            .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("widget.log.name")
        .description("widget.log.description")
        .supportedFamilies([.accessoryCircular])
    }
}

/// The same button for Control Center, and for the two round corners of the Lock Screen.
struct LogControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "log.control") {
            ControlWidgetButton(action: OpenLogIntent()) {
                Label("widget.log.name", systemImage: "plus.circle.fill")
            }
        }
        .displayName("widget.log.name")
        .description("widget.log.description")
    }
}

private struct NoDataProvider: TimelineProvider {
    struct Entry: TimelineEntry { let date: Date }

    func placeholder(in context: Context) -> Entry { Entry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(Entry(date: .now)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        completion(Timeline(entries: [Entry(date: .now)], policy: .never))
    }
}

/// Where a tap goes. Nil, which just opens the app, only if the build has no address of its own.
func link(_ categoryId: UUID? = nil) -> URL? {
    (Bundle.main.object(forInfoDictionaryKey: "AppURLScheme") as? String).flatMap { LogLink(categoryId: categoryId).url(scheme: $0) }
}
