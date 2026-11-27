// Jarvis desk pet: floating orb that idles quietly and lights up while speaking.
// Also runs jarvis.py every minute (so Calendar/Reminders permission belongs to Jarvis.app).
import AppKit
import SwiftUI
import EventKit

let jarvisDir = NSHomeDirectory() + "/jarvis"

final class HUDState: ObservableObject {
  @Published var speaking = false
  @Published var text = ""
  @Published var mood = "info"
  @Published var started = Date()
  @Published var flipped = false   // reactor on the left, bubble to its right
  @Published var muted = FileManager.default.fileExists(atPath: jarvisDir + "/muted")
  private var lastMod: Date?
  private let path = jarvisDir + "/hud.json"
  private var timer: Timer?

  init() {
    timer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in self?.poll() }
  }

  func toggleMute() {
    let f = jarvisDir + "/muted"
    if muted { try? FileManager.default.removeItem(atPath: f) } else { FileManager.default.createFile(atPath: f, contents: nil) }
    withAnimation { muted.toggle() }
    if muted && speaking { Process.launchedProcess(launchPath: "/usr/bin/pkill", arguments: ["-x", "afplay"]) }
  }

  func poll() {
    guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
          let mod = attrs[.modificationDate] as? Date, mod != lastMod else { return }
    lastMod = mod
    guard let data = FileManager.default.contents(atPath: path),
          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
    let isSpeaking = (obj["state"] as? String) == "speaking"
    if isSpeaking != speaking { Ducker.shared.duck(isSpeaking) }
    withAnimation(.spring(response: 0.45, dampingFraction: 0.72)) {
      if isSpeaking {
        text = obj["text"] as? String ?? ""
        mood = obj["mood"] as? String ?? "info"
        started = Date()
      }
      speaking = isSpeaking
    }
  }
}

func moodColor(_ mood: String) -> Color {   // Tron-style neon cyan family
  switch mood {
  case "alert": return Color(red: 0.85, green: 0.98, blue: 1.0)   // white-hot flare
  case "done":  return Color(red: 0.45, green: 0.95, blue: 1.0)   // electric light blue
  default:      return Color(red: 0.0, green: 0.85, blue: 1.0)    // neon cyan
  }
}

// Holographic HUD reactor: tick ring, segmented arcs, dashed ring, audio spectrum, core.
struct Reactor: View {
  @ObservedObject var s: HUDState
  var body: some View {
    TimelineView(.animation) { tl in
      let t = tl.date.timeIntervalSinceReferenceDate
      let on = s.speaking
      let c = moodColor(s.mood)
      VStack(spacing: 2) {
        Canvas { ctx, size in
          let k = on ? 1.0 : s.muted ? 0.35 : 0.72 + 0.08 * sin(t * 1.3)
          let o = CGPoint(x: size.width / 2, y: size.height / 2)
          // dark glass backdrop so the rings read on light wallpapers too
          ctx.fill(Path(ellipseIn: CGRect(x: o.x - 68, y: o.y - 68, width: 136, height: 136)),
                   with: .radialGradient(Gradient(stops: [.init(color: .black.opacity(0.88), location: 0),
                                                          .init(color: .black.opacity(0.8), location: 0.82),
                                                          .init(color: .black.opacity(0), location: 1)]),
                                         center: o, startRadius: 0, endRadius: 68))
          ctx.addFilter(.shadow(color: c.opacity(0.9 * k), radius: on ? 5 : 3))
          let g = ctx
          func pt(_ a: Double, _ r: Double) -> CGPoint { CGPoint(x: o.x + cos(a) * r, y: o.y + sin(a) * r) }
          func line(_ a: Double, _ r0: Double, _ r1: Double, _ w: CGFloat, _ op: Double) {
            var p = Path(); p.move(to: pt(a, r0)); p.addLine(to: pt(a, r1))
            g.stroke(p, with: .color(c.opacity(op * k)), lineWidth: w)
          }
          func arc(_ r: Double, _ a0: Double, _ a1: Double, _ w: CGFloat, _ op: Double, dash: [CGFloat] = []) {
            var p = Path()
            p.addArc(center: o, radius: r, startAngle: .radians(a0), endAngle: .radians(a1), clockwise: false)
            g.stroke(p, with: .color(c.opacity(op * k)), style: StrokeStyle(lineWidth: w, dash: dash))
          }
          // outer tick ring
          let r1 = t * (on ? 0.45 : 0.06)
          for i in 0..<90 {
            let major = i % 15 == 0, mid = i % 5 == 0
            line(Double(i) / 90 * 2 * .pi + r1, major ? 54 : mid ? 57 : 59, 61, major ? 2 : 1, major ? 1 : mid ? 0.7 : 0.35)
          }
          arc(64, r1 + 0.3, r1 + 1.4, 1, 0.5)
          arc(64, r1 + 3.4, r1 + 3.9, 1, 0.5)
          // counter-rotating segmented arcs
          let r2 = -t * (on ? 1.3 : 0.18)
          for (i, len) in [1.1, 0.35, 0.8, 0.2, 0.6].enumerated() {
            let a0 = r2 + Double(i) * 1.26
            arc(47, a0, a0 + len, 3.5, 0.85)
          }
          // fine dashed ring
          let r3 = t * (on ? 2.0 : 0.3)
          arc(39, r3, r3 + 2 * .pi, 1, 0.6, dash: [2, 3])
          arc(35, -r3 * 0.7, -r3 * 0.7 + 1.0, 1.5, 0.9)
          // spectrum (speaking) or quiet ring (standby)
          if on {
            for i in 0..<60 {
              let a = Double(i) / 60 * 2 * .pi
              let amp = 2 + 9 * abs(sin(t * 8.5 + Double(i) * 0.61) * sin(t * 2.7 + Double(i) * 0.19))
              line(a, 20, 20 + amp, 1.4, 0.95)
            }
            // radar sweep
            var w = Path(); w.move(to: o)
            w.addArc(center: o, radius: 56, startAngle: .radians(r3 * 1.5 - 0.5), endAngle: .radians(r3 * 1.5), clockwise: false)
            w.closeSubpath()
            g.fill(w, with: .color(c.opacity(0.12)))
          } else {
            arc(22, 0, 2 * .pi, 1, 0.6)
          }
          // core
          let cr = on ? 11 + 2.5 * abs(sin(t * 10)) : 9 + 0.8 * sin(t * 1.3)
          let core = Path(ellipseIn: CGRect(x: o.x - cr, y: o.y - cr, width: cr * 2, height: cr * 2))
          g.fill(core, with: .radialGradient(Gradient(colors: [.white.opacity(0.95 * k), c.opacity(0.8 * k), c.opacity(0)]),
                                              center: o, startRadius: 0, endRadius: cr))
          for i in 0..<3 { line(Double(i) * 2 * .pi / 3 + r3, 13, 17, 2, 0.8) }
        }
        .frame(width: 136, height: 136)
        Text(on ? "TRANSMITTING" : s.muted ? "MUTED" : "STANDBY")
          .font(.system(size: 8, weight: .semibold, design: .monospaced)).tracking(3)
          .foregroundColor(c.opacity(on ? 1 : 0.8))
          .shadow(color: c, radius: on ? 4 : 0)
          .padding(.horizontal, 8).padding(.vertical, 3)
          .background(Capsule().fill(Color.black.opacity(0.65)))
      }
    }
  }
}

struct Bubble: View {
  @ObservedObject var s: HUDState
  var body: some View {
    TimelineView(.periodic(from: .now, by: 0.05)) { tl in
      let c = moodColor(s.mood)
      let el = tl.date.timeIntervalSince(s.started)
      let shown = min(s.text.count, Int(el * 15))
      let progress = s.text.isEmpty ? 0 : Double(shown) / Double(s.text.count)
      VStack(alignment: .leading, spacing: 7) {
        HStack(spacing: 6) {
          Circle().fill(c).frame(width: 5, height: 5).opacity(fmod(el, 1) < 0.5 ? 1 : 0.25)
          Text("J.A.R.V.I.S  //  LINK").font(.system(size: 9, weight: .bold, design: .monospaced)).tracking(2)
          Spacer()
          Text(Date(), style: .time).font(.system(size: 9, design: .monospaced))
        }.foregroundColor(c.opacity(0.85))
        Text(String(s.text.prefix(shown)) + (shown < s.text.count ? "▌" : ""))
          .font(.system(size: 13, weight: .regular, design: .monospaced))
          .foregroundColor(Color(red: 0.85, green: 0.97, blue: 1.0))
          .shadow(color: c.opacity(0.6), radius: 3)
          .fixedSize(horizontal: false, vertical: true)
        GeometryReader { geo in
          ZStack(alignment: .leading) {
            Rectangle().fill(c.opacity(0.18))
            Rectangle().fill(c).frame(width: geo.size.width * progress).shadow(color: c, radius: 3)
          }
        }.frame(height: 1.5)
      }
      .padding(12)
      .frame(width: 260, alignment: .leading)
      .background(LinearGradient(colors: [Color(red: 0, green: 0.08, blue: 0.12).opacity(0.85),
                                          Color.black.opacity(0.8)], startPoint: .top, endPoint: .bottom))
      .overlay(Corners().stroke(c, lineWidth: 1.5).shadow(color: c, radius: 4))
      .overlay(Rectangle().stroke(c.opacity(0.22), lineWidth: 1))
    }
  }
}

