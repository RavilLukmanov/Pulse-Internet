package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"time"
)

type Reading struct {
	At           time.Time
	Gateway, VPN *bool
	DNS, Web     int
}

func (r Reading) kind() string {
	switch {
	case r.Web == 2:
		return "ok"
	case r.Web == 1:
		return "partial"
	case r.Gateway != nil && !*r.Gateway:
		return "lan"
	case r.DNS == 0:
		return "dns"
	case r.Gateway == nil || r.VPN == nil:
		return "unknown"
	case *r.VPN:
		return "vpn"
	default:
		return "wan"
	}
}

var labels = map[string]string{
	"ok":      "Оба сайта ответили",
	"partial": "Ответил один сайт. Возможна блокировка или сбой сайта",
	"lan":     "Нет ответа от роутера и сайтов. Проверьте локальную сеть",
	"dns":     "Не получены адреса сайтов. Возможен сбой DNS или обрыв",
	"vpn":     "Возможна проблема VPN или внешнего соединения",
	"wan":     "Возможен сбой у провайдера или фильтрация",
	"unknown": "Сайты не ответили. Причина не определена",
}

func signal(b *bool, yes, no string) string {
	if b == nil {
		return "нет данных"
	}
	if *b {
		return yes
	}
	return no
}
func (r Reading) line() string {
	return fmt.Sprintf("%s   %s\nРоутер — %s  •  VPN — %s  •  DNS %d/2  •  HTTPS %d/2", r.At.Local().Format("02.01.2006 15:04:05"), labels[r.kind()], signal(r.Gateway, "отвечает", "нет ответа"), signal(r.VPN, "есть признаки", "не выявлен"), r.DNS, r.Web)
}
func probe(parent context.Context, r Reading) Reading {
	client := probeClient()
	for _, host := range []string{"example.com", "www.apple.com"} {
		ctx, cancel := context.WithTimeout(parent, 4*time.Second)
		ips, err := net.DefaultResolver.LookupHost(ctx, host)
		cancel()
		if err == nil && len(ips) > 0 {
			r.DNS++
		}
		req, _ := http.NewRequestWithContext(parent, "HEAD", "https://"+host+"/", nil)
		resp, err := client.Do(req)
		if err == nil {
			if resp.StatusCode >= 200 && resp.StatusCode < 400 {
				r.Web++
			}
			resp.Body.Close()
		}
	}
	r.At = time.Now().UTC()
	return r
}

type Incident struct {
	Reading
	Since    *time.Time `json:",omitempty"`
	Recovery bool       `json:",omitempty"`
	Gap      bool       `json:",omitempty"`
}

func (i Incident) summary() string {
	if i.Gap && i.Since != nil {
		return i.Since.Local().Format("02.01 15:04:05") + " → " + i.At.Local().Format("02.01 15:04:05") + "   Нет замеров (пауза или задержка)"
	}
	text := i.line()
	if i.Recovery {
		text = "Связь восстановлена · " + text
	}
	if i.Since != nil {
		text += " · период " + i.At.Sub(*i.Since).Round(time.Second).String()
	}
	return text
}
func update(rows []Incident, r Reading, restart bool) []Incident {
	item := Incident{Reading: r}
	if len(rows) > 0 {
		prev := rows[0]
		delta := r.At.Sub(prev.At)
		if restart || delta > 100*time.Second || delta <= 0 {
			if delta > 0 {
				rows = append([]Incident{{Since: &prev.At, Reading: Reading{At: r.At}, Gap: true}}, rows...)
			}
		} else if prev.DNS == r.DNS && prev.Web == r.Web && prev.kind() == r.kind() && signal(prev.Gateway, "1", "0") == signal(r.Gateway, "1", "0") && signal(prev.VPN, "1", "0") == signal(r.VPN, "1", "0") {
			item.Since = prev.Since
			if item.Since == nil {
				item.Since = &prev.At
			}
			item.Recovery = prev.Recovery
			rows = rows[1:]
		} else {
			item.Recovery = prev.Web < 2 && r.Web == 2
		}
	}
	rows = append([]Incident{item}, rows...)
	return rows[:min(len(rows), 100)]
}
func appendHistory(dir string, r Reading, restart bool) (string, error) {
	if !filepath.IsAbs(dir) {
		return "", fmt.Errorf("missing local folder")
	}
	if err := os.MkdirAll(dir, 0700); err != nil {
		return "", err
	}
	path := filepath.Join(dir, "checks.json")
	var rows []Incident
	data, err := os.ReadFile(path)
	if err == nil {
		if err = json.Unmarshal(data, &rows); err != nil {
			return "", err
		}
	} else if !os.IsNotExist(err) {
		return "", err
	}
	rows = update(rows, r, restart)
	if len(rows) > 100 {
		rows = rows[:100]
	}
	data, err = json.Marshal(rows)
	if err != nil {
		return "", err
	}
	f, err := os.CreateTemp(dir, "checks-")
	if err != nil {
		return "", err
	}
	defer os.Remove(f.Name())
	_, err = f.Write(data)
	closeErr := f.Close()
	if err != nil {
		return "", err
	}
	if closeErr != nil {
		return "", closeErr
	}
	if err = os.Rename(f.Name(), path); err != nil {
		return "", err
	}
	var lines []string
	for _, v := range rows[:min(5, len(rows))] {
		lines = append(lines, v.summary())
	}
	return strings.Join(lines, "\n\n"), nil
}

func probeClient() *http.Client {
	tr := http.DefaultTransport.(*http.Transport).Clone()
	tr.DisableKeepAlives = true
	tr.ForceAttemptHTTP2 = false
	return &http.Client{Transport: tr, Timeout: 5 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
}
