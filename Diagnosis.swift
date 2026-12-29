import Foundation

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
        case .unknown: return "Недостаточно данных о маршруте или VPN. Сравните с другим устройством."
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
        if router == nil { return .unknown }
        if vpn == true { return .vpn }
        return router == true && vpn != nil ? .wan : .unknown
    }
    var details: String {
        let link = router.map { $0 ? "отвечает" : "нет ответа" } ?? "нет данных"
        let radio = wifi.map { $0 ? "вкл." : "выкл." } ?? "нет данных"
        return "Wi-Fi · \(radio)    Роутер · \(link)     DNS · \(dns)/2     HTTPS · \(web)/2     VPN · \(vpn.map { $0 ? "есть признаки" : "не выявлен" } ?? "нет данных")"
    }
}

private struct Fixture: Decodable {
    let reading: Reading
    let expected: String
    init(from decoder: Decoder) throws {
        var row = try decoder.unkeyedContainer()
        var values = try row.nestedUnkeyedContainer()
        reading = Reading(router: try values.decodeIfPresent(Bool.self),
                          dns: try values.decode(Int.self), web: try values.decode(Int.self),
                          vpn: try values.decodeIfPresent(Bool.self))
        expected = try row.decode(String.self)
    }
}
func verifyCases() throws {
    let file = Bundle.main.url(forResource: "cases", withExtension: "json")!
    let cases = try JSONDecoder().decode([Fixture].self, from: Data(contentsOf: file))
    precondition(cases.count >= 14)
    for c in cases {
        let key = c.reading.state == .local ? "lan" : String(describing: c.reading.state)
        precondition(key == c.expected, "Expected \(c.expected), got \(key)")
    }
    print("Shared cases:", cases.count)
}