struct Corners: Shape { // HUD bracket corners
  func path(in r: CGRect) -> Path {
    var p = Path(); let l: CGFloat = 12
    for (x, y, dx, dy) in [(r.minX, r.minY, 1.0, 1.0), (r.maxX, r.minY, -1.0, 1.0),
                           (r.minX, r.maxY, 1.0, -1.0), (r.maxX, r.maxY, -1.0, -1.0)] {
      p.move(to: .init(x: x + dx * l, y: y)); p.addLine(to: .init(x: x, y: y))
      p.addLine(to: .init(x: x, y: y + dy * l))
    }
    return p
  }
}


// ───────── Chat panel ─────────
struct Msg: Identifiable, Codable {
  var id = UUID(); let role: String; let text: String; var at = Date()
  init(role: String, text: String) { self.role = role; self.text = text }
}
let historyFile = jarvisDir + "/chat_history.json"   // what you see on screen (last 300 messages)

final class ChatState: ObservableObject {
  @Published var messages: [Msg] = [] {
    didSet {
      let keep = Array(messages.suffix(300))
      DispatchQueue.global(qos: .utility).async {
        if let d = try? JSONEncoder().encode(keep) { try? d.write(to: URL(fileURLWithPath: historyFile), options: .atomic) }
      }
    }
  }
  init() {
    if let d = FileManager.default.contents(atPath: historyFile), let m = try? JSONDecoder().decode([Msg].self, from: d) {
      messages = m
    }
  }
  @Published var input = ""
  @Published var busy = false

  func send() {
    let q = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !q.isEmpty, !busy else { return }
    input = ""; messages.append(Msg(role: "you", text: q)); busy = true
    let history = messages.suffix(12).map { "\($0.role == "you" ? "User" : "JARVIS"): \($0.text)" }.joined(separator: "\n")
    DispatchQueue.global().async {
      let agenda = runCapture(jarvisDir + "/agenda", ["14"])
      let status = runCapture("/usr/bin/python3", [jarvisDir + "/project_status.py"])
      let mail = runCapture(pythonPath(), [jarvisDir + "/jarvis.py", "--mail"])
      let sys = """
      You are JARVIS, a calm, dry-witted British AI butler living on the user's Mac. Address the user as "sir". \
      Always answer in English (the user may write in Chinese; project notes are often in Chinese — translate), \
      in 1-3 short sentences meant to be spoken aloud: no markdown, no lists, no emoji. \
      You may read files in the project folders below to answer, but never modify anything. \
      To open a project's dashboard for the user, end your reply with the tag [[OPEN:<id>]] (ids: \(loadProjects().map(\.id).joined(separator: ", "))). \
      You CAN create reminders and calendar events — the app executes these tags at the end of your reply (never refuse; \
      if the time is vague, pick a sensible one and say which): \
      [[TASK:{"title":"...","due":"YYYY-MM-DDTHH:MM","list":"optional list name"}]] adds an Apple Reminder (omit "due" for no date; \
      a due time also rings an alert). [[EVENT:{"title":"...","start":"YYYY-MM-DDTHH:MM","end":"YYYY-MM-DDTHH:MM","alert":15,"allDay":false}]] \
      adds a calendar event ("alert" = minutes before, optional). Times are LOCAL time. Confirm briefly in words what you set. \
      [[WATCH:{"label":"...","from":["sender keyword"],"subject":["any of these subject keywords"]}]] makes you announce \
      when a matching email arrives in any account. Current mail watches: \((try? String(contentsOfFile: jarvisDir + "/watch.json", encoding: .utf8)) ?? "none"). \
      Current local time: \(Date().formatted(date: .complete, time: .shortened)).
      The user's calendar events for the next 14 days and all open reminders (JSON, times in ISO-8601 UTC — convert to local time): \(agenda)
      To search ALL email (read or unread, every account), run the Bash command: \
      \(jarvisDir)/mail_search.sh "<keyword>" <days, default 30> — it matches sender or subject (try short keywords like \
      "unimelb" or "Melbourne", and Chinese names too). Add a third argument N to read the body of result #N. \
      Never say you can't check mail: use this tool. \
      \(checklistPath() == nil ? "" : "You CAN edit the user's checklist (a dashboard status.json) with the Bash command \(jarvisDir)/checklist.py — \"list\" shows numbered tasks per group id; \"done <id> <n>\" ticks, \"undo <id> <n>\" unticks, \"add <id> \\\"text\\\"\" adds a task (use \"shared\" for the shared group). Run list first to get the number, then make the change and confirm exactly what you ticked. Never say you can't edit the checklist.") \
      The user's unread email from the Mail app (JSON; "ok": false means Jarvis isn't allowed yet — then tell the user \
      to enable Jarvis → Mail in System Settings › Privacy & Security › Automation): \(mail)
      Current project snapshots:
      \(status)
      """
      var args = ["-p", history + "\nJARVIS:", "--append-system-prompt", sys, "--model", "haiku",
                  "--allowedTools", "Read", "Glob", "Grep", "Bash(\(jarvisDir)/mail_search.sh:*)", "Bash(\(jarvisDir)/checklist.py:*)"]
      for pr in loadProjects() { args += ["--add-dir", pr.dir] }
      var env = ["JARVIS_CHAT": "1"]
      // Long-lived token from `claude setup-token`, saved by the user in ~/jarvis/.claude_token
      if let raw = try? String(contentsOfFile: jarvisDir + "/.claude_token", encoding: .utf8),
         case let tok = raw.filter({ !$0.isWhitespace }), !tok.isEmpty {   // tolerate tokens pasted across wrapped lines
        env["CLAUDE_CODE_OAUTH_TOKEN"] = tok
      }
      var reply = runCapture(claudePath(), args, env: env).trimmingCharacters(in: .whitespacesAndNewlines)
      if reply.isEmpty { reply = "My apologies, sir. I couldn't reach my language core." }
      if reply.contains("Failed to authenticate") || reply.contains("Not logged in") || reply.contains("OAuth") {
        reply = "My apologies, sir. My Claude login has expired. Please run claude setup-token in Terminal and save the token for me."
      }
      // dashboard tags
      var toOpen: [String] = []
      while let r = reply.range(of: #"\[\[OPEN:([a-z]+)\]\]"#, options: .regularExpression) {
        toOpen.append(String(reply[r].dropFirst(7).dropLast(2)))
        reply.removeSubrange(r)
      }
      // reminder / event tags
      var actions: [(String, [String: Any])] = []
      let rx = try! NSRegularExpression(pattern: #"\[\[(TASK|EVENT|WATCH):(\{.*?\})\]\]"#, options: [.dotMatchesLineSeparators])
      for mt in rx.matches(in: reply, range: NSRange(reply.startIndex..., in: reply)).reversed() {
        let kind = String(reply[Range(mt.range(at: 1), in: reply)!])
        let json = String(reply[Range(mt.range(at: 2), in: reply)!])
        if let obj = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any] { actions.insert((kind, obj), at: 0) }
        reply.removeSubrange(Range(mt.range, in: reply)!)
      }
      reply = reply.trimmingCharacters(in: .whitespacesAndNewlines)
      let finalReply = reply
      DispatchQueue.main.async {
        self.busy = false
        self.messages.append(Msg(role: "jarvis", text: finalReply))
        for (kind, obj) in actions {
          let note = runAction(kind, obj)
          self.messages.append(Msg(role: "system", text: note))
        }
        toOpen.forEach(openDashboard)
        say(finalReply)
      }
    }
  }
}

