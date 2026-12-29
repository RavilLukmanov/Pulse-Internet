package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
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
	if json.Unmarshal(b, &cases) != nil || len(cases) < 14 {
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
func TestFreshTLS(t *testing.T) {
	addresses := make(chan string, 2)
	srv := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { addresses <- r.RemoteAddr }))
	defer srv.Close()
	c := probeClient()
	c.Transport.(*http.Transport).TLSClientConfig = srv.Client().Transport.(*http.Transport).TLSClientConfig.Clone()
	for i := 0; i < 2; i++ {
		resp, e := c.Head(srv.URL)
		if e != nil {
			t.Fatal(e)
		}
		resp.Body.Close()
	}
	if <-addresses == <-addresses {
		t.Fatal("TLS connection reused")
	}
}

func TestDaily(t *testing.T) {
	no := false
	rows := update(nil, Reading{At: time.Unix(86390, 0), Gateway: &no}, false)
	rows = update(rows, Reading{At: time.Unix(86410, 0), DNS: 2}, false)
	rows = update(rows, Reading{At: time.Unix(86420, 0), Web: 2}, false)
	rows = update(rows, Reading{At: time.Unix(86500, 0), DNS: 2}, true)
	out := daily(rows)
	if !strings.Contains(out, "1970-01-01,1,10,1,1,1,0") || !strings.Contains(out, "1970-01-02,1,10,2,0,0,1") {
		t.Fatal(out)
	}
}
