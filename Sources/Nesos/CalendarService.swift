import EventKit
import SwiftUI
import AppKit

struct EventItem: Identifiable, Equatable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let color: Color

    func whenText(now: Date) -> String {
        let cal = Calendar.current
        let hm: (Date) -> String = { $0.formatted(.dateTime.hour().minute()) }
        if isAllDay {
            if start <= now || cal.isDateInToday(start) { return "Oggi · tutto il giorno" }
            if cal.isDateInTomorrow(start) { return "Domani · tutto il giorno" }
            return start.formatted(.dateTime.weekday(.wide))
        }
        if start <= now { return "In corso · fino alle \(hm(end))" }
        let mins = Int((start.timeIntervalSince(now) / 60).rounded(.up))
        if mins <= 60 { return "Tra \(mins) min" }
        if cal.isDateInToday(start) { return "Oggi, \(hm(start))" }
        if cal.isDateInTomorrow(start) { return "Domani, \(hm(start))" }
        return start.formatted(.dateTime.weekday(.wide).hour().minute())
    }
}

/// Legge (solo lettura) i calendari configurati in Calendario: iCloud, Google, Exchange...
@MainActor
final class CalendarService: ObservableObject {
    @Published private(set) var authorized = false
    @Published private(set) var upcoming: [EventItem] = []
    @Published private(set) var eventDays: Set<Date> = []
    /// Evento che inizia entro 10 minuti: diventa una "live activity" nel notch.
    @Published private(set) var imminent: EventItem?

    private let store = EKEventStore()
    private var timer: Timer?
    private var observer: NSObjectProtocol?

    init() {
        observer = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: store, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
        let t = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t

        Task {
            let granted = (try? await store.requestFullAccessToEvents()) ?? false
            authorized = granted
            reload()
        }
    }

    func reload() {
        guard authorized else { return }
        let cal = Calendar.current
        let now = Date()
        let today = cal.startOfDay(for: now)
        let weekStart = cal.dateInterval(of: .weekOfYear, for: today)?.start ?? today
        let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart) ?? today
        let horizon = cal.date(byAdding: .day, value: 2, to: today) ?? today

        let pred = store.predicateForEvents(withStart: min(weekStart, today),
                                            end: max(weekEnd, horizon), calendars: nil)
        let events = store.events(matching: pred)

        let days = Set(events.map { cal.startOfDay(for: $0.startDate) })
        if days != eventDays { eventDays = days }

        let list: [EventItem] = events
            .filter { $0.endDate > now && $0.startDate < horizon }
            .sorted { a, b in
                if a.isAllDay != b.isAllDay { return !a.isAllDay } // prima gli eventi con orario
                return a.startDate < b.startDate
            }
            .prefix(2)
            .map { e in
                EventItem(id: e.eventIdentifier ?? "\(e.startDate.timeIntervalSince1970)",
                          title: e.title ?? "Evento",
                          start: e.startDate,
                          end: e.endDate,
                          isAllDay: e.isAllDay,
                          color: Color(nsColor: e.calendar?.color ?? .systemBlue))
            }
        if list != upcoming { upcoming = list }

        let soon = list.first { !$0.isAllDay && $0.start > now && $0.start.timeIntervalSince(now) <= 10 * 60 }
        if soon != imminent { imminent = soon }
    }
}
