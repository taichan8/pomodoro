import Foundation
import SwiftUI
import UserNotifications
import WatchKit

// ちゅらweb の色（01-company/brand_visual.md の正本の値）
enum Brand {
    static let navy = Color(red: 27 / 255, green: 42 / 255, blue: 91 / 255)     // #1B2A5B
    static let blue = Color(red: 48 / 255, green: 152 / 255, blue: 206 / 255)   // #3098CE
    static let green = Color(red: 127 / 255, green: 185 / 255, blue: 142 / 255) // #7FB98E
    static let coral = Color(red: 232 / 255, green: 105 / 255, blue: 94 / 255)  // #E8695E
}

enum Mode: String, Codable {
    case work, short, long
    var name: String {
        switch self {
        case .work: return "ワーク"
        case .short: return "休憩"
        case .long: return "長い休憩"
        }
    }
    var color: Color { self == .long ? Brand.green : Brand.blue }
    var ground: Color {
        switch self {
        case .work: return Brand.navy
        case .short: return Brand.blue.opacity(0.45)
        case .long: return Brand.green.opacity(0.45)
        }
    }
}

struct TimerSettings: Codable, Equatable {
    var work = 18
    var short = 2
    var sets = 6
    var long = 15
    var autoBreak = true
    var autoWork = true
    func minutes(_ m: Mode) -> Int {
        switch m {
        case .work: return work
        case .short: return short
        case .long: return long
        }
    }
    var cycleMinutes: Int { work * sets + short * (sets - 1) + long }
}

struct TimerState: Codable {
    var mode: Mode = .work
    var running = false
    var end: Date?
    var left: Double = 18 * 60
    var done = 0          // このサイクルで終えたワークの数
    var day = ""
    var todaySets = 0
    var todayMinutes = 0
}

final class NotiDelegate: NSObject, UNUserNotificationCenterDelegate {
    // 画面を見ている間は、帯の通知を出さずに音と振動だけ鳴らす。
    // 手首を下ろしている間（アプリは手前だが見ていない）は、普通の通知として鳴らす。
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        DispatchQueue.main.async {
            if WKApplication.shared().applicationState == .active {
                WKInterfaceDevice.current().play(.notification)
                completionHandler([])
            } else {
                completionHandler([.banner, .sound])
            }
        }
    }
}

@MainActor
final class Pomo: ObservableObject {
    @Published var s: TimerState { didSet { save() } }
    @Published var cfg: TimerSettings {
        didSet {
            guard cfg != oldValue else { return }
            if s.done >= cfg.sets { s.done %= cfg.sets }
            if !s.running { s.left = total(s.mode) }
            save()
            schedule()
        }
    }
    @Published var notiDenied = false
    private let delegate = NotiDelegate()
    private var lastSecond = -1

    init() {
        let ud = UserDefaults.standard
        #if DEBUG
        if ProcessInfo.processInfo.environment["POMO_RESET"] != nil {
            ud.removeObject(forKey: "state")
            ud.removeObject(forKey: "settings")
        }
        #endif
        let dec = JSONDecoder()
        s = (ud.data(forKey: "state").flatMap { try? dec.decode(TimerState.self, from: $0) }) ?? TimerState()
        cfg = (ud.data(forKey: "settings").flatMap { try? dec.decode(TimerSettings.self, from: $0) }) ?? TimerSettings()
        UNUserNotificationCenter.current().delegate = delegate
        if ud.data(forKey: "state") == nil { s.left = total(.work) }
        rollDay()
    }

    private func save() {
        let enc = JSONEncoder()
        UserDefaults.standard.set(try? enc.encode(s), forKey: "state")
        UserDefaults.standard.set(try? enc.encode(cfg), forKey: "settings")
    }

    private static let dayFormat: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private func rollDay() {
        let d = Pomo.dayFormat.string(from: Date())
        if s.day != d { s.day = d; s.todaySets = 0; s.todayMinutes = 0 }
    }

    // 試験のときだけ「1分」を短くできる（配る版には入らない）
    private static let minute: Double = {
        #if DEBUG
        if let v = ProcessInfo.processInfo.environment["POMO_MINUTE"], let d = Double(v), d > 0 { return d }
        #endif
        return 60
    }()

    func total(_ m: Mode) -> Double { Double(cfg.minutes(m)) * Pomo.minute }

    func remaining(_ now: Date) -> Double {
        guard s.running, let e = s.end else { return s.left }
        return max(0, e.timeIntervalSince(now))
    }

    func progress(_ now: Date) -> Double { min(1, max(0, 1 - remaining(now) / total(s.mode))) }

    var setLabel: String {
        switch s.mode {
        case .long: return "\(cfg.sets)セット完了"
        case .work: return "\(s.done % cfg.sets + 1) / \(cfg.sets)セット"
        case .short: return "\(max(1, s.done % cfg.sets)) / \(cfg.sets)セット"
        }
    }

