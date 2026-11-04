//
//  AdminDateRange.swift
//  Bakeri Admin
//
//  One date-range model + picker shared by the Command Centre and Analytics,
//  so every time-based number on those pages follows the same selection.
//

import SwiftUI

enum AdminDateRange: Hashable {
    case sevenDay, thirtyDay, ninetyDay, yearToDate, oneYear, allTime, custom

    static let presets: [AdminDateRange] = [.sevenDay, .thirtyDay, .ninetyDay, .yearToDate, .oneYear, .allTime, .custom]

    var shortLabel: String {
        switch self {
        case .sevenDay:   return "7D"
        case .thirtyDay:  return "30D"
        case .ninetyDay:  return "90D"
        case .yearToDate: return "YTD"
        case .oneYear:    return "1Y"
        case .allTime:    return "All"
        case .custom:     return "Custom"
        }
    }

    /// Phrase used in card subtitles ("+12 in the last 30 days").
    var phrase: String {
        switch self {
        case .sevenDay:   return "last 7 days"
        case .thirtyDay:  return "last 30 days"
        case .ninetyDay:  return "last 90 days"
        case .yearToDate: return "this year"
        case .oneYear:    return "last 12 months"
        case .allTime:    return "all time"
        case .custom:     return "selected range"
        }
    }

    /// Half-open window [start, end) in whole local days. `start == nil` means unbounded (all time).
    func bounds(customStart: Date, customEnd: Date, now: Date = Date()) -> (start: Date?, end: Date) {
        let cal      = Calendar.current
        let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now))!
        func daysBack(_ n: Int) -> Date { cal.date(byAdding: .day, value: -n, to: tomorrow)! }
        switch self {
        case .sevenDay:   return (daysBack(7), tomorrow)
        case .thirtyDay:  return (daysBack(30), tomorrow)
        case .ninetyDay:  return (daysBack(90), tomorrow)
        case .yearToDate: return (cal.date(from: cal.dateComponents([.year], from: now)), tomorrow)
        case .oneYear:    return (daysBack(365), tomorrow)
        case .allTime:    return (nil, tomorrow)
        case .custom:
            let s = cal.startOfDay(for: min(customStart, customEnd))
            let e = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: max(customStart, customEnd)))!
            return (s, e)
        }
    }

    /// The equally long window immediately before `bounds` — for trend arrows. Nil for all time.
    func previousBounds(customStart: Date, customEnd: Date, now: Date = Date()) -> (start: Date, end: Date)? {
        let b = bounds(customStart: customStart, customEnd: customEnd, now: now)
        guard let start = b.start else { return nil }
        let length = b.end.timeIntervalSince(start)
        return (start.addingTimeInterval(-length), start)
    }
}

extension Array where Element == DailyMetric {
    /// Metrics whose day falls inside [start, end). For all time, leading empty days
    /// (before the first order or sign-up) are trimmed so charts don't start with years of zeros.
    func within(_ start: Date?, _ end: Date) -> [DailyMetric] {
        let cal = Calendar.current
        let inRange = filter { (m: DailyMetric) -> Bool in
            let d = cal.startOfDay(for: m.date)
            if let start, d < start { return false }
            return d < end
        }
        guard start == nil else { return inRange }
        return Array(inRange.drop { $0.orders == 0 && $0.newUsers == 0 && $0.gtv == 0 })
    }
}

/// Segmented range picker, plus From/To pickers when Custom is selected.
struct AdminRangePicker: View {
    @Binding var range: AdminDateRange
    @Binding var customStart: Date
    @Binding var customEnd: Date

    var body: some View {
        VStack(alignment: .trailing, spacing: 10) {
            Picker("Range", selection: $range) {
                ForEach(AdminDateRange.presets, id: \.self) { r in
                    Text(r.shortLabel).tag(r)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 430)

            if range == .custom {
                HStack(spacing: 10) {
                    DatePicker("From", selection: $customStart, in: ...customEnd, displayedComponents: .date)
                        .labelsHidden()
                    Text("–").foregroundStyle(DS.textTertiary)
                    DatePicker("To", selection: $customEnd, in: customStart...Date(), displayedComponents: .date)
                        .labelsHidden()
                }
            }
        }
    }
}