// ───────── Creating reminders / events from chat ─────────
func parseLocal(_ s: String?) -> Date? {
  guard let s else { return nil }
  for fmt in ["yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd"] {
    let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = .current; f.dateFormat = fmt
    if let d = f.date(from: s) { return d }
  }
  return ISO8601DateFormatter().date(from: s)
}

func createReminder(_ o: [String: Any]) -> String {
  let store = taskState.store
  guard let title = o["title"] as? String, !title.isEmpty else { return "✗ Reminder skipped (no title)" }
  let r = EKReminder(eventStore: store)
  r.title = title
  let lists = store.calendars(for: .reminder)
  r.calendar = (o["list"] as? String).flatMap { name in lists.first { $0.title.localizedCaseInsensitiveContains(name) } }
    ?? store.defaultCalendarForNewReminders()
  var when = ""
  if let due = parseLocal(o["due"] as? String) {
    r.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: due)
    r.addAlarm(EKAlarm(absoluteDate: due))
    when = " · " + due.formatted(date: .abbreviated, time: .shortened)
  }
  do { try store.save(r, commit: true); taskState.load(); return "✓ Reminder added: \(title)\(when)" }
  catch { return "✗ Couldn't add reminder: \(error.localizedDescription)" }
}

func createEvent(_ o: [String: Any]) -> String {
  let store = taskState.store
  guard let title = o["title"] as? String, let start = parseLocal(o["start"] as? String) else { return "✗ Event skipped (needs title and start)" }
  if EKEventStore.authorizationStatus(for: .event) != .fullAccess { store.requestFullAccessToEvents { _, _ in } }
  let e = EKEvent(eventStore: store)
  e.title = title
  e.isAllDay = o["allDay"] as? Bool ?? false
  e.startDate = start
  e.endDate = parseLocal(o["end"] as? String) ?? start.addingTimeInterval(e.isAllDay ? 86400 : 3600)
  e.calendar = store.defaultCalendarForNewEvents
  if let m = o["alert"] as? Int { e.addAlarm(EKAlarm(relativeOffset: TimeInterval(-60 * m))) }
  do {
    try store.save(e, span: .thisEvent, commit: true)
    return "✓ Event added: \(title) · \(start.formatted(date: .abbreviated, time: e.isAllDay ? .omitted : .shortened))"
  } catch { return "✗ Couldn't add event: \(error.localizedDescription)" }
}

struct Project: Decodable { let id: String; let name: String; let dir: String; let dashboard: String; let label: String?; let checklist: String? }
func checklistPath() -> String? { loadProjects().compactMap(\.checklist).first }
func loadProjects() -> [Project] {
  guard let d = FileManager.default.contents(atPath: jarvisDir + "/projects.json") else { return [] }
  return (try? JSONDecoder().decode([Project].self, from: d)) ?? []
}
func openDashboard(_ id: String) {
  guard let pr = loadProjects().first(where: { $0.id == id }) else { return }
  // Headless launcher: starts the server in the background (no Terminal window) and opens the page.
  let p = Process()
  p.executableURL = URL(fileURLWithPath: "/bin/zsh")
  p.arguments = ["-c", "exec " + pr.dashboard.replacingOccurrences(of: "&", with: "\\&")]
  try? p.run()
}

func claudePath() -> String {
  for p in [NSHomeDirectory() + "/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
    where FileManager.default.isExecutableFile(atPath: p) { return p }
  return "claude"
}

func runCapture(_ exe: String, _ args: [String], env: [String: String] = [:]) -> String {
  let p = Process(); let pipe = Pipe()
  p.executableURL = URL(fileURLWithPath: exe); p.arguments = args
  var e = ProcessInfo.processInfo.environment
  e["PATH"] = NSHomeDirectory() + "/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
  env.forEach { e[$0] = $1 }
  p.environment = e
  p.currentDirectoryURL = URL(fileURLWithPath: jarvisDir)
  p.standardOutput = pipe; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
  do { try p.run() } catch { return "" }
  let data = pipe.fileHandleForReading.readDataToEndOfFile()
  p.waitUntilExit()
  return String(data: data, encoding: .utf8) ?? ""
}

func say(_ text: String) {
  let p = Process()
  p.executableURL = URL(fileURLWithPath: jarvisDir + "/speak.sh"); p.arguments = [text]
  try? p.run()
}

let voices: [(id: String, name: String, note: String)] = [
  ("bm_george", "George", "calm, classic"), ("bm_lewis", "Lewis", "deeper"),
  ("bm_daniel", "Daniel", "younger, lighter"), ("bm_fable", "Fable", "storyteller"),
]
let voiceFile = jarvisDir + "/voice.txt"
func currentVoice() -> String {
  (try? String(contentsOfFile: voiceFile, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "bm_george"
}
func previewVoice(_ id: String, _ name: String) {
  let p = Process()
  p.executableURL = URL(fileURLWithPath: jarvisDir + "/speak.sh")
  p.arguments = ["Good evening, sir. This is \(name). Your three o'clock meeting starts in ten minutes."]
  p.environment = ProcessInfo.processInfo.environment.merging(["JARVIS_VOICE": id]) { $1 }
  try? p.run()
}

struct VoicePicker: View {
  @State private var selected = currentVoice()
  let cyan = moodColor("info")
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("VOICE MATRIX").font(.system(size: 9, weight: .bold, design: .monospaced)).tracking(2).foregroundColor(cyan)
      ForEach(voices, id: \.id) { v in
        HStack(spacing: 8) {
          Text(selected == v.id ? "◉" : "○").foregroundColor(cyan)
          VStack(alignment: .leading, spacing: 0) {
            Text(v.name).foregroundColor(.white)
            Text(v.note).font(.system(size: 10, design: .monospaced)).foregroundColor(cyan.opacity(0.8))
          }
          Spacer()
          Button("▶ PLAY") { previewVoice(v.id, v.name) }.buttonStyle(HUDButton())
          Button(selected == v.id ? "ACTIVE" : "SET") {
            try? v.id.write(toFile: voiceFile, atomically: true, encoding: .utf8); selected = v.id
          }.buttonStyle(HUDButton()).foregroundColor(selected == v.id ? .white : cyan)
        }
      }
    }
    .padding(10)
    .overlay(Rectangle().stroke(cyan.opacity(0.35), lineWidth: 1))
  }
}

struct ChatView: View {
  @ObservedObject var c: ChatState
  @FocusState private var focused: Bool
  @State private var showVoices = false
  @State private var tab = "chat"
  @State private var confirmClear = false
  @ObservedObject var tasks = taskState
  @ObservedObject var hud = state
  let cyan = moodColor("info")
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      VStack(alignment: .leading, spacing: 8) {   // header: drag anywhere except the buttons
      HStack(spacing: 6) {
        Text("⠿").font(.system(size: 12, weight: .bold)).foregroundColor(cyan.opacity(0.7)).help("Drag to move")
        Text("J.A.R.V.I.S").font(.system(size: 11, weight: .bold, design: .monospaced)).tracking(2).padding(.trailing, 6)
        Button("CHAT") { tab = "chat" }.buttonStyle(TabStyle(active: tab == "chat"))
        Button("TASKS") {
          tab = "tasks"; tasks.load()
          if chatPanel.frame.width < 600 {   // two columns need room
            var f = chatPanel.frame; f.origin.x = f.maxX - 620; f.size.width = 620
            chatPanel.setFrame(f, display: true, animate: true)
            placeChat()
          }
        }.buttonStyle(TabStyle(active: tab == "tasks"))
        Spacer()
        Button(hud.muted ? "UNMUTE" : "MUTE") { hud.toggleMute() }.buttonStyle(HUDButton(active: hud.muted))
          .help("Mute: Jarvis stays silent and inactive (chat replies still appear as text)")
        Button("BRIEF") { runJarvis(["--brief"]) }.buttonStyle(HUDButton())
      }.foregroundColor(cyan)
      HStack(spacing: 8) {
        Text("LAUNCH").font(.system(size: 9, weight: .bold, design: .monospaced)).tracking(2).foregroundColor(cyan.opacity(0.6))
        ForEach(loadProjects(), id: \.id) { pr in
          Button(pr.label ?? pr.id.uppercased()) { openDashboard(pr.id) }.buttonStyle(LaunchStyle()).help(pr.name)
        }
        Spacer()
      }
      .padding(.horizontal, 8).padding(.vertical, 6)
      .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.04)))
      }
      .padding(.vertical, 4)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(Color.white.opacity(0.001))
      .contentShape(Rectangle())
      .gesture(DragGesture(minimumDistance: 3)
        .onChanged { _ in groupDrag() }
        .onEnded { _ in groupDragEnded() })
      Rectangle().fill(cyan.opacity(0.35)).frame(height: 1)
      if tab == "tasks" {
        TasksView(t: tasks)
      } else {
      HStack {
        Spacer()
        Button("CLEAR CHAT") { confirmClear = true }.buttonStyle(HUDButton())
          .disabled(c.messages.isEmpty).opacity(c.messages.isEmpty ? 0.4 : 1)
          .confirmationDialog("Clear the whole chat history?", isPresented: $confirmClear) {
            Button("Clear", role: .destructive) { withAnimation { c.messages = [] } }
            Button("Cancel", role: .cancel) {}
          } message: { Text("This removes every message on screen. It can't be undone.") }
      }
      ScrollViewReader { sv in
        ScrollView {
          VStack(alignment: .leading, spacing: 10) {
            if c.messages.isEmpty {
              Text("Awaiting instructions, sir.").foregroundColor(cyan.opacity(0.85))
            }
            ForEach(c.messages) { m in
              VStack(alignment: .leading, spacing: 2) {
                Text(m.role == "you" ? "> YOU" : m.role == "system" ? "> SYSTEM" : "> JARVIS").font(.system(size: 10, weight: .bold, design: .monospaced))
                  .foregroundColor(m.role == "you" ? Color.white.opacity(0.75) : cyan)
                Text(m.text).foregroundColor(m.role == "you" ? .white : Color(red: 0.88, green: 0.98, blue: 1))
                  .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
              }.id(m.id)
            }
            if c.busy { Text("processing ▌").foregroundColor(cyan) }
          }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .onChange(of: c.messages.count) { if let last = c.messages.last { withAnimation { sv.scrollTo(last.id, anchor: .bottom) } } }
      }
      .font(.system(size: 13, design: .monospaced))
      HStack(spacing: 6) {
        Text("›").foregroundColor(cyan)
        TextField("", text: $c.input, prompt: Text("Speak to JARVIS…  (⇧↩ new line)").foregroundColor(cyan.opacity(0.7)),
                  axis: .vertical)
          .lineLimit(1...6)
          .textFieldStyle(.plain).font(.system(size: 13, design: .monospaced)).foregroundColor(.white)
          .focused($focused)
          .onKeyPress(.return, phases: .down) { press in
            if press.modifiers.contains(.shift) { c.input += "\n" } else { c.send() }
            return .handled
          }
      }
      .padding(8).overlay(Rectangle().stroke(cyan.opacity(focused ? 0.8 : 0.3), lineWidth: 1))
      }
    }
    .onAppear { tasks.load() }
    .padding(14)
    .frame(minWidth: 300, maxWidth: .infinity, minHeight: 320, maxHeight: .infinity)
    .background(LinearGradient(colors: [Color(red: 0, green: 0.06, blue: 0.09).opacity(0.97), Color.black.opacity(0.96)],
                               startPoint: .top, endPoint: .bottom))
    .overlay(Corners().stroke(cyan, lineWidth: 1.5).shadow(color: cyan, radius: 4))
    .overlay(Rectangle().stroke(cyan.opacity(0.2), lineWidth: 1))
    .overlay(alignment: .top) { ResizeEdge(top: true, left: false).frame(height: 5) }
    .overlay(alignment: .leading) { ResizeEdge(top: false, left: true).frame(width: 5) }
    .overlay(alignment: .topLeading) { ResizeEdge(top: true, left: true).frame(width: 12, height: 12) }
    .onAppear { focused = true }
  }
}

