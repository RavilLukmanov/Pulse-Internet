import SwiftUI
import UniformTypeIdentifiers

func run(_ path: String, _ args: [String]) -> (Int32, String) {
    let p = Process(), pipe = Pipe()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return (-1, "") }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus, String(decoding: data, as: UTF8.self))
}

func route(_ host: String) -> [String:String] {
    let out = run("/sbin/route", ["-n","get",host]).1
    var fields = [String:String]()
    for line in out.components(separatedBy: "\n") {
        let pair = line.components(separatedBy: ": ")
        if pair.count == 2 { fields[pair[0].trimmingCharacters(in: .whitespaces)] = pair[1] }
    }
    return fields
}

func gateway(_ fields: [String:String]) -> Bool? {
    guard let iface = fields["interface"], iface.hasPrefix("en"),
          let ip = fields["gateway"], inet_addr(ip) != INADDR_NONE else { return nil }
    let n = UInt32(bigEndian: inet_addr(ip))
    guard n >> 24 == 10 || n >> 20 == 0xac1 || n >> 16 == 0xc0a8,
          route(ip)["interface"] == iface else { return nil }
    switch run("/sbin/ping", ["-n","-c","1","-W","1000",ip]).0 {
    case 0: return true
    case 2: return false
    default: return nil
    }
}

func tunnel(_ name: String) -> Bool {
    name.range(of: #"^(utun|tun|tap|ppp|ipsec)[0-9]+$"#, options: .regularExpression) != nil
}

enum State: String {
    case ok = "Оба сайта доступны"
    case partial = "Доступен один из двух сайтов"
    case local = "Возможен сбой Wi-Fi или роутера"
    case dns = "Не удалось получить адреса сайтов"
    case vpn = "Возможен сбой VPN"
    case wan = "Возможен сбой у провайдера"
    case unknown = "Сайты не отвечают"
    var advice: String {
        switch self {
        case .ok: return "Если отдельный сайт не открывается, проверьте его на другом устройстве."
        case .partial: return "Причина может быть на стороне одного сайта или в фильтрации трафика."
        case .local: return "Проверьте связь на другом устройстве. Роутер может просто блокировать ping."
        case .dns: return "Возможны сбой DNS или общий обрыв. Сравните с другим устройством."
        case .vpn: return "Проверьте статус VPN. Туннель сам по себе не доказывает причину сбоя."
        case .wan: return "Роутер отвечает. Проверьте индикатор WAN. Фильтрация тоже возможна."
        case .unknown: return "Нет надёжных данных о роутере. Сравните с другим устройством."
        }
    }
}

struct Reading: Equatable, Codable {
    let router: Bool?
    let dns, web: Int
    let vpn: Bool?
    var wifi: Bool? = nil
    var state: State {
        if web > 0 { return web == 2 ? .ok : .partial }
        if router == false { return .local }
        if dns == 0 { return .dns }
        if vpn == true { return .vpn }
        return router == true && vpn != nil ? .wan : .unknown
    }
    var details: String {
        let link = router.map { $0 ? "отвечает" : "нет ответа" } ?? "нет данных"
        let radio = wifi.map { $0 ? "вкл." : "выкл." } ?? "нет данных"
        return "Wi-Fi · \(radio)    Роутер · \(link)     DNS · \(dns)/2     HTTPS · \(web)/2     VPN · \(vpn.map { $0 ? "есть признаки" : "не выявлен" } ?? "нет данных")"
    }
}

func probe() -> Reading {
    let path = route("default")
    let local = localPath(path)
    let router = gateway(local)
    let (status, services) = run("/usr/sbin/scutil", ["--nc","list"])
    var vpn = tunnel(path["interface"] ?? "") || services.contains("(Connected)")
    var dns = 0, web = 0
    for host in ["example.com","www.apple.com"] {
        var result: UnsafeMutablePointer<addrinfo>?
        if getaddrinfo(host, nil, nil, &result) == 0, let first = result {
            dns += 1
            defer { freeaddrinfo(first) }
            var buf = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(first.pointee.ai_addr, first.pointee.ai_addrlen, &buf, socklen_t(buf.count), nil, 0, NI_NUMERICHOST) == 0 {
                vpn = vpn || tunnel(route(String(cString: buf))["interface"] ?? "")
            }
        }
        if run("/usr/bin/curl", ["-q","-fsSI","--max-time","5","-o","/dev/null","https://" + host]).0 == 0 { web += 1 }
    }
    return Reading(router: router, dns: dns, web: web, vpn: vpn || (status == 0 && !path.isEmpty) ? vpn : nil, wifi: wifiStatus(local["interface"]))
}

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
    @Stored private var due = Date()
    @Stored private var unreadable = false
    var rows: [Event] { history.rows }
    @Stored private var active = false
    @Stored private var demo = false
    @Stored private var busy = false
    @Stored private var seconds = 60
    @Stored private var copied = false
    @Stored private var preview = false
    @Stored private var report = ""
    @Stored private var failed = false
    @Stored private var token = UUID()
    func check(_ id: UUID) {
        guard active && token == id else { return }
        busy = true
        DispatchQueue.global(qos: .utility).async {
            let value = probe()
            DispatchQueue.main.async {
                busy = false
                guard active && token == id else { return }
                let now = Date()
                history.add(value, now, gap: first || now.timeIntervalSince(due) > 25)
                first = false
                due = now + Double(seconds)
                if !unreadable {
                    do { try history.save(); warning = "" }
                    catch { warning = "Не удалось записать историю" }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(seconds)) { check(id) }
            }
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
            Text("Скорость не измеряется. example.com и www.apple.com видят адрес выхода. На Mac остаются до 200 событий без адресов и названий сетей.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(active ? "Пауза" : "Начать") {
                    active.toggle()
                    token = UUID()
                    first = true
                    if demo { history = saved; demo = false }
                    if active { check(token) }
                }.buttonStyle(.borderedProminent).disabled(busy && !active)
                Picker("Интервал", selection: $seconds) {
                    ForEach([30,60,300], id: \.self) { Text("\($0) с").tag($0) }
                }.frame(width: 160)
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
        .onDisappear { active = false; token = UUID() }
        .sheet(isPresented: $preview) {
            VStack(alignment: .leading) {
                Text("Проверьте время и выводы перед сохранением").font(.headline)
                ScrollView { Text(report).textSelection(.enabled) }
                HStack {
                    Button(copied ? "Скопировано" : "Скопировать") {
                        NSPasteboard.general.clearContents()
                        copied = NSPasteboard.general.setString(report, forType: .string)
                    }
                    Button("Закрыть") { preview = false }
                    Button("Сохранить TXT…") {
                        let panel = NSSavePanel()
                        panel.allowedContentTypes = [.plainText]
                        panel.nameFieldStringValue = "Pulse.txt"
                        if panel.runModal() == .OK, let url = panel.url {
                            do { try report.write(to: url, atomically: true, encoding: .utf8); preview = false }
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
            precondition(samples.map(\.state) == [.ok,.local,.dns,.wan,.vpn,.unknown,.partial])
            precondition(tunnel("utun2") && !tunnel("en0"))
            if CommandLine.arguments.contains("--isolated") { try! historyTests() }
            print("Synthetic OK")
            exit(0)
        }
        if CommandLine.arguments.contains("--probe") {
            print(probe().details)
            exit(0)
        }
    }
    var body: some Scene { Window("Pulse Internet", id: "pulse") { Dashboard() }.defaultSize(width: 560, height: 520) }
}
