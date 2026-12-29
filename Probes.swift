import Foundation
import Network

func run(_ path: String, _ args: [String]) async -> (Int32, String) {
    if Task.isCancelled { return (-1, "") }
    let p = Process(), pipe = Pipe()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return (-1, "") }
    let deadline = ContinuousClock.now + .seconds(3)
    while p.isRunning {
        if Task.isCancelled || ContinuousClock.now >= deadline {
            if p.isRunning { kill(p.processIdentifier, SIGKILL) }
            return (-1, "")
        }
        try? await Task.sleep(for: .milliseconds(40))
    }
    let data = pipe.fileHandleForReading.availableData
    return (p.terminationStatus, String(decoding: data, as: UTF8.self))
}

func route(_ host: String) async -> [String:String] {
    let out = await run("/sbin/route", ["-n","get",host]).1
    var fields = [String:String]()
    for line in out.components(separatedBy: "\n") {
        let pair = line.components(separatedBy: ": ")
        if pair.count == 2 { fields[pair[0].trimmingCharacters(in: .whitespaces)] = pair[1] }
    }
    return fields
}

func gateway(_ fields: [String:String]) async -> Bool? {
    guard let iface = fields["interface"], iface.hasPrefix("en"),
          let ip = fields["gateway"], inet_addr(ip) != INADDR_NONE else { return nil }
    let n = UInt32(bigEndian: inet_addr(ip))
    guard n >> 24 == 10 || n >> 20 == 0xac1 || n >> 16 == 0xc0a8,
          await route(ip)["interface"] == iface else { return nil }
    switch await run("/sbin/ping", ["-n","-c","1","-W","1000",ip]).0 {
    case 0: return true
    case 2: return false
    default: return nil
    }
}

func tunnel(_ name: String) -> Bool {
    name.range(of: #"^(utun|tun|tap|ppp|ipsec)[0-9]+$"#, options: .regularExpression) != nil
}

func probe(_ hosts: [String]) async -> Reading {
    let path = await route("default")
    let local = localPath(path)
    let router = await gateway(local)
    let (status, services) = await run("/usr/sbin/scutil", ["--nc","list"])
    var vpn = tunnel(path["interface"] ?? "") || services.contains("(Connected)")
    var dns = 0, web = 0
    for host in hosts {
        if Task.isCancelled { break }
        let (_, result) = await run("/usr/bin/dscacheutil", ["-q","host","-a","name",host])
        if let address = result.split(separator: "\n").first(where: { $0.contains("ip_address:") })?.split(separator: " ").last,
           IPv4Address(String(address)) != nil || IPv6Address(String(address)) != nil {
            dns += 1
            let iface = await route(String(address))["interface"]
            vpn = vpn || tunnel(iface ?? "")
        }
        if await accessible(host) { web += 1 }
    }
    return Reading(router: router, dns: dns, web: web, vpn: vpn || (status == 0 && !path.isEmpty) ? vpn : nil, wifi: wifiStatus(local["interface"]))
}

final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

func accessible(_ host: String) async -> Bool {
    guard !Task.isCancelled, let url = URL(string: "https://"+host+"/") else { return false }
    let config = URLSessionConfiguration.ephemeral
    config.urlCache = nil
    config.httpCookieStorage = nil
    config.urlCredentialStorage = nil
    config.timeoutIntervalForRequest = 4
    config.timeoutIntervalForResource = 6
    let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    var request = URLRequest(url: url)
    request.httpMethod = "HEAD"
    guard let (_, response) = try? await session.data(for: request),
          let http = response as? HTTPURLResponse else { return false }
    return (200..<400).contains(http.statusCode)
}

func missed(_ start: ContinuousClock.Instant, _ due: ContinuousClock.Instant?) -> Bool {
    guard let due else { return false }
    return start > due + .seconds(25)
}
func cadence(_ normal: Int, _ failures: Int) -> Int {
    (1...3).contains(failures) ? min(normal, 15 << (failures - 1)) : normal
}
func timingTests() {
    let due = ContinuousClock.now
    let start = due + .seconds(1)
    let finish = start + .seconds(31)
    precondition(missed(finish, due) && !missed(start, due))
    precondition(missed(due + .seconds(26), due))
    precondition((0...4).map { cadence(60,$0) } == [60,15,30,60,60])
    var history = History()
    history.add(samples[3], Date(timeIntervalSince1970: 100), gap: false)
    history.add(samples[3], Date(timeIntervalSince1970: 191), gap: missed(start, due))
    precondition(history.rows.count == 1 && history.rows[0].duration == "1 мин 31 с")
}