// Row 1 tabs: big text with a glowing underline when active
struct TabStyle: ButtonStyle {
  var active = false
  func makeBody(configuration: Configuration) -> some View {
    let c = moodColor("info")
    configuration.label.font(.system(size: 13, weight: .heavy, design: .monospaced)).tracking(2)
      .foregroundColor(active ? c : .white.opacity(0.45))
      .padding(.horizontal, 6).padding(.vertical, 4)
      .overlay(alignment: .bottom) {
        Rectangle().fill(active ? c : .clear).frame(height: 2).shadow(color: c, radius: active ? 4 : 0)
      }
      .opacity(configuration.isPressed ? 0.6 : 1)
  }
}

// Row 2 quick-launch chips: filled, rounded, with an arrow
struct LaunchStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    let c = moodColor("info")
    HStack(spacing: 4) {
      Text("↗").font(.system(size: 11, weight: .bold))
      configuration.label.font(.system(size: 11, weight: .semibold, design: .monospaced)).tracking(1)
    }
    .foregroundColor(.white.opacity(0.9))
    .padding(.horizontal, 10).padding(.vertical, 5)
    .background(RoundedRectangle(cornerRadius: 4).fill(c.opacity(configuration.isPressed ? 0.35 : 0.16)))
    .overlay(RoundedRectangle(cornerRadius: 4).stroke(c.opacity(0.35), lineWidth: 1))
  }
}

struct HUDButton: ButtonStyle {
  var active = false
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(.system(size: 11, weight: .bold, design: .monospaced)).tracking(1)
      .padding(.horizontal, 10).padding(.vertical, 5)
      .foregroundColor(active ? .black : nil)
      .background(active ? moodColor("info") : Color.clear)
      .overlay(Rectangle().stroke(moodColor("info").opacity(0.6), lineWidth: 1))
      .opacity(configuration.isPressed ? 0.5 : 1)
  }
}

// ───────── Tasks: Goals | Reminders (Apple Reminders), both in time order ─────────
final class TasksState: ObservableObject {
  struct Item: Identifiable, Equatable {
    let id: String; let title: String; let due: Date?; let hasTime: Bool; let list: String; var done = false
  }
  struct WorkItem: Identifiable, Equatable { let id: String; let title: String; let start: Date; let end: Date }
  @Published var items: [Item] = []
  @Published var work: [WorkItem] = []
  @Published var access = true
  @Published var doneAt: [String: Date] = [:]     // for the little celebration burst
  let store = EKEventStore()
  private var byID: [String: EKReminder] = [:]
  private var timer: Timer?

