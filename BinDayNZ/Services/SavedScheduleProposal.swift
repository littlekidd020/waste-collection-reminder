import Foundation

/// Reconstructs a draft from saved Auckland setup data for the user to check.
enum SavedScheduleProposal {
    static func zone(for profile: UserProfile, now: Date) -> CollectionZone? {
        let council = CouncilDirectory.auckland
        guard profile.councilId == council.id, now.timeIntervalSince1970.isFinite else { return nil }

        let dataService = DataService.shared
        let legacy: [LegacySchedule]
        if let json = profile.manualSchedulesJSON {
            let data = Data(json.utf8)
            let decoder = JSONDecoder()
            if let schedules = try? decoder.decode([CollectionSchedule].self, from: data) {
                let zone = dataService.manualZone(schedules: schedules)
                return zone.isValid ? zone : nil
            }
            guard let schedules = try? decoder.decode([LegacySchedule].self, from: data) else { return nil }
            legacy = schedules
        } else {
            guard let zoneID = profile.zoneId else { return nil }
            let parts = zoneID.split(separator: "-", omittingEmptySubsequences: false)
            guard parts.count == 4, parts[0] == "akl", parts[1] == "dynamic",
                  parts[2].count == 1, let weekday = Int(parts[2]), (1...7).contains(weekday),
                  let parity = WeekPattern(rawValue: String(parts[3])) else { return nil }

            let templateBins: [BinType] = [.rubbish, .recycling, .foodScraps]
            legacy = templateBins.filter { council.services.contains($0) }.map { bin in
                LegacySchedule(id: bin.rawValue, binType: bin,
                               frequency: bin == .recycling ? .fortnightly : .weekly,
                               dayOfWeek: weekday, weekPattern: bin == .recycling ? parity : nil)
            }
        }

        let calendar = ScheduleEngine.collectionCalendar
        let today = calendar.startOfDay(for: now)
        // Monday of week 1 in 2026 fixes the old odd/even phase across later year boundaries.
        let cycleStart = calendar.date(from: DateComponents(year: 2025, month: 12, day: 29))!
        guard let elapsed = calendar.dateComponents([.day], from: cycleStart, to: today).day else { return nil }

        var schedules: [CollectionSchedule] = []
        for item in legacy {
            guard council.services.contains(item.binType), item.binType != .inorganic,
                  (1...7).contains(item.dayOfWeek),
                  item.frequency == .weekly || item.weekPattern != nil else { return nil }
            let interval = item.frequency.intervalDays
            let phase = item.dayOfWeek - 1 + (item.weekPattern == .even ? 7 : 0)
            let daysUntilCollection = ((phase - elapsed) % interval + interval) % interval
            guard let anchor = calendar.date(byAdding: .day, value: daysUntilCollection, to: today) else { return nil }
            schedules.append(CollectionSchedule(id: item.id, binType: item.binType,
                                                frequency: item.frequency, anchorDate: anchor))
        }

        let zone = dataService.manualZone(schedules: schedules)
        return zone.isValid ? zone : nil
    }

    private enum WeekPattern: String, Decodable {
        case odd, even
    }

    private struct LegacySchedule: Decodable {
        let id: String
        let binType: BinType
        let frequency: Frequency
        let dayOfWeek: Int
        let weekPattern: WeekPattern?
    }
}
