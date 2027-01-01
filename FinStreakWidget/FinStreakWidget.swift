import AppIntents
import SwiftUI
import WidgetKit

struct FinStreakWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

struct FinStreakWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> FinStreakWidgetEntry {
        FinStreakWidgetEntry(date: Date(), snapshot: .empty)
    }

    func getSnapshot(in context: Context, completion: @escaping (FinStreakWidgetEntry) -> Void) {
        completion(FinStreakWidgetEntry(date: Date(), snapshot: WidgetSnapshotStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FinStreakWidgetEntry>) -> Void) {
        let entry = FinStreakWidgetEntry(date: Date(), snapshot: WidgetSnapshotStore.load())
        completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(15 * 60))))
    }
}

struct FinStreakWidgetView: View {
    var entry: FinStreakWidgetEntry

    var body: some View {
        let currency = HomeCurrency(rawValue: entry.snapshot.currencyCode) ?? .usd
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading) {
                    Text("Today")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(CurrencyFormatting.string(for: entry.snapshot.todaySpend, currency: currency))
                        .font(.title2.bold())
                }
                Spacer()
                Link(destination: URL(string: "finstreak://scan")!) {
                    Image(systemName: "doc.viewfinder")
                }
            }
            ForEach(entry.snapshot.habits) { habit in
                HStack {
                    Text(habit.name)
                        .font(.caption)
                    Spacer()
                    if habit.checkedIn {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Button(intent: CheckInHabitIntent(habitID: habit.id.uuidString)) {
                            Text("Check in")
                                .font(.caption.bold())
                        }
                    }
                }
            }
            ProgressView(value: entry.snapshot.goalProgress)
        }
        .padding()
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

struct FinStreakHomeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "FinStreakHomeWidget", provider: FinStreakWidgetProvider()) { entry in
            FinStreakWidgetView(entry: entry)
        }
        .configurationDisplayName("Fin Streak")
        .description("Today's spend and one-tap habit check-in.")
        .supportedFamilies([.systemMedium])
    }
}

@main
struct FinStreakWidgetBundle: WidgetBundle {
    var body: some Widget {
        FinStreakHomeWidget()
    }
}