  init() {
    NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in self?.load() }
    timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.load() }
  }

  func load() {
    if EKEventStore.authorizationStatus(for: .reminder) != .fullAccess {
      store.requestFullAccessToReminders { ok, _ in DispatchQueue.main.async { self.access = ok; if ok { self.fetch() } } }
      return
    }
    access = true
    fetch()
  }

  func fetch() {
    store.fetchReminders(matching: store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)) { rs in
      let rs = rs ?? []
      DispatchQueue.main.async {
        let now = Date()
        var keep: [EKReminder] = []
        for r in rs {
          // Class prompts like "Class in 15 min: SPH3U": once they've gone off (2 min grace so Jarvis can say it), tick them off.
          let isPrompt = (r.title ?? "").range(of: #"^\s*(class|lesson|event)?\s*in\s+\d+\s*min"#,
                                                options: [.regularExpression, .caseInsensitive]) != nil
          if isPrompt, let c = r.dueDateComponents, c.hour != nil, let d = Calendar.current.date(from: c), d < now.addingTimeInterval(-120) {
            r.isCompleted = true
            try? self.store.save(r, commit: true)
          } else { keep.append(r) }
        }
        // Goals ticked off today stay on screen (checked) until tomorrow.
        let startToday = Calendar.current.startOfDay(for: now)
        let donePred = self.store.predicateForCompletedReminders(withCompletionDateStarting: startToday, ending: nil, calendars: nil)
        self.store.fetchReminders(matching: donePred) { ds in
          let doneGoals = (ds ?? []).filter { $0.dueDateComponents?.hour == nil }
          DispatchQueue.main.async {
            let all = keep + doneGoals
            self.byID = all.reduce(into: [:]) { $0[$1.calendarItemIdentifier] = $1 }
            self.items = all.map { r in
              let c = r.dueDateComponents
              return Item(id: r.calendarItemIdentifier, title: r.title ?? "Untitled", due: c.flatMap { Calendar.current.date(from: $0) },
                          hasTime: c?.hour != nil, list: r.calendar?.title ?? "", done: r.isCompleted)
            }
          }
        }
      }
    }
  }

  func fetchWork() {
    guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return }
    let cfg = (FileManager.default.contents(atPath: jarvisDir + "/calendars.json")
      .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }) ?? [:]
    let names = Set(cfg["schedule"] as? [String] ?? [])
    let cals = store.calendars(for: .event).filter { names.contains($0.title) }
    guard !cals.isEmpty else { work = []; return }
    let start = Calendar.current.startOfDay(for: Date())
    let end = Calendar.current.date(byAdding: .day, value: 7, to: start)!
    work = store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: cals))
      .filter { !$0.isAllDay }
      .map { WorkItem(id: ($0.eventIdentifier ?? UUID().uuidString) + "\($0.startDate.timeIntervalSince1970)",
                      title: ($0.title ?? "Untitled").trimmingCharacters(in: .whitespaces), start: $0.startDate, end: $0.endDate) }
      .sorted { $0.start < $1.start }
  }

  /// Move a personal item to a day (nil = no date). Keeps its time of day if it had one.
  func setDay(_ id: String, _ day: Date?) {
    guard let r = byID[id] else { return }
    let cal = Calendar.current
    if let day {
      var c = cal.dateComponents([.year, .month, .day], from: day)
      if let old = r.dueDateComponents, old.hour != nil { c.hour = old.hour; c.minute = old.minute }
      r.dueDateComponents = c
    } else {
      r.dueDateComponents = nil
      r.alarms?.forEach { r.removeAlarm($0) }
    }
    try? store.save(r, commit: true)
    fetch()
  }
  func add(_ title: String, day: Date?) {
    let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !t.isEmpty, let cal = store.defaultCalendarForNewReminders() else { return }
    let r = EKReminder(eventStore: store); r.title = t; r.calendar = cal
    if let day { r.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day], from: day) }
    try? store.save(r, commit: true)
    fetch()
  }
  /// "Call mum 18:30" / "dentist 3pm" → reminder today (or tomorrow if that time has passed) with an alert.
  func addReminder(_ text: String) {
    var title = text.trimmingCharacters(in: .whitespacesAndNewlines)
    var hour: Int?, minute = 0
    if let r = title.range(of: #"\b(\d{1,2}):(\d{2})\b"#, options: .regularExpression) {
      let parts = title[r].split(separator: ":"); hour = Int(parts[0]); minute = Int(parts[1]) ?? 0
      title.removeSubrange(r)
    } else if let r = title.range(of: #"\b(\d{1,2})\s*(am|pm)\b"#, options: [.regularExpression, .caseInsensitive]) {
      let m = String(title[r]).lowercased(); let h = Int(m.filter(\.isNumber)) ?? 0
      hour = (h % 12) + (m.hasSuffix("pm") ? 12 : 0)
      title.removeSubrange(r)
    }
    title = title.replacingOccurrences(of: #"\s+(at|@)\s*$"#, with: "", options: .regularExpression)
                 .trimmingCharacters(in: .whitespacesAndNewlines)
    guard let hour, !title.isEmpty, let cal = store.defaultCalendarForNewReminders() else { add(text, day: nil); return }
    var when = Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date())!
    if when < Date() { when = Calendar.current.date(byAdding: .day, value: 1, to: when)! }
    let r = EKReminder(eventStore: store); r.title = title; r.calendar = cal
    r.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: when)
    r.addAlarm(EKAlarm(absoluteDate: when))
    try? store.save(r, commit: true)
    fetch()
  }

  /// Tick / untick. Goals stay visible (checked) for the rest of today; timed reminders disappear.
  func complete(_ id: String) {
    guard let r = byID[id], let k = items.firstIndex(where: { $0.id == id }) else { return }
    let nowDone = !items[k].done
    r.isCompleted = nowDone
    try? store.save(r, commit: true)
    if nowDone { doneAt[id] = Date() }
    withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) {
      if items[k].hasTime && nowDone { items.remove(at: k) } else { items[k].done = nowDone }
    }
  }
  func delete(_ id: String) {
    guard let r = byID[id] else { return }
    try? store.remove(r, commit: true)
    withAnimation(.easeOut(duration: 0.2)) { items.removeAll { $0.id == id } }
  }
}
let taskState = TasksState()

let doneGreen = Color(red: 0.35, green: 1.0, blue: 0.55)

struct Burst: View {   // tiny confetti pop around a freshly ticked checkbox
  let start: Date
  var body: some View {
    TimelineView(.animation) { tl in
      let t = tl.date.timeIntervalSince(start)
      Canvas { ctx, size in
        guard t < 0.9 else { return }
        let o = CGPoint(x: size.width / 2, y: size.height / 2)
        for i in 0..<10 {
          let a = Double(i) / 10 * 2 * .pi + 0.3
          let r = 4 + 22 * t
          let p = CGPoint(x: o.x + cos(a) * r, y: o.y + sin(a) * r)
          let c: Color = i % 2 == 0 ? doneGreen : moodColor("info")
          ctx.fill(Path(ellipseIn: CGRect(x: p.x - 1.6, y: p.y - 1.6, width: 3.2, height: 3.2)), with: .color(c.opacity(1 - t / 0.9)))
        }
      }
    }
    .frame(width: 60, height: 60)
    .allowsHitTesting(false)
  }
}

struct TaskRow: View {
  let item: TasksState.Item
  @ObservedObject var t: TasksState
  var time: String = ""
  var dim = false
  @State private var hover = false
  let cyan = moodColor("info")
  var body: some View {
    HStack(alignment: .top, spacing: 8) {
      Button { t.complete(item.id) } label: {
        ZStack {
          if item.done {
            RoundedRectangle(cornerRadius: 3).fill(doneGreen).shadow(color: doneGreen, radius: 5)
            Text("✓").font(.system(size: 10, weight: .heavy)).foregroundColor(.black)
          } else {
            Rectangle().stroke(cyan, lineWidth: 1.2)
          }
        }
        .frame(width: 13, height: 13).padding(.top, 2).contentShape(Rectangle())
        .scaleEffect(item.done ? 1.15 : 1)
        .overlay { if let d = t.doneAt[item.id], Date().timeIntervalSince(d) < 1 { Burst(start: d) } }
      }.buttonStyle(.plain).help(item.done ? "Mark not done" : "Mark done")
      if !time.isEmpty {
        Text(time).font(.system(size: 10, design: .monospaced)).foregroundColor(cyan.opacity(dim ? 0.45 : 0.9))
          .frame(width: 62, alignment: .leading).padding(.top, 2)
      }
      Text(item.title).foregroundColor(item.done ? doneGreen : .white.opacity(dim ? 0.5 : 1))
        .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 4)
      if item.done {
        Text("DONE").font(.system(size: 9, weight: .bold, design: .monospaced)).tracking(1.5)
          .foregroundColor(.black).padding(.horizontal, 5).padding(.vertical, 1)
          .background(Capsule().fill(doneGreen)).padding(.top, 2)
      }
      if hover {
        Button { t.delete(item.id) } label: {
          Text("✕").font(.system(size: 10, weight: .bold)).foregroundColor(.white.opacity(0.6)).padding(.top, 2)
        }.buttonStyle(.plain).help("Delete")
      }
    }
    .padding(.vertical, 3).padding(.horizontal, 4)
    .background(item.done ? doneGreen.opacity(0.10) : (hover ? cyan.opacity(0.06) : Color.white.opacity(0.0001)))
    .overlay(alignment: .leading) { if item.done { Rectangle().fill(doneGreen).frame(width: 2) } }
    .contentShape(Rectangle())
    .onHover { hover = $0 }
    .contextMenu {
      Button(item.done ? "Mark not done" : "Mark done") { t.complete(item.id) }
      Button("Delete", role: .destructive) { t.delete(item.id) }
    }
  }
}

func dayLabel(_ d: Date) -> String {
  let cal = Calendar.current
  if cal.isDateInToday(d) { return "TODAY" }
  if cal.isDateInTomorrow(d) { return "TOMORROW" }
  if d < cal.startOfDay(for: Date()) { return "EARLIER" }
  return d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)).uppercased()
}

struct TasksView: View {
  @ObservedObject var t: TasksState
  @State private var adding: String? = nil          // group key being added to
  @State private var draft = ""
  @State private var target: String? = nil         // group header under a drag
  @FocusState private var addFocused: Bool
  var scroll = true
  let cyan = moodColor("info")

