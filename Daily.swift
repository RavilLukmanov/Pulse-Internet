import Foundation

private struct Day {
    var starts = 0, seconds = 0, gaps = 0, dns = 0, silent = 0, failed = 0
}

extension History {
    // UTC boundaries make both native exports independent of the machine timezone.
    var csv: String {
        var days = [Int: Day]()
        var previous: Int?
        for event in rows.reversed() {
            let start = Int(event.start.timeIntervalSince1970)
            let end = Int(event.end.timeIntervalSince1970)
            let day = start / 86400
            days[day, default: Day()].starts += 0
            guard let value = event.value else {
                days[day]!.gaps += 1
                previous = nil
                continue
            }
            guard value.web == 0 else { previous = nil; continue }
            if previous == nil { days[day]!.starts += 1 }
            days[day]!.failed += 1
            if value.dns == 0 { days[day]!.dns += 1 }
            if value.router == false { days[day]!.silent += 1 }
            var cursor = previous ?? start
            while cursor < end {
                let bucket = cursor / 86400
                let next = min(end, (bucket + 1) * 86400)
                days[bucket, default: Day()].seconds += next - cursor
                cursor = next
            }
            previous = end
        }
        var text = "date_utc,outage_starts,observed_seconds,failed_groups,no_dns_groups,silent_gateway_groups,gap_starts\n"
        for key in days.keys.sorted() {
            let date = ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: Double(key)*86400)).prefix(10)
            let d = days[key]!
            text += "\(date),\(d.starts),\(d.seconds),\(d.failed),\(d.dns),\(d.silent),\(d.gaps)\n"
        }
        return text
    }
}
func dailyTests() {
    var h = History()
    for (t, index, gap) in [(86390,1,false),(86410,3,false),(86420,0,false),(86500,3,true)] {
        h.add(samples[index], Date(timeIntervalSince1970: Double(t)), gap: gap)
    }
    precondition(h.csv.contains("1970-01-01,1,10,1,1,1,0"))
    precondition(h.csv.contains("1970-01-02,1,10,2,0,0,1"))
}
