import SwiftUI

/// A bin's name with its lid sphere, for lists and sheets. Shared by several screens.
struct CollectionBinRow: View {
    let bin: BinType
    var sphere: CGFloat = 14
    /// A second line under the name, such as the frequency and next collection.
    var detail: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            LidSphere(bin: bin, size: sphere)
                .alignmentGuide(.firstTextBaseline) { d in d[VerticalAlignment.center] + sphere * 0.42 }
            if let detail {
                VStack(alignment: .leading, spacing: 2) {
                    name
                    Text(detail)
                        .kerbFont(15, relativeTo: .subheadline)
                        .foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            } else {
                name
            }
        }
        // The sphere is hidden from accessibility, so the text alone names the row. An explicit
        // label here made Toggle read the name twice ("Food Scraps, Food Scraps").
    }

    private var name: some View {
        Text(bin.displayName)
            .foregroundStyle(Palette.ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Each bin's frequency and next collection, for the rows under a schedule being set up:
    /// "Fortnightly · Friday 11 December".
    static func details(for zone: CollectionZone, now: Date = Date()) -> [BinType: String] {
        // Four collections per bin reach past every bin's next date, even fortnightly ones.
        let upcoming = ScheduleEngine().upcomingCollections(for: zone, from: now, count: zone.schedules.count * 4)
        var details: [BinType: String] = [:]
        for schedule in zone.schedules {
            let frequency = schedule.frequency == .weekly ? L("Weekly") : L("Fortnightly")
            details[schedule.binType] = upcoming.first { $0.binType == schedule.binType }
                .map { L("%@ · %@", frequency, collectionDateLabel($0.date)) } ?? frequency
        }
        return details
    }
}