  // Personal groups: EARLIER (undone, date-only), TODAY (always), next days…, NO DATE (always)
  var personalGroups: [(key: String, day: Date?, items: [TasksState.Item])] {
    let cal = Calendar.current, today = cal.startOfDay(for: Date())
    var byDay: [Date: [TasksState.Item]] = [:]
    var noDate: [TasksState.Item] = [], earlier: [TasksState.Item] = []
    for i in t.items where !i.hasTime {   // goals = items without a set time
      guard let d = i.due else { noDate.append(i); continue }
      let day = cal.startOfDay(for: d)
      if day < today { earlier.append(i) } else { byDay[day, default: []].append(i) }
    }
    let order: (TasksState.Item, TasksState.Item) -> Bool = { a, b in
      if a.done != b.done { return !a.done }
      // within a day: all-day items first, then by time
      switch (a.hasTime, b.hasTime) {
      case (false, true): return true
      case (true, false): return false
      default: return (a.due ?? .distantFuture, a.title) < (b.due ?? .distantFuture, b.title)
      }
    }
    var out: [(String, Date?, [TasksState.Item])] = []
    if !earlier.isEmpty { out.append(("EARLIER", nil, earlier.sorted(by: order))) }
    if byDay[today] == nil { byDay[today] = [] }
    for day in byDay.keys.sorted() { out.append((dayLabel(day), day, byDay[day]!.sorted(by: order))) }
    out.append(("NO DATE", nil, noDate.sorted { $0.title < $1.title }))
    return out
  }

  // reminders = items with a time, in time order, grouped by day
  var reminderGroups: [(key: String, items: [TasksState.Item])] {
    let cal = Calendar.current
    let timed = t.items.filter { $0.hasTime && $0.due != nil && !$0.done }.sorted { $0.due! < $1.due! }
    var keys: [String] = [], groups: [String: [TasksState.Item]] = [:]
    for i in timed {
      let k = dayLabel(cal.startOfDay(for: i.due!))
      if groups[k] == nil { keys.append(k) }
      groups[k, default: []].append(i)
    }
    if groups["TODAY"] == nil { keys.insert("TODAY", at: keys.first == "EARLIER" ? 1 : 0); groups["TODAY"] = [] }
    return keys.map { ($0, groups[$0]!) }
  }

  func header(_ title: String, count: Int, dropDay: Date?? = nil) -> some View {
    HStack {
      Text(title).font(.system(size: 9, weight: .bold, design: .monospaced)).tracking(2).foregroundColor(cyan)
      Rectangle().fill(cyan.opacity(target == title ? 0.9 : 0.25)).frame(height: target == title ? 2 : 1)
      Text("\(count)").font(.system(size: 9, design: .monospaced)).foregroundColor(cyan.opacity(0.7))
    }
    .padding(.top, 6)
    .contentShape(Rectangle())
    .dropDestination(for: String.self) { ids, _ in
      guard let dd = dropDay, let id = ids.first else { return false }
      t.setDay(id, dd); return true
    } isTargeted: { target = $0 ? title : (target == title ? nil : target) }
  }

  func plainHeader(_ title: String, count: Int) -> some View {   // work column: not a drop target
    HStack {
      Text(title).font(.system(size: 9, weight: .bold, design: .monospaced)).tracking(2).foregroundColor(cyan)
      Rectangle().fill(cyan.opacity(0.25)).frame(height: 1)
      Text("\(count)").font(.system(size: 9, design: .monospaced)).foregroundColor(cyan.opacity(0.7))
    }.padding(.top, 6)
  }

  func timeText(_ i: TasksState.Item) -> String {
    guard let d = i.due, i.hasTime else { return "" }
    return d.formatted(date: .omitted, time: .shortened)
  }

  func personalRow(_ item: TasksState.Item) -> some View {
    TaskRow(item: item, t: t)
      .draggable(item.id) {
        Text(item.title).font(.system(size: 12, design: .monospaced)).foregroundColor(.white)
          .padding(6).background(Color.black.opacity(0.85)).overlay(Rectangle().stroke(cyan, lineWidth: 1))
      }
  }


  func addRow(_ key: String, day: Date?, reminder: Bool = false) -> some View {
    Group {
      if adding == key {
        HStack(spacing: 8) {
          Rectangle().stroke(cyan.opacity(0.4), lineWidth: 1.2).frame(width: 12, height: 12)
          TextField("", text: $draft, prompt: Text(reminder ? "e.g. Call mum 18:30" : "New goal").foregroundColor(cyan.opacity(0.55)))
            .textFieldStyle(.plain).foregroundColor(.white).focused($addFocused)
            .onSubmit {
              if draft.trimmingCharacters(in: .whitespaces).isEmpty { adding = nil }
              else { if reminder { t.addReminder(draft) } else { t.add(draft, day: day) }; draft = "" }
              addFocused = adding != nil
            }
            .onExitCommand { adding = nil; draft = "" }
        }.padding(.vertical, 3)
      } else {
        Button { adding = key; draft = ""; DispatchQueue.main.async { addFocused = true } } label: {
          HStack(spacing: 8) {
            Text("+").foregroundColor(cyan.opacity(0.7)).frame(width: 12)
            Text(reminder ? "Add reminder" : "Add goal").foregroundColor(cyan.opacity(0.5))
            Spacer()
          }.padding(.vertical, 2).contentShape(Rectangle())
        }.buttonStyle(.plain)
      }
    }
  }

  var personal: some View {
    VStack(alignment: .leading, spacing: 4) {
      if !t.access {
        Text("No access to Reminders, sir.").foregroundColor(cyan)
      }
      ForEach(personalGroups, id: \.key) { g in
        header(g.key, count: g.items.count, dropDay: g.key == "EARLIER" ? nil : .some(g.day))
        ForEach(g.items) { personalRow($0) }
        if g.key == "TODAY" || g.key == "NO DATE" { addRow(g.key, day: g.day) }
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }

  var remindersList: some View {
    VStack(alignment: .leading, spacing: 4) {
      ForEach(reminderGroups, id: \.key) { g in
        plainHeader(g.key, count: g.items.count)
        ForEach(g.items) { r in
          TaskRow(item: r, t: t, time: r.due!.formatted(date: .omitted, time: .shortened), dim: (r.due ?? .distantFuture) < Date())
        }
        if g.key == "TODAY" { addRow("REM", day: nil, reminder: true) }
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }

  func column<C: View>(_ title: String, _ content: C) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(title).font(.system(size: 10, weight: .bold, design: .monospaced)).tracking(3).foregroundColor(.white.opacity(0.85))
      if scroll { ScrollView { content } } else { content; Spacer(minLength: 0) }
    }.frame(maxWidth: .infinity, alignment: .topLeading)
  }

  var body: some View {
    HStack(alignment: .top, spacing: 12) {
      column("GOALS", personal)
      Rectangle().fill(cyan.opacity(0.3)).frame(width: 1)
      column("REMINDERS", remindersList)
    }
    .font(.system(size: 13, design: .monospaced))
  }
}

final class KeyPanel: NSPanel { override var canBecomeKey: Bool { true } }

// Bottom-right corner grip: drag to resize the console like a window (size is remembered).
var resizeStart: (mouse: NSPoint, frame: NSRect)?
struct ResizeEdge: View {   // invisible strip on the top / left edge (or the top-left corner) that resizes the console
  let top: Bool, left: Bool
  var body: some View {
    Color.white.opacity(0.001)
      .contentShape(Rectangle())
      .onHover { inside in
        let cur: NSCursor = top && left ? .crosshair : top ? .resizeUpDown : .resizeLeftRight
        inside ? cur.push() : NSCursor.pop()
      }
      .gesture(DragGesture(minimumDistance: 1)
        .onChanged { _ in
          let m = NSEvent.mouseLocation
          if resizeStart == nil { resizeStart = (m, chatPanel.frame) }
          let r = resizeStart!
          let w = left ? max(300, r.frame.width - (m.x - r.mouse.x)) : r.frame.width
          let h = top ? max(320, r.frame.height + (m.y - r.mouse.y)) : r.frame.height
          chatPanel.setFrame(NSRect(x: r.frame.maxX - w, y: r.frame.minY, width: w, height: h), display: true)
        }
        .onEnded { _ in
          resizeStart = nil
          UserDefaults.standard.set([chatPanel.frame.width, chatPanel.frame.height], forKey: "chatSize")
        })
  }
}
let chat = ChatState()
var chatPanel: KeyPanel!

let petW: CGFloat = 430, petH: CGFloat = 220, reactorHalf: CGFloat = 72

func screenFrame() -> NSRect { (panel.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900) }
func reactorCenter() -> NSPoint {
  let f = panel.frame
  return NSPoint(x: state.flipped ? f.minX + reactorHalf : f.maxX - reactorHalf, y: f.midY)
}

// Keep the speech bubble on the side of the reactor that has room.
func updateFlip() {
  let c = reactorCenter(), vf = screenFrame()
  let want = c.x < vf.midX
  guard want != state.flipped else { return }
  state.flipped = want
  panel.setFrameOrigin(NSPoint(x: want ? c.x - reactorHalf : c.x + reactorHalf - petW, y: panel.frame.minY))
  UserDefaults.standard.set(want, forKey: "petFlipped")
}

// Circle and console move together: dragging either one moves both.
var groupStart: (mouse: NSPoint, pet: NSPoint, chat: NSPoint)?
func groupDrag() {
  let m = NSEvent.mouseLocation
  if groupStart == nil { groupStart = (m, panel.frame.origin, chatPanel.frame.origin) }
  let g = groupStart!, dx = m.x - g.mouse.x, dy = m.y - g.mouse.y
  panel.setFrameOrigin(NSPoint(x: g.pet.x + dx, y: g.pet.y + dy))
  if chatPanel.isVisible { chatPanel.setFrameOrigin(NSPoint(x: g.chat.x + dx, y: g.chat.y + dy)) }
}
func groupDragEnded() {
  groupStart = nil
  updateFlip()
  panel.saveFrame(usingName: "JarvisPet")
  if chatPanel.isVisible { placeChat() }
}

let reactorRadius: CGFloat = 68     // half of the reactor canvas
let reactorLift: CGFloat = 9        // canvas centre sits this far above the pet panel's middle (label below it)

/// The console sits right on top of the circle: circle beneath its bottom-right corner, right edges aligned.
func placeChat() {
  let c = reactorCenter(), vf = screenFrame()
  let w = chatPanel.frame.width, h = chatPanel.frame.height
  let circleTop = c.y + reactorLift + reactorRadius
  var f = NSRect(x: c.x + reactorRadius - w, y: circleTop - 2, width: w, height: h)
  var dx: CGFloat = 0, dy: CGFloat = 0
  if f.minX < vf.minX + 8 { dx = vf.minX + 8 - f.minX }
  if f.maxX > vf.maxX - 2 { dx = vf.maxX - 2 - f.maxX }
  if f.maxY > vf.maxY - 8 { dy = vf.maxY - 8 - f.maxY }
  if dx != 0 || dy != 0 {
    f = f.offsetBy(dx: dx, dy: dy)
    panel.setFrameOrigin(NSPoint(x: panel.frame.minX + dx, y: panel.frame.minY + dy))
    panel.saveFrame(usingName: "JarvisPet")
  }
  chatPanel.setFrame(f, display: true)
}

func toggleChat() {
  if chatPanel.isVisible { chatPanel.orderOut(nil); return }
  placeChat()
  NSApp.activate(ignoringOtherApps: true)
  chatPanel.makeKeyAndOrderFront(nil)
}

var panel: NSPanel!

struct Root: View {
  @ObservedObject var s: HUDState
  var body: some View {
    HStack(alignment: .center, spacing: 4) {
      if !s.flipped {
        Spacer(minLength: 0)
        if s.speaking { Bubble(s: s).transition(.scale(scale: 0.6, anchor: .trailing).combined(with: .opacity)) }
      }
      Reactor(s: s)
        .contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 3)
          .onChanged { _ in groupDrag() }
          .onEnded { _ in groupDragEnded() })
        .onTapGesture { toggleChat() }
        .help("Click to talk · drag to move · right-click to mute")
        .contextMenu {
          Button(s.muted ? "Unmute Jarvis" : "Mute Jarvis") { s.toggleMute() }
        }
      if s.flipped {
        if s.speaking { Bubble(s: s).transition(.scale(scale: 0.6, anchor: .leading).combined(with: .opacity)) }
        Spacer(minLength: 0)
      }
    }
    .frame(width: 430, height: 220, alignment: s.flipped ? .leading : .trailing)
  }
}

