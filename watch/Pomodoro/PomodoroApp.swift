import SwiftUI

@main
struct PomodoroApp: App {
    @StateObject private var pomo = Pomo()
    var body: some Scene {
        WindowGroup {
            ContentView().environmentObject(pomo)
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var p: Pomo
    @Environment(\.scenePhase) private var phase

    @State private var page: Int = {
        #if DEBUG
        return Int(ProcessInfo.processInfo.environment["POMO_PAGE"] ?? "") ?? 0
        #else
        return 0
        #endif
    }()

    var body: some View {
        TabView(selection: $page) {
            TimerPage().tag(0)
                .containerBackground(p.s.mode.ground.gradient, for: .tabView)
            SettingsPage().tag(1)
                .containerBackground(Brand.navy.gradient, for: .tabView)
            TodayPage().tag(2)
                .containerBackground(Brand.navy.gradient, for: .tabView)
        }
        .tabViewStyle(.verticalPage)
        .onAppear {
            p.onActive()
            #if DEBUG
            if ProcessInfo.processInfo.environment["POMO_START"] != nil, !p.s.running { p.start() }
            #endif
        }
        .onChange(of: phase) { _, ph in
            if ph == .active { p.onActive() }
        }
    }
}

private func clock(_ sec: Double) -> String {
    let t = Int(sec.rounded(.up))
    return String(format: "%02d:%02d", t / 60, t % 60)
}

struct TimerPage: View {
    @EnvironmentObject var p: Pomo

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
            let r = p.remaining(ctx.date)
            VStack(spacing: 8) {
                GeometryReader { g in
                let ring = min(g.size.width, g.size.height)   // 輪の直径。小さい Watch では数字も縮める
                ZStack {
                    Circle().stroke(.white.opacity(0.18), lineWidth: 7)
                    Circle()
                        .trim(from: 0, to: p.progress(ctx.date))
                        .stroke(p.s.mode.color, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text(p.s.mode.name)
                            .font(.system(size: 13, weight: .heavy))
                            .foregroundStyle(p.s.mode == .work ? Brand.blue : .white)
                        Text(clock(r))
                            .font(.system(size: ring * 0.29, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(p.s.running && r <= 10 ? Brand.coral : .white)
                            .lineLimit(1)
                        Text(p.setLabel)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.75))
                    }
                }
                .frame(width: g.size.width, height: g.size.height)
                }
                .padding(.horizontal, 6)

                HStack(spacing: 10) {
                    small("arrow.counterclockwise", "リセット") { p.reset() }
                    Button { p.toggle() } label: {
                        Image(systemName: p.s.running ? "pause.fill" : "play.fill")
                            .font(.system(size: 22, weight: .bold))
                            .frame(width: 58, height: 40)
                            .background(Capsule().fill(.white))
                            .foregroundStyle(Brand.navy)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(p.s.running ? "一時停止" : (p.isFull ? "スタート" : "再開"))
                    small("forward.end.fill", "スキップ") { p.skip() }
                }
            }
            .onChange(of: ctx.date) { _, d in p.tick(d) }
        }
    }

    private func small(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .bold))
                .frame(width: 40, height: 40)
                .background(Circle().fill(.white.opacity(0.16)))
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

struct SettingsPage: View {
    @EnvironmentObject var p: Pomo

    var body: some View {
        List {
            if p.notiDenied {
                Text("通知がオフです。画面を閉じている間に知らせるには、iPhone の Watch アプリの「通知」でポモドーロをオンにしてください")
                    .font(.system(size: 13))
                    .foregroundStyle(Brand.coral)
            }
            Section {
                Stepper(value: $p.cfg.work, in: 1...180) { row("ワーク", "\(p.cfg.work)分") }
                Stepper(value: $p.cfg.short, in: 1...60) { row("休憩", "\(p.cfg.short)分") }
                Stepper(value: $p.cfg.sets, in: 1...12) { row("セット数", "\(p.cfg.sets)") }
                Stepper(value: $p.cfg.long, in: 1...90) { row("長い休憩", "\(p.cfg.long)分") }
            } header: {
                Text("1周 \(p.cfg.cycleMinutes)分")
            }
            Section("決まった組み合わせ") {
                preset(18, 2, 6, 15)
                preset(25, 5, 4, 15)
                preset(50, 10, 2, 30)
            }
            Section {
                Toggle("休憩を自動で始める", isOn: $p.cfg.autoBreak)
                Toggle("休憩の後のワークも自動", isOn: $p.cfg.autoWork)
            }
        }
    }

    private func row(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(name).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
            Text(value).font(.system(size: 20, weight: .bold, design: .rounded)).monospacedDigit()
        }
    }

    private func preset(_ w: Int, _ s: Int, _ n: Int, _ l: Int) -> some View {
        let on = p.cfg.work == w && p.cfg.short == s && p.cfg.sets == n && p.cfg.long == l
        return Button {
            p.applyPreset(work: w, short: s, sets: n, long: l)
        } label: {
            HStack {
                Text("\(w)分＋\(s)分 ×\(n)")
                Spacer()
                if on { Image(systemName: "checkmark").foregroundStyle(Brand.blue) }
            }
        }
    }
}

struct TodayPage: View {
    @EnvironmentObject var p: Pomo

    var body: some View {
        VStack(spacing: 4) {
            Text("今日")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white.opacity(0.75))
            Text("\(p.s.todaySets)")
                .font(.system(size: 64, weight: .bold, design: .rounded))
                .foregroundStyle(Brand.coral)
            Text("セット・ワーク \(p.s.todayMinutes)分")
                .font(.system(size: 14, weight: .semibold))
        }
    }
}
