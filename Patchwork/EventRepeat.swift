// SPDX-License-Identifier: MPL-2.0

import SwiftUI

// Repeating events (web ADR 2026-12-04, `web/src/lib/repeat.js`).
//
// A series is a rule and a template, and its dates are ordinary events: no
// list, count or feed knows one exists. The server owns the rule and is the
// authority on what it accepts. This file turns a start date into the
// choices that start allows, a stored rule into a sentence, and the form's
// answers into the rule to send — the web's functions, ported as values so
// `EventMarksTests` can hold them to the web's own cases.

/// The rule as the server stores it and as the form sends it.
struct RepeatRule: Codable, Hashable {
    /// `weekly`, `monthly_date` or `monthly_weekday`.
    var freq: String
    var interval: Int? = nil
    /// `mo` … `su`, for a weekly rule.
    var weekdays: [String]? = nil
    /// 1 to 4, or -1 for the last, for `monthly_weekday`.
    var ordinal: Int? = nil
    /// The last local date, `yyyy-MM-dd`; absent for "until somebody ends it".
    var until: String? = nil
    /// The server's own note of the day of the month. Read, never sent.
    var monthDay: Int? = nil
}

/// How often, as a list row carries it, and never which day: the row's own
/// date already shows that.
struct EventRepeats: Decodable, Hashable {
    let freq: String?
    let interval: Int?
    /// "Repeats weekly", or nothing for a word this client does not know.
    var label: String? {
        let n = max(interval ?? 1, 1)
        switch freq {
        case "weekly": return n == 1 ? "Repeats weekly" : "Repeats every \(n) weeks"
        case "monthly": return n == 1 ? "Repeats monthly" : "Repeats every \(n) months"
        default: return nil
        }
    }
}

enum EventRepeat {
    static let weekOrder = ["mo", "tu", "we", "th", "fr", "sa", "su"]
    private static let byWeekday = ["su", "mo", "tu", "we", "th", "fr", "sa"]
    static let dayNames = ["mo": "Monday", "tu": "Tuesday", "we": "Wednesday", "th": "Thursday",
                           "fr": "Friday", "sa": "Saturday", "su": "Sunday"]
    static let dayShort = ["mo": "Mon", "tu": "Tue", "we": "Wed", "th": "Thu", "fr": "Fri", "sa": "Sat", "su": "Sun"]
    private static let ordinalWords = [1: "first", 2: "second", 3: "third", 4: "fourth", -1: "last"]

    static func ordinal(_ n: Int) -> String {
        if (11...13).contains(n % 100) { return "\(n)th" }
        return "\(n)" + ([1: "st", 2: "nd", 3: "rd"][n % 10] ?? "th")
    }

    static func calendar(_ zone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }

    /// What a start says about its own date, on the event's clock: a Tuesday
    /// there is a Tuesday whatever the organizer's phone thinks.
    struct Parts: Equatable {
        let day: Int
        let weekday: String
        /// Which one of its weekday it is in the month, 1 to 5.
        let nth: Int
        let isLast: Bool
        init(_ start: Date, zone: TimeZone) {
            let calendar = EventRepeat.calendar(zone)
            day = calendar.component(.day, from: start)
            weekday = EventRepeat.byWeekday[calendar.component(.weekday, from: start) - 1]
            nth = (day - 1) / 7 + 1
            isLast = day + 7 > (calendar.range(of: .day, in: .month, for: start)?.count ?? 31)
        }
    }

    enum Choice: String, Identifiable, Hashable {
        case none, weekly, monthlyDate, monthlyWeekday, monthlyLast
        var id: String { rawValue }
        var monthly: Bool { self == .monthlyDate || self == .monthlyWeekday || self == .monthlyLast }
    }

    /// The choices a start date allows. A fifth Tuesday is only ever "the
    /// last Tuesday": there is no fifth one most months.
    static func choices(_ parts: Parts) -> [(choice: Choice, label: String)] {
        let day = dayNames[parts.weekday] ?? ""
        var list: [(choice: Choice, label: String)] = [
            (.none, "Does not repeat"), (.weekly, "Weekly"),
            (.monthlyDate, "Monthly on the \(ordinal(parts.day))"),
        ]
        if parts.nth <= 4 { list.append((.monthlyWeekday, "Monthly on the \(ordinalWords[parts.nth]!) \(day)")) }
        if parts.isLast { list.append((.monthlyLast, "Monthly on the last \(day)")) }
        return list
    }

