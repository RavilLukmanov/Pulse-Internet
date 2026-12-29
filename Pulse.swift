import SwiftUI
import Network
import UniformTypeIdentifiers

let samples = [
    Reading(router: true, dns: 2, web: 2, vpn: false),
    Reading(router: false, dns: 0, web: 0, vpn: false),
    Reading(router: true, dns: 0, web: 0, vpn: false),
    Reading(router: true, dns: 2, web: 0, vpn: false),
    Reading(router: nil, dns: 2, web: 0, vpn: true),
    Reading(router: nil, dns: 2, web: 0, vpn: false),
    Reading(router: false, dns: 2, web: 1, vpn: true)
]

typealias Stored<T> = SwiftUI.State<T>
struct Dashboard: View {
    @Stored private var history = History()
    @Stored private var saved = History()
    @Stored private var warning = ""
    @Stored private var first = true
    @Stored private var due: ContinuousClock.Instant?
    @Stored private var task: Task<Void, Never>?
    @Stored private var paths: NWPathMonitor?
    @Stored private var lastPath: NWPath?
    @Stored private var pending = false
    @Stored private var changeQueued = false
    @Stored private var streak = 0
    @Stored private var regional = false
    var hosts: [String] { regional ? ["ya.ru","example.com"] : ["example.com","www.apple.com"] }
    @Stored private var unreadable = false
    var rows: [Event] { history.rows }
    @Stored private var active = false
    @Stored private var demo = false
    @Stored private var busy = false
    @Stored private var seconds = 60
    @Stored private var csv = false
    @Stored private var copied = false
    @Stored private var preview = false
    @Stored private var report = ""
    @Stored private var failed = false
    @Stored private var token = UUID()
    func stop() {
        token = UUID()
        paths?.cancel()
        paths = nil
        task?.cancel()
        busy = false
        active = false
    }
    func begin() {
        let id = token
        lastPath = nil
        changeQueued = false
        pending = false
        streak = 0
        due = nil
        let watcher = NWPathMonitor()
        paths = watcher
        watcher.pathUpdateHandler = { path in
            DispatchQueue.main.async {
                guard active, token == id else { return }
                defer { lastPath = path }
                guard let old = lastPath, old != path else { return }
                if busy { pending = true }
                else if !changeQueued { changeQueued = true; schedule(id, after: 1) }
            }
        }
        watcher.start(queue: .main)
        schedule(id, after: 0)
    }
    func schedule(_ id: UUID, after delay: Int) {
        task?.cancel()
        task = Task { @MainActor in
            if delay > 0 { try? await Task.sleep(for: .seconds(delay), clock: .continuous) }
            guard !Task.isCancelled, active, token == id else { return }
            changeQueued = false
            busy = true
            let started = ContinuousClock.now
            let gap = first || missed(started, due)
            let value = await probe(hosts)
            guard !Task.isCancelled, active, token == id else { return }
            busy = false
            history.add(value, Date(), gap: gap)
            first = false
            if !unreadable {
                do { try history.save(); warning = "" }
                catch { warning = "Не удалось записать историю" }
            }
            streak = value.web == 2 ? 0 : min(4, streak + 1)
            let wait = pending ? 1 : cadence(seconds, streak)
            pending = false
            due = ContinuousClock.now + .seconds(wait)
            schedule(id, after: wait)
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Label("Pulse Internet", systemImage: "waveform.path.ecg").font(.headline)
                Spacer()
                Text(demo ? "ДЕМО" : busy ? "Проверяем…" : active ? "Наблюдение" : "Проверки выключены").foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 10) {
                if let event = rows.first, let value = event.value {
                    Label(value.web == 2 ? "Оба сайта доступны" : value.web == 1 ? "Доступ ограничен" : "Оба сайта недоступны",
                          systemImage: value.web == 2 ? "checkmark.circle.fill" : "exclamationmark.triangle.fill").font(.title2.bold())
                    Text("Последний замер · " + event.end.formatted(date: .numeric, time: .standard)).font(.caption)
                    Text(value.web == 2 && value.router != true ? "Сайты открываются. Без ответа роутера нельзя оценить локальную сеть." : (value.web == 0 ? value.state.rawValue + ". " : "") + value.state.advice)
                } else {
                    Text(busy ? "Проверяем соединение…" : "Где пропала связь?").font(.title2.bold())
                    Text("«Начать» проверит связь с роутером, поиск адресов (DNS) и ответы двух сайтов (HTTPS). «Демо» работает без сети.")
                }
                if let value = rows.first?.value { Text(value.details).font(.callout.bold()) }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(18).background(Color.teal.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
            Text("Скорость не измеряется. \(hosts.joined(separator: " и ")) видят адрес выхода. На Mac остаются до 200 событий без адресов и названий сетей.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(active ? "Пауза" : "Начать") {
                    active.toggle()
                    token = UUID()
                    first = true
                    if demo { history = saved; demo = false }
                    if active { begin() } else { stop() }
                }.buttonStyle(.borderedProminent).disabled(busy && !active)
                Picker("Сайты", selection: $regional) { Text("Мир").tag(false); Text("РФ + мир").tag(true) }.labelsHidden().disabled(active)
                Picker("Интервал", selection: $seconds) {
                    ForEach([30,60,300], id: \.self) { Text("\($0) с").tag($0) }
                }.frame(width: 140)
                if !active && !busy {
                    Button(demo ? "Выйти из демо" : "Демо") {
                        if demo {
                            history = saved
                            demo = false
                            return
                        }
                        saved = history
                        history = History()
                        demo = true
                        for (i, sample) in [samples[0], samples[3], samples[3], samples[3], samples[0]].enumerated() { history.add(sample, Date(timeIntervalSince1970: 1700000000 + Double(i*60)), gap: false) }
                    }
                }
                Spacer()
                Button("Отчёт…") {
                    csv = false
                    copied = false
                    report = (demo ? "ДЕМО" : "Pulse Internet") + " • последние события · оценка приблизительная\n" + history.evidence
                    preview = true
                }.disabled(rows.isEmpty)
            }
            if !warning.isEmpty { Text(warning).foregroundColor(.orange) }
            HStack {
                Text("История · новые сверху").font(.headline)
                Spacer()
                ForEach(rows.prefix(12).reversed()) { event in
                    Circle().fill(event.value == nil ? Color.gray : event.value?.web == 2 ? .teal : .orange)
                        .frame(width: 9, height: 9).help(event.line)
                }
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(rows) { event in
                        Text(event.symptom + " · " + event.duration).bold()
                        Text(event.start.formatted(date: .numeric, time: .standard) + (event.start == event.end ? "" : " → " + event.end.formatted(date: .numeric, time: .standard))).font(.caption)
                        if let value = event.value { Text(value.details).foregroundStyle(.secondary) }
                        Divider()
                    }
                }
            }
        }.padding(18).frame(minWidth: 560, minHeight: 520)
        .onAppear {
            do { history = try History.load(); saved = history }
            catch { unreadable = true; warning = "История недоступна. Новые замеры только в памяти." }
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification)) { _ in
            if active {
                task?.cancel()
                busy = false
                first = true
                paths?.cancel()
                token = UUID()
            }
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in
            if active {
                task?.cancel()
                paths?.cancel()
                token = UUID()
                first = true
                begin()
            }
        }
        .onDisappear { stop() }
        .sheet(isPresented: $preview) {
            VStack(alignment: .leading) {
                Text("Проверьте время и выводы перед сохранением").font(.headline)
                Toggle("CSV за все сохранённые дни (UTC)", isOn: $csv)
                    .onChange(of: csv) { _ in copied = false }
                ScrollView { Text(csv ? history.csv : report).textSelection(.enabled) }
                HStack {
                    Button(copied ? "Скопировано" : "Скопировать") {
                        NSPasteboard.general.clearContents()
                        copied = NSPasteboard.general.setString(csv ? history.csv : report, forType: .string)
                    }
                    Button("Закрыть") { preview = false }
                    Button(csv ? "Сохранить CSV…" : "Сохранить TXT…") {
                        let panel = NSSavePanel()
                        panel.allowedContentTypes = csv ? [.commaSeparatedText] : [.plainText]
                        panel.nameFieldStringValue = csv ? (demo ? "Demo.csv" : "Pulse.csv") : "Pulse.txt"
                        if panel.runModal() == .OK, let url = panel.url {
                            do { try (csv ? history.csv : report).write(to: url, atomically: true, encoding: .utf8); preview = false }
                            catch { failed = true }
                        }
                    }
                }
            }.padding().frame(width: 490, height: 360).alert("Не удалось сохранить файл", isPresented: $failed) {}
        }
    }
}

@main struct PulseApp: App {
    init() {
        if CommandLine.arguments.contains("--test") {
            precondition(samples.map(\.state) == [.ok,.local,.dns,.wan,.unknown,.unknown,.partial])
            precondition(tunnel("utun2") && !tunnel("en0"))
            if CommandLine.arguments.contains("--isolated") { try! historyTests() }
            try! verifyCases()
            timingTests()
            dailyTests()
            print("Synthetic OK")
            exit(0)
        }
        if CommandLine.arguments.contains("--probe") {
            Task.detached { print(await probe(["example.com","www.apple.com"]).details); exit(0) }
            dispatchMain()
        }
    }
    var body: some Scene { Window("Pulse Internet", id: "pulse") { Dashboard() }.defaultSize(width: 560, height: 520) }
}
