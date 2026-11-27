// Prints today's calendar events and open reminders as JSON.
import EventKit
import Foundation

let store = EKEventStore()
let sem = DispatchSemaphore(value: 0)
var calOK = false, remOK = false
store.requestFullAccessToEvents { ok, _ in calOK = ok; sem.signal() }
sem.wait()
store.requestFullAccessToReminders { ok, _ in remOK = ok; sem.signal() }
sem.wait()

let now = Date()
let cal = Calendar.current
let days = max(1, Int(CommandLine.arguments.dropFirst().first ?? "1") ?? 1)   // `agenda 14` → next 14 days
let endOfDay = cal.date(byAdding: .day, value: days, to: cal.startOfDay(for: now))!
let iso = ISO8601DateFormatter()
var out: [String: Any] = ["calendarAccess": calOK, "remindersAccess": remOK]

// calendars.json {"exclude": ["calendar name", ...]} hides calendars from Jarvis
let cfgPath = NSHomeDirectory() + "/jarvis/calendars.json"
let excluded = Set(((FileManager.default.contents(atPath: cfgPath)
  .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] })?["exclude"] as? [String]) ?? [])
if calOK {
  let cals = store.calendars(for: .event).filter { !excluded.contains($0.title) }
  let pred = store.predicateForEvents(withStart: cal.startOfDay(for: now), end: endOfDay, calendars: cals)
  out["events"] = store.events(matching: pred).map {
    ["id": $0.eventIdentifier ?? "", "title": $0.title ?? "Untitled", "allDay": $0.isAllDay,
     "calendar": $0.calendar?.title ?? "",
     "google": ($0.calendar?.source?.sourceType == .calDAV && ($0.calendar?.source?.title ?? "") != "iCloud"),
     "start": iso.string(from: $0.startDate), "end": iso.string(from: $0.endDate)]
  }
}
if remOK {
  let pred = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: days > 1 ? nil : endOfDay, calendars: nil)
  var items: [[String: Any]] = []
  store.fetchReminders(matching: pred) { rs in
    items = (rs ?? []).map { r in
      var d: [String: Any] = ["title": r.title ?? "Untitled"]
      if let due = r.dueDateComponents?.date { d["due"] = iso.string(from: due) }
      return d
    }
    sem.signal()
  }
  sem.wait()
  out["reminders"] = items
}
out["calendars"] = store.calendars(for: .event).map { "\($0.source.title): \($0.title)" }
out["reminderLists"] = store.calendars(for: .reminder).map { "\($0.source.title): \($0.title)" }
let data = try! JSONSerialization.data(withJSONObject: out, options: [.prettyPrinted])
print(String(data: data, encoding: .utf8)!)