    var isFull: Bool { !s.running && abs(s.left - total(s.mode)) < 0.5 }

    // MARK: 操作

    func toggle() { s.running ? pause() : start() }

    func start() {
        askPermission()
        if s.left <= 0 { s.left = total(s.mode) }
        s.end = Date().addingTimeInterval(s.left)
        s.running = true
        lastSecond = Int(s.left.rounded(.up))
        schedule()
    }

    func pause() {
        s.left = remaining(Date())
        s.running = false
        s.end = nil
        schedule()
    }

    func reset() {
        s.running = false
        s.end = nil
        s.left = total(s.mode)
        schedule()
    }

    func skip() { setMode(s.mode == .work ? .short : .work) }

    func setMode(_ m: Mode) {
        s.mode = m
        s.running = false
        s.end = nil
        s.left = total(m)
        schedule()
    }

    func applyPreset(work: Int, short: Int, sets: Int, long: Int) {
        var c = cfg
        c.work = work; c.short = short; c.sets = sets; c.long = long
        cfg = c
    }

    // 画面が動いている間、0.5秒ごとに呼ばれる。終わった区切りを進め、手首を震わせる。
    func tick(_ now: Date, haptic: Bool = true) {
        guard s.running, let e = s.end else { return }
        let sec = Int(max(0, e.timeIntervalSince(now)).rounded(.up))
        if haptic, sec != lastSecond, (1...3).contains(sec), lastSecond > sec {
            WKInterfaceDevice.current().play(.click)
        }
        lastSecond = sec
        if e <= now {
            advance(now)
            // 音と振動は、予約済みの通知が鳴らす。通知を断られているときだけ、ここで鳴らす。
            if haptic, notiDenied { WKInterfaceDevice.current().play(.notification) }
        }
    }

    // 時間の過ぎた区切りを、自動で始める設定に従って順に進める（画面が消えていた間の分もまとめて）
    private func advance(_ now: Date) {
        var guardCount = 0
        while s.running, let e = s.end, e <= now, guardCount < 200 {
            guardCount += 1
            let next = finishSegment()
            s.mode = next
            let auto = next == .work ? cfg.autoWork : cfg.autoBreak
            if auto {
                s.end = e.addingTimeInterval(total(next))
            } else {
                s.running = false
                s.end = nil
                s.left = total(next)
            }
        }
        lastSecond = Int(remaining(now).rounded(.up))
        // ここで schedule() を呼ばない。続きの通知は予約済みで、入れ直すと
        // いま鳴るはずの通知まで消えてしまう。足し直すのは画面を開いたとき（onActive）。
    }

    // 画面を開いたとき：閉じていた間の分を進め、先の通知を足し直す
    func onActive() {
        tick(Date(), haptic: false)
        rollDay()
        schedule()
        refreshPermission()
    }

    private func finishSegment() -> Mode {
        let m = s.mode
        if m == .work {
            s.done += 1
            rollDay()
            s.todaySets += 1
            s.todayMinutes += cfg.work
            return s.done % cfg.sets == 0 ? .long : .short
        }
        if m == .long { s.done = 0 }
        return .work
    }

    // MARK: 通知（アプリが閉じていても、区切りごとに手首に知らせる）

    private func askPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { [weak self] _, _ in
            Task { @MainActor in self?.refreshPermission() }
        }
    }

    private func refreshPermission() {
        UNUserNotificationCenter.current().getNotificationSettings { [weak self] st in
            let denied = st.authorizationStatus == .denied
            Task { @MainActor in self?.notiDenied = denied }
        }
    }

    private func schedule() {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        guard s.running, var t = s.end else { return }
        var mode = s.mode
        var done = s.done
        let now = Date()
        for i in 0..<40 {
            var title = "", body = ""
            var next: Mode
            if mode == .work {
                done += 1
                next = done % cfg.sets == 0 ? .long : .short
                title = "ワーク終了"
                body = "\(next.name) \(cfg.minutes(next))分（\((done - 1) % cfg.sets + 1)/\(cfg.sets)セット完了）"
            } else {
                if mode == .long { done = 0 }
                next = .work
                title = mode == .long ? "長い休憩おわり" : "休憩おわり"
                body = "次のワーク \(cfg.work)分"
            }
            let auto = next == .work ? cfg.autoWork : cfg.autoBreak
            if !auto { body += "。スタートを押してください" }
            let c = UNMutableNotificationContent()
            c.title = title
            c.body = body
            c.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, t.timeIntervalSince(now)), repeats: false)
            center.add(UNNotificationRequest(identifier: "pomo-\(i)", content: c, trigger: trigger))
            if !auto { break }
            mode = next
            t = t.addingTimeInterval(total(next))
        }
    }
}