    /// Where a choice lands once the start has moved under it: a start moved
    /// off the last Tuesday can no longer be "the last Tuesday", and falls
    /// back to the other reading by weekday rather than stay on a choice the
    /// menu no longer shows.
    static func settled(_ choice: Choice, for parts: Parts) -> Choice {
        let offered = choices(parts).map(\.choice)
        if offered.contains(choice) { return choice }
        return offered.first { $0 == .monthlyWeekday || $0 == .monthlyLast } ?? .none
    }

    static func intervals(_ choice: Choice) -> [Int] { choice == .weekly ? [1, 2, 3, 4] : [1, 2, 3, 4, 6, 12] }
    static func intervalLabel(_ n: Int, _ choice: Choice) -> String {
        choice == .weekly ? (n == 1 ? "Week" : "\(n) weeks") : (n == 1 ? "Month" : "\(n) months")
    }

    /// "Repeats every week on Tuesday", for the event's page. `start` is the
    /// date being looked at, which shares its weekday with every other date
    /// of a monthly-by-weekday series.
    static func sentence(_ rule: RepeatRule, start: Date?, zone: TimeZone) -> String {
        let n = max(rule.interval ?? 1, 1)
        var text: String
        if rule.freq == "weekly" {
            let days = rule.weekdays ?? []
            let every = n == 1 ? "every week" : "every \(n) weeks"
            if days.count == 7 { text = n == 1 ? "Repeats every day" : "Repeats \(every) every day" }
            else { text = "Repeats \(every) on \(joined(days))" }
        } else {
            let every = n == 1 ? "every month" : "every \(n) months"
            if rule.freq == "monthly_date" {
                if let day = rule.monthDay, day > 0 {
                    text = "Repeats \(every) on the \(ordinal(day))" + (day > 28 ? ", or the last day of a shorter month" : "")
                } else {
                    text = "Repeats \(every)"
                }
            } else {
                let day = start.flatMap { dayNames[Parts($0, zone: zone).weekday] } ?? "same weekday"
                text = "Repeats \(every) on the \(rule.ordinal.flatMap { ordinalWords[$0] } ?? "same") \(day)"
            }
        }
        if let until = rule.until, let last = date(until, zone: zone) {
            let formatter = DateFormatter()
            formatter.timeZone = zone
            formatter.dateStyle = .long
            formatter.timeStyle = .none
            text += ", until \(formatter.string(from: last))"
        }
        return text
    }
    private static func joined(_ days: [String]) -> String {
        let names = days.compactMap { dayNames[$0] }
        if names.count <= 2 { return names.joined(separator: " and ") }
        return names.dropLast().joined(separator: ", ") + " and " + names.last!
    }

    /// A local date as the series keys it, `yyyy-MM-dd`, and back.
    static func key(_ date: Date, zone: TimeZone) -> String {
        let parts = calendar(zone).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
    static func date(_ key: String, zone: TimeZone) -> Date? {
        let numbers = key.split(separator: "-").compactMap { Int($0) }
        guard numbers.count == 3 else { return nil }
        return calendar(zone).date(from: DateComponents(year: numbers[0], month: numbers[1], day: numbers[2]))
    }
}

/// The form's answers about repeating, held apart from the rule until the act.
struct RepeatDraft: Equatable {
    var choice = EventRepeat.Choice.none
    var interval = 1
    var weekdays = Set<String>()
    var hasUntil = false
    var until = Date()

    init() {}
    /// What a stored rule reads back as.
    init(rule: RepeatRule?, zone: TimeZone) {
        guard let rule else { return }
        interval = max(rule.interval ?? 1, 1)
        if let key = rule.until, let date = EventRepeat.date(key, zone: zone) { hasUntil = true; until = date }
        switch rule.freq {
        case "weekly": choice = .weekly; weekdays = Set(rule.weekdays ?? [])
        case "monthly_date": choice = .monthlyDate
        case "monthly_weekday": choice = rule.ordinal == -1 ? .monthlyLast : .monthlyWeekday
        default: break
        }
    }