func pythonPath() -> String {
  FileManager.default.fileExists(atPath: "/opt/homebrew/bin/python3") ? "/opt/homebrew/bin/python3" : "/usr/bin/python3"
}

func runJarvis(_ args: [String]) {
  let p = Process()
  let brewPy = "/opt/homebrew/bin/python3"
  p.executableURL = URL(fileURLWithPath: FileManager.default.fileExists(atPath: brewPy) ? brewPy : "/usr/bin/python3")
  p.arguments = [jarvisDir + "/jarvis.py"] + args
  try? p.run()
}

let app = NSApplication.shared
// Dev helper: Jarvis --snapshot out.png [speaking]  → renders the HUD to an image and exits.
if let i = CommandLine.arguments.firstIndex(of: "--snapshot") {
  let st = HUDState()
  if CommandLine.arguments.contains("speaking") {
    st.speaking = true; st.text = "Good evening, sir. All systems are online, and your schedule is clear."
    st.started = Date().addingTimeInterval(-2.5)
  }
  let out = CommandLine.arguments[i + 1]
  MainActor.assumeIsolated {
    if CommandLine.arguments.contains("tasks") {
      let now = Date()
      let cal = Calendar.current, d0 = cal.startOfDay(for: now)
      taskState.items = [
        .init(id: "1", title: "Pick up laundry", due: d0, hasTime: false, list: "Reminders", done: true),
        .init(id: "2", title: "Call the bank", due: now.addingTimeInterval(3600), hasTime: true, list: "Reminders"),
        .init(id: "3", title: "Gym PT", due: d0.addingTimeInterval(86400 + 66600), hasTime: true, list: "Reminders"),
        .init(id: "4", title: "買牛奶", due: nil, hasTime: false, list: "Reminders"),
      ]
      taskState.work = [
        .init(id: "w1", title: "Yvonne 數學", start: d0.addingTimeInterval(52200), end: d0.addingTimeInterval(57600)),
        .init(id: "w2", title: "PH11輔導課", start: d0.addingTimeInterval(67500), end: d0.addingTimeInterval(72900)),
        .init(id: "w3", title: "SPH3U", start: d0.addingTimeInterval(86400 + 59400), end: d0.addingTimeInterval(86400 + 64800)),
      ]
    }
    let view = VStack(spacing: 10) {
      Root(s: st)
      if CommandLine.arguments.contains("chat") { ChatView(c: chat).frame(width: 520, height: 420) }
      if CommandLine.arguments.contains("tasks") {
        TasksView(t: taskState, scroll: false).padding(14).frame(width: 620, height: 420).background(Color.black.opacity(0.95))
      }
    }.padding(10).background(CommandLine.arguments.contains("white") ? Color.white : Color(red: 0.12, green: 0.13, blue: 0.16))
    // (chat snapshot shows the real history; never write test messages into it)
    let r = ImageRenderer(content: view)
    r.scale = 2
    if let img = r.nsImage, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
      try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out))
    }
  }
  exit(0)
}
app.setActivationPolicy(.accessory)

// Standard ⌘ shortcuts (menu-less apps don't get them for free): copy/paste/undo/select all, ⌘W closes the console.
final class MenuTarget: NSObject { @objc func closeConsole() { chatPanel?.orderOut(nil) } }
let menuTarget = MenuTarget()
let mainMenu = NSMenu()
let appItem = NSMenuItem(); mainMenu.addItem(appItem)
let appMenu = NSMenu()
let closeItem = NSMenuItem(title: "Close Console", action: #selector(MenuTarget.closeConsole), keyEquivalent: "w")
closeItem.target = menuTarget
appMenu.addItem(closeItem)
appItem.submenu = appMenu
let editItem = NSMenuItem(); mainMenu.addItem(editItem)
let editMenu = NSMenu(title: "Edit")
editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
let redo = editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
redo.keyEquivalentModifierMask = [.command, .shift]
editMenu.addItem(.separator())
editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
editItem.submenu = editMenu
app.mainMenu = mainMenu
let state = HUDState()

panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 430, height: 220),
                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
panel.isOpaque = false
panel.backgroundColor = .clear
panel.hasShadow = false
panel.level = .floating
panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
panel.appearance = NSAppearance(named: .darkAqua)
state.flipped = UserDefaults.standard.bool(forKey: "petFlipped")
panel.contentView = NSHostingView(rootView: Root(s: state))
if !panel.setFrameUsingName("JarvisPet"), let vf = NSScreen.main?.visibleFrame {
  panel.setFrameOrigin(NSPoint(x: vf.maxX - 440, y: vf.minY + 10))
}
panel.orderFrontRegardless()

chatPanel = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: 360, height: 400),
                     styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered, defer: false)
