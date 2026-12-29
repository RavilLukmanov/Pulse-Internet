package main

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"
)

type day struct{ starts, seconds, failed, dns, silent, gaps int64 }

func daily(rows []Incident) string {
	days := map[int64]*day{}
	get := func(key int64) *day {
		if days[key] == nil {
			days[key] = &day{}
		}
		return days[key]
	}
	var previous int64
	offline := false
	for i := len(rows) - 1; i >= 0; i-- {
		r := rows[i]
		start, end := r.At.Unix(), r.At.Unix()
		if r.Since != nil {
			start = r.Since.Unix()
		}
		d := get(start / 86400)
		if r.Gap {
			d.gaps++
			offline = false
			continue
		}
		if r.Web != 0 {
			offline = false
			continue
		}
		d.failed++
		if r.DNS == 0 {
			d.dns++
		}
		if r.Gateway != nil && !*r.Gateway {
			d.silent++
		}
		if !offline {
			d.starts++
		} else {
			start = previous
		}
		for start < end {
			next := min(end, (start/86400+1)*86400)
			get(start / 86400).seconds += next - start
			start = next
		}
		previous = end
		offline = true
	}
	var keys []int64
	for k := range days {
		keys = append(keys, k)
	}
	sort.Slice(keys, func(i, j int) bool { return keys[i] < keys[j] })
	var out strings.Builder
	out.WriteString("date_utc,outage_starts,observed_seconds,failed_groups,no_dns_groups,silent_gateway_groups,gap_starts\n")
	for _, k := range keys {
		d := days[k]
		fmt.Fprintf(&out, "%s,%d,%d,%d,%d,%d,%d\n", time.Unix(k*86400, 0).UTC().Format("2006-01-02"), d.starts, d.seconds, d.failed, d.dns, d.silent, d.gaps)
	}
	return out.String()
}
func exportDaily(dir string) (string, error) {
	var rows []Incident
	b, e := os.ReadFile(filepath.Join(dir, "checks.json"))
	if e != nil {
		return "", e
	}
	if e = json.Unmarshal(b, &rows); e != nil {
		return "", e
	}
	f, e := os.CreateTemp(dir, "Pulse-*.csv")
	if e != nil {
		return "", e
	}
	_, e = f.WriteString(daily(rows))
	closeErr := f.Close()
	if e != nil {
		return "", e
	}
	return filepath.Base(f.Name()), closeErr
}