    /// The rule to send, or nil for an event that does not repeat. The start
    /// date's own weekday is always one of a weekly rule's days.
    func rule(start: Date, zone: TimeZone) -> RepeatRule? {
        let parts = EventRepeat.Parts(start, zone: zone)
        let settled = EventRepeat.settled(choice, for: parts)
        let last = hasUntil ? EventRepeat.key(until, zone: zone) : nil
        switch settled {
        case .none: return nil
        case .weekly:
            let days = weekdays.union([parts.weekday])
            return RepeatRule(freq: "weekly", interval: interval, weekdays: EventRepeat.weekOrder.filter(days.contains), until: last)
        case .monthlyDate: return RepeatRule(freq: "monthly_date", interval: interval, until: last)
        case .monthlyLast: return RepeatRule(freq: "monthly_weekday", interval: interval, ordinal: -1, until: last)
        case .monthlyWeekday:
            return RepeatRule(freq: "monthly_weekday", interval: interval, ordinal: parts.nth <= 4 ? parts.nth : -1, until: last)
        }
    }

    /// What the server would refuse about the rule, in the web form's words.
    func problem(start: Date, zone: TimeZone) -> String? {
        guard choice != .none, hasUntil else { return nil }
        return EventRepeat.key(until, zone: zone) < EventRepeat.key(start, zone: zone)
            ? "The last date cannot be before the first." : nil
    }
}

// MARK: - The series

/// `GET event-series/{id}`: the rule and the template every date is made
/// from. The server hands it only to somebody who may change it.
struct EventSeries: Decodable, Hashable {
    let id: String
    let title: String
    let description: String?
    let location: String?
    let startsAt: String
    let endsAt: String?
    let timezone: String?
    let visibility: String?
    let imageUrl: String?
    let imageAlt: String?
    let eventUrl: String?
    let aiUse: String?
    let imageAi: String?
    let admission: String?
    let `repeat`: RepeatRule?
    /// The first upcoming date, where there is one: what to open next.
    let nextEventId: String?
    var zone: TimeZone { TimeZone(identifier: timezone ?? "") ?? .current }
}

/// How much of a repeating event an edit reaches.
enum SeriesScope: Hashable {
    case all, fromHere
}

/// The body of `PATCH event-series/{id}`, stated in full: a field left out
/// is a field kept, and the form has no other way to empty one. `timezone`
/// is left out on purpose — the form has no zone control.
struct SeriesChanges: Encodable, Equatable {
    var title: String
    var description: String
    var location: String
    var startsAt: String
    /// `""` is the server's "no end".
    var endsAt: String
    var eventUrl: String
    var imageUrl: String
    var imageAlt: String
    var visibility: String
    var admission: String?
    /// Sent only where there is an answer: absent keeps the stored one.
    var aiUse: String?
    var imageAi: String?
    var `repeat`: RepeatRule
    /// The local date a change starts from; absent for every date.
    var from: String?

    private enum CodingKeys: String, CodingKey {
        case title, description, location, startsAt, endsAt, eventUrl, imageUrl, imageAlt, visibility
        case admission, aiUse, imageAi, `repeat`, from
    }
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(title, forKey: .title)
        try container.encode(description, forKey: .description)
        try container.encode(location, forKey: .location)
        try container.encode(startsAt, forKey: .startsAt)
        try container.encode(endsAt, forKey: .endsAt)
        try container.encode(eventUrl, forKey: .eventUrl)
        try container.encode(imageUrl, forKey: .imageUrl)
        try container.encode(imageAlt, forKey: .imageAlt)
        try container.encode(visibility, forKey: .visibility)
        // Always a key: unticking the box is the only way to take it back.
        if let admission { try container.encode(admission, forKey: .admission) } else { try container.encodeNil(forKey: .admission) }
        try container.encodeIfPresent(aiUse, forKey: .aiUse)
        try container.encodeIfPresent(imageAi, forKey: .imageAi)
        try container.encode(`repeat`, forKey: .repeat)
        try container.encodeIfPresent(from, forKey: .from)
    }
}

extension PatchworkAPI {
    func eventSeries(id: String) async throws -> EventSeries { try await get("event-series/\(id)") }
    func updateEventSeries(id: String, _ changes: SeriesChanges) async throws -> EventSeries {
        try await patch("event-series/\(id)", body: changes)
    }
    /// Ends a series: what already happened stays, and the answer counts the
    /// upcoming dates taken off the calendar.
    func endEventSeries(id: String) async throws -> SeriesEnded {
        try await delete("event-series/\(id)", body: NoBody())
    }
}

struct SeriesEnded: Decodable {
    let removed: Int?
    /// The web's toast.
    var line: String {
        let n = removed ?? 0
        return n == 1 ? "Stopped repeating. 1 upcoming date was removed." : "Stopped repeating. \(n) upcoming dates were removed."
    }
}