chatPanel.isOpaque = false
chatPanel.backgroundColor = .clear
chatPanel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)   // above the circle's panel
chatPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
chatPanel.hidesOnDeactivate = false
chatPanel.appearance = NSAppearance(named: .darkAqua)
let chatHost = NSHostingView(rootView: ChatView(c: chat).preferredColorScheme(.dark))
chatHost.sizingOptions = []          // the window decides the size (resizable)
chatPanel.contentView = chatHost
chatPanel.minSize = NSSize(width: 300, height: 320)
if let sz = UserDefaults.standard.array(forKey: "chatSize") as? [CGFloat], sz.count == 2 {
  chatPanel.setContentSize(NSSize(width: max(300, sz[0]), height: max(320, sz[1])))
}

// Ask for Calendar + Reminders once (prompts appear for Jarvis.app).
// Use the same store the app reads/writes with, so its grant applies (then reset to pick up calendars).
taskState.store.requestFullAccessToEvents { ev, _ in
  taskState.store.requestFullAccessToReminders { rem, _ in
    let line = "\(Date())  EventKit access in app: events=\(ev) reminders=\(rem)\n"
    FileManager.default.createFile(atPath: jarvisDir + "/cache/access.log", contents: Data(line.utf8))
    DispatchQueue.main.async { taskState.store.reset(); taskState.load() }
  }
}

// Antigravity: watch the agy-mcp bridge's event log for finished tasks.
final class AgyWatcher {
  let events = NSHomeDirectory() + "/agy-mcp/events.jsonl"
  let jobs = NSHomeDirectory() + "/agy-mcp/jobs.json"
  var offset: UInt64 = 0
  var timer: Timer?
  init() {
    offset = (try? FileManager.default.attributesOfItem(atPath: events)[.size] as? UInt64) ?? 0
    timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.check() }
  }
  func project(of job: String) -> String {
    guard let d = FileManager.default.contents(atPath: jobs),
          let arr = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]],
          let j = arr.last(where: { $0["id"] as? String == job }), let dir = j["dir"] as? String else { return "" }
    return (dir as NSString).lastPathComponent
  }
  func check() {
    guard let size = try? FileManager.default.attributesOfItem(atPath: events)[.size] as? UInt64 else { return }
    if size < offset { offset = 0 }
    guard size > offset, let fh = FileHandle(forReadingAtPath: events) else { return }
    defer { try? fh.close() }
    try? fh.seek(toOffset: offset)
    let data = fh.readDataToEndOfFile()
    guard let lastNL = data.lastIndex(of: 0x0A) else { return }
    offset += UInt64(lastNL + 1)
    for line in data[..<lastNL].split(separator: 0x0A) {
      guard let e = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
            e["actor"] as? String == "agy", e["kind"] as? String == "done" else { continue }
      let proj = project(of: e["job"] as? String ?? "")
      let whereText = proj.isEmpty ? "" : " in \(proj)"
      let ok = e["ok"] as? Bool ?? true
      let p = Process()
      p.executableURL = URL(fileURLWithPath: jarvisDir + "/speak.sh")
      p.arguments = [ok ? "Sir, Antigravity has finished its task\(whereText)." : "Sir, Antigravity's task\(whereText) has failed. It may need your attention."]
      p.environment = ProcessInfo.processInfo.environment.merging(["JARVIS_MOOD": ok ? "done" : "alert"]) { $1 }
      try? p.run()
    }
  }
}
let agy = AgyWatcher()

// Antigravity app + CLI: watch their conversation databases; announce when a conversation goes idle after new steps.
final class AgyAppWatcher {
  struct Conv { var steps: Int; var idle: Bool; var announcedSteps: Int; var stableTicks: Int }
  let dbs = [NSHomeDirectory() + "/.gemini/antigravity/conversation_summaries.db",
             NSHomeDirectory() + "/.gemini/antigravity-cli/conversation_summaries.db"]
  var convs: [String: Conv] = [:]
  var primed = false
  var timer: Timer?
  init() { timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.tick() } }

  func rows() -> [(id: String, title: String, idle: Bool, steps: Int, ws: String)] {
    var out: [(String, String, Bool, Int, String)] = []
    for db in dbs where FileManager.default.fileExists(atPath: db) {
      let sql = "select conversation_id, replace(title, char(10), ' '), status, not_fully_idle, step_count, workspace_uris " +
                "from conversation_summaries where last_modified_time > datetime('now','-1 day');"
      let txt = runCapture("/usr/bin/sqlite3", ["-readonly", "-separator", "\u{1f}", db, sql])
      for line in txt.split(separator: "\n") {
        let f = line.split(separator: "\u{1f}", omittingEmptySubsequences: false).map(String.init)
        guard f.count >= 6 else { continue }
        let idle = (f[2].isEmpty || f[2].hasSuffix("IDLE")) && f[3] == "0"
        out.append((f[0], f[1], idle, Int(f[4]) ?? 0, f[5]))
      }
    }
    return out
  }

  func spokenName(_ title: String, _ ws: String) -> String {
    let cjk = { (s: String) in s.unicodeScalars.contains { (0x3000...0x9FFF).contains($0.value) } }
    if !title.isEmpty && !cjk(title) { return " on \(title)" }
    if let u = ws.components(separatedBy: "\"").first(where: { $0.hasPrefix("file://") }) {
      let folder = (u as NSString).lastPathComponent
      if !folder.isEmpty && !cjk(folder) { return " in \(folder)" }
    }
    return ""
  }

  func tick() {
    DispatchQueue.global(qos: .utility).async {
      let rs = self.rows()
      DispatchQueue.main.async {
        for r in rs {
          // skip agents that other tools drive in temp folders (e.g. an app using Antigravity as a backend)
          if r.ws.contains("/private/var/folders") { continue }
          var c = self.convs[r.id] ?? Conv(steps: r.steps, idle: r.idle, announcedSteps: r.steps, stableTicks: 0)
          if !self.primed { self.convs[r.id] = c; continue }
          c.stableTicks = (r.steps == c.steps && r.idle) ? c.stableTicks + 1 : 0
          c.steps = r.steps; c.idle = r.idle
          // idle, new work since last announcement, and quiet for ~15 s
          if r.idle && r.steps > c.announcedSteps && c.stableTicks >= 3 {
            c.announcedSteps = r.steps
            let p = Process()
            p.executableURL = URL(fileURLWithPath: jarvisDir + "/speak.sh")
            p.arguments = ["Sir, Antigravity has finished\(self.spokenName(r.title, r.ws))."]
            p.environment = ProcessInfo.processInfo.environment.merging(["JARVIS_MOOD": "done"]) { $1 }
            try? p.run()
          }
          self.convs[r.id] = c
        }
        self.primed = true
      }
    }
  }
}
let agyApp = AgyAppWatcher()

let inboxDir = jarvisDir + "/inbox"
func addWatch(_ o: [String: Any]) -> String {
  let path = jarvisDir + "/watch.json"
  var arr = (FileManager.default.contents(atPath: path).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [[String: Any]] }) ?? []
  arr.append(o)
  if let d = try? JSONSerialization.data(withJSONObject: arr, options: [.prettyPrinted]) { FileManager.default.createFile(atPath: path, contents: d) }
  return "✓ Watching mail for: \(o["label"] as? String ?? "?")"
}
func runAction(_ kind: String, _ o: [String: Any]) -> String {
  switch kind { case "TASK": return createReminder(o); case "EVENT": return createEvent(o); case "WATCH": return addWatch(o)
  case "ASK":   // send a chat message as if typed in the console
    chat.input = o["text"] as? String ?? ""; chat.send(); return "→ Sent to Jarvis: \(o["text"] as? String ?? "")"
  default: return "✗ Unknown action \(kind)" }
}
let inboxTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
  let fm = FileManager.default
  guard let files = try? fm.contentsOfDirectory(atPath: inboxDir) else { return }
  for f in files.sorted() where f.hasSuffix(".json") {
    let path = inboxDir + "/" + f
    var note = "✗ Bad action file \(f)"
    if let d = fm.contents(atPath: path), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
       let kind = o["kind"] as? String { note = runAction(kind, o) }
    try? fm.removeItem(atPath: path)
    let line = "\(Date().formatted(date: .numeric, time: .standard))  \(note)\n"
    if let h = FileHandle(forWritingAtPath: inboxDir + "/results.log") { h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close() }
    else { fm.createFile(atPath: inboxDir + "/results.log", contents: Data(line.utf8)) }
    chat.messages.append(Msg(role: "system", text: note))
  }
}

// Ask for Mail automation once at launch (prompt appears for Jarvis.app).
runJarvis(["--mail"])

// Scheduler: check agenda every minute.
let tick = Timer(fire: Date().addingTimeInterval(5), interval: 60, repeats: true) { _ in runJarvis([]) }
RunLoop.main.add(tick, forMode: .common)

app.run()
