import Foundation

enum AucklandCollectionDateParser {
    struct Page: Decodable, Equatable {
        let body: [BodyItem]
        let footer: [FooterItem]
    }

    struct BodyItem: Decodable, Equatable {
        let iconClasses: String
        let dateText: String?
    }

    struct FooterItem: Decodable, Equatable {
        let iconClasses: String
        let paragraphText: String
    }

    struct Proposal {
        let zone: CollectionZone
        let assumedFrequencyBins: [BinType]
    }

    private static let binsByIcon: [String: BinType] = [
        "rubbish": .rubbish,
        "recycle": .recycling,
        "food-waste": .foodScraps
    ]

    static func proposal(from page: Page, now: Date) -> Proposal? {
        guard now.timeIntervalSince1970.isFinite else { return nil }
        var calendar = ScheduleEngine.collectionCalendar
        calendar.locale = Locale(identifier: "en_NZ")
        let today = calendar.startOfDay(for: now)
        guard let latest = calendar.date(byAdding: .day, value: 21, to: today) else { return nil }
        var datesByBin: [BinType: Set<Date>] = [:]
        var paragraphsByBin: [BinType: [String]] = [:]
        for item in page.body {
            guard let bin = binType(for: item.iconClasses), let text = item.dateText,
                  let date = collectionDate(text, within: today...latest, calendar: calendar) else { continue }
            datesByBin[bin, default: []].insert(date)
        }
        for item in page.footer {
            guard let bin = binType(for: item.iconClasses) else { continue }
            paragraphsByBin[bin, default: []].append(item.paragraphText)
        }

        var schedules: [CollectionSchedule] = []
        var assumedFrequencyBins: [BinType] = []
        for bin in BinType.allCases {
            guard let dates = datesByBin[bin], dates.count == 1, let nextDate = dates.first else { continue }
            let footer = FooterDetails(paragraphsByBin[bin, default: []], calendar: calendar)
            guard !footer.outOfService else { continue }
            let frequency = footer.frequency ?? (bin == .recycling ? .fortnightly : .weekly)
            guard let anchor = regularAnchor(for: nextDate, weekday: footer.weekday,
                                             interval: frequency.intervalDays, today: today, calendar: calendar) else { continue }
            schedules.append(CollectionSchedule(id: bin.rawValue, binType: bin, frequency: frequency,
                                                anchorDate: anchor))
            if footer.frequency == nil { assumedFrequencyBins.append(bin) }
        }

        let zone = DataService.shared.manualZone(schedules: schedules)
        return zone.isValid ? Proposal(zone: zone, assumedFrequencyBins: assumedFrequencyBins) : nil
    }

    private static func binType(for iconClasses: String) -> BinType? {
        let classes = iconClasses.split(whereSeparator: \.isWhitespace)
        let bins = Set(classes.compactMap { binsByIcon[String($0)] })
        return classes.contains("acpl-icon") && bins.count == 1 ? bins.first : nil
    }

    private static func collectionDate(_ text: String, within window: ClosedRange<Date>, calendar: Calendar) -> Date? {
        let words = text.lowercased().replacingOccurrences(of: ",", with: " ").split(whereSeparator: \.isWhitespace)
        guard words.count == 3,
              let weekday = calendar.weekdaySymbols.firstIndex(where: { $0.lowercased() == words[0] }),
              let day = Int(words[1]), (1...31).contains(day),
              let month = calendar.monthSymbols.firstIndex(where: { $0.lowercased() == words[2] }) else { return nil }

        let today = window.lowerBound
        let monthNumber = month + 1
        var year = calendar.component(.year, from: today)
        // A January date can roll into next year when viewed in December.
        if calendar.component(.month, from: today) == 12 && monthNumber == 1 {
            year += 1
        }
        guard let date = calendar.date(from: DateComponents(year: year, month: monthNumber, day: day)),
              window.contains(date),
              calendar.component(.month, from: date) == monthNumber,
              calendar.component(.day, from: date) == day,
              calendar.component(.weekday, from: date) == weekday + 1 else { return nil }
        return date
    }

    private static func regularAnchor(for nextDate: Date, weekday: Int?, interval: Int, today: Date,
                                      calendar: Calendar) -> Date? {
        guard let weekday else { return nextDate }
        let forward = (weekday - calendar.component(.weekday, from: nextDate) + 7) % 7
        let nearest = forward > 3 ? forward - 7 : forward
        guard let regular = calendar.date(byAdding: .day, value: nearest, to: nextDate) else { return nil }
        // Stepping by the bin's interval preserves the fortnight if the regular day has passed.
        return regular >= today ? regular : calendar.date(byAdding: .day, value: interval, to: regular)
    }

    private struct FooterDetails {
        let frequency: Frequency?
        let weekday: Int?
        let outOfService: Bool

        init(_ paragraphs: [String], calendar: Calendar) {
            let normalized = paragraphs.map { $0.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ") }
            outOfService = normalized.contains {
                ($0.contains("out of ") && $0.contains("service area")) ||
                    $0.contains("will not receive collection service")
            }
            let words = Set(normalized.flatMap { paragraph in
                paragraph.split(whereSeparator: { !$0.isLetter }).prefix(while: { $0 != "except" })
            })
            let frequencies = Frequency.allCases.filter { words.contains(Substring($0.rawValue)) }
            frequency = frequencies.count == 1 ? frequencies.first : nil
            let weekdays = calendar.weekdaySymbols.indices.filter {
                words.contains(Substring(calendar.weekdaySymbols[$0].lowercased()))
            }
            weekday = weekdays.count == 1 ? weekdays.first.map { $0 + 1 } : nil
        }
    }
}