// MARK: - The form's fields

/// "Repeats", in the web form's words: the choice a start allows, then how
/// often, on which days, and the last date.
struct RepeatFields: View {
    @Binding var draft: RepeatDraft
    let start: Date
    let zone: TimeZone
    /// Editing a series: "Does not repeat" is not offered, because ending
    /// one is its own act on the event's page.
    var mustRepeat = false

    private var parts: EventRepeat.Parts { EventRepeat.Parts(start, zone: zone) }
    private var choices: [(choice: EventRepeat.Choice, label: String)] {
        EventRepeat.choices(parts).filter { !(mustRepeat && $0.choice == .none) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            row("Repeats") {
                Picker("Repeats", selection: $draft.choice) {
                    ForEach(choices, id: \.choice) { Text($0.label).tag($0.choice) }
                }
                .accessibilityIdentifier("eventRepeats")
            }
            if draft.choice != .none {
                row("Every") {
                    Picker("Every", selection: $draft.interval) {
                        ForEach(intervals, id: \.self) { Text(EventRepeat.intervalLabel($0, draft.choice)).tag($0) }
                    }
                    .accessibilityIdentifier("eventRepeatEvery")
                }
                if draft.choice == .weekly { days }
                Toggle(isOn: $draft.hasUntil.animation()) { Text("Set a last date").font(Font.pw.body) }
                    .tint(Color.pwAccent)
                    .fieldStyle()
                    .accessibilityIdentifier("eventRepeatHasUntil")
                if draft.hasUntil {
                    DatePicker("Last date", selection: $draft.until, in: start..., displayedComponents: .date)
                        .font(Font.pw.body)
                        .fieldStyle()
                        .accessibilityIdentifier("eventRepeatUntil")
                }
                Text("Each date is added to the calendar as its own event, about three months ahead, and more are added as time passes."
                     + (draft.hasUntil ? "" : " It keeps going until you end it."))
                    .font(Font.pw.caption).foregroundStyle(Color.pwTextMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onChange(of: start) { _, _ in draft.choice = EventRepeat.settled(draft.choice, for: parts) }
        .onChange(of: draft.choice) { _, now in
            if !EventRepeat.intervals(now).contains(draft.interval) { draft.interval = 1 }
        }
        .onChange(of: draft.hasUntil) { _, on in
            // A last date offered on the first is a series of one.
            if on && draft.until < start { draft.until = EventRepeat.calendar(zone).date(byAdding: .month, value: 3, to: start) ?? start }
        }
    }

    /// An interval stored elsewhere that the menu does not list stays in it,
    /// so opening the form never changes what the rule says.
    private var intervals: [Int] {
        let offered = EventRepeat.intervals(draft.choice)
        return offered.contains(draft.interval) ? offered : (offered + [draft.interval]).sorted()
    }

    private func row<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack {
            Text(title).font(Font.pw.body).foregroundStyle(Color.pwText)
            Spacer(minLength: 12)
            content().labelsHidden().tint(Color.pwText)
        }
        .fieldStyle()
    }

    /// The day the event starts on is always one of its days, so that one is
    /// stated rather than offered.
    private var days: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("On").font(Font.pw.subheadlineMedium).foregroundStyle(Color.pwText)
            FlowLayout(spacing: 6) {
                ForEach(EventRepeat.weekOrder, id: \.self) { day in
                    let own = day == parts.weekday, on = own || draft.weekdays.contains(day)
                    Button {
                        if draft.weekdays.contains(day) { draft.weekdays.remove(day) } else { draft.weekdays.insert(day) }
                    } label: {
                        Text(EventRepeat.dayShort[day] ?? day)
                            .font(on ? Font.pw.subheadlineSemibold : Font.pw.subheadline)
                            .foregroundStyle(on ? Color.pwOnAccent : Color.pwText)
                            .padding(.horizontal, 12).frame(minHeight: 40)
                            .background(on ? Color.pwAccent : Color.pwSurface, in: Capsule())
                            .overlay(Capsule().strokeBorder(on ? Color.clear : Color.pwBorder))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .allowsHitTesting(!own)
                    .accessibilityLabel(EventRepeat.dayNames[day] ?? day)
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityHint(own ? "The day this event starts on" : "")
                    .accessibilityIdentifier("repeatDay-\(day)")
                }
            }
        }
    }
}
