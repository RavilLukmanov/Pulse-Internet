package main

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestShared(t *testing.T) {
	b, e := os.ReadFile("cases.json")
	if e != nil {
		t.Fatal(e)
	}
	var cases [][2]json.RawMessage
	if json.Unmarshal(b, &cases) != nil || len(cases) != 7 {
		t.Fatal("fixtures")
	}
	for _, c := range cases {
		var r Reading
		var want string
		values := []any{&r.Gateway, &r.DNS, &r.Web, &r.VPN}
		if json.Unmarshal(c[0], &values) != nil || json.Unmarshal(c[1], &want) != nil || r.kind() != want {
			t.Fatal(r, want)
		}
	}
	yes := true
	if (Reading{Gateway: &yes, DNS: 2}).kind() != "unknown" {
		t.Fatal("missing VPN")
	}
}
func TestHistory(t *testing.T) {
	dir := t.TempDir()
	for i := 0; i < 101; i++ {
		txt, e := appendHistory(dir, Reading{At: time.Unix(int64(i), 0).UTC(), Web: i % 2}, false)
		if e != nil || strings.Count(txt, "HTTPS") != min(i+1, 5) {
			t.Fatal(e)
		}
	}
	b, _ := os.ReadFile(filepath.Join(dir, "checks.json"))
	var rows []map[string]any
	if json.Unmarshal(b, &rows) != nil || len(rows) != 100 || len(rows[0]) != 5 {
		t.Fatal("history")
	}
}
