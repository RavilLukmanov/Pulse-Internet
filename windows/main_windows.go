package main

import (
	"context"
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"syscall"
	"time"
	"unsafe"
)

// Only tri-state observations cross the process boundary.
const observe = `
$ErrorActionPreference='Stop'
$g=$null
$v=$null
try {
 $links=@(Get-NetAdapter -Physical | Where-Object Status -eq 'Up')
 $routes=@(Get-NetRoute -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0' | Where-Object { $links.InterfaceIndex -contains $_.InterfaceIndex })
 if ($routes.Count -eq 1) {
  $ip=$routes[0].NextHop
  if ($ip -match '^(10[.]|192[.]168[.]|172[.](1[6-9]|2[0-9]|3[01])[.])') {
   $best=@(Find-NetRoute -RemoteIPAddress $ip | Where-Object { $_.DestinationPrefix })
   if ($best.Count -eq 1 -and $best[0].InterfaceIndex -eq $routes[0].InterfaceIndex -and $best[0].NextHop -eq '0.0.0.0') {
    $ping=New-Object System.Net.NetworkInformation.Ping
    try {
     $status=$ping.Send([ipaddress]$ip,1200).Status
     if ($status -eq 'Success') {$g=$true}
     if ($status -eq 'TimedOut') {$g=$false}
    } finally {$ping.Dispose()}
   }
  }
 }
} catch {}
try {
 $userVpn=@(Get-VpnConnection | Where-Object ConnectionStatus -eq 'Connected')
 if ($userVpn.Count) {$v=$true}
 $allVpn=@(Get-VpnConnection -AllUserConnection | Where-Object ConnectionStatus -eq 'Connected')
 if ($allVpn.Count) {$v=$true}
 if ($null -eq $v -and @(Get-NetAdapter | Where-Object { $_.Status -eq 'Up' -and !$_.HardwareInterface }).Count -eq 0) {$v=$false}
} catch {}
@{Gateway=$g;VPN=$v} | ConvertTo-Json -Compress
`

func local(parent context.Context) Reading {
	ctx, cancel := context.WithTimeout(parent, 10*time.Second)
	defer cancel()
	root := os.Getenv("SystemRoot")
	if !filepath.IsAbs(root) {
		return Reading{}
	}
	c := exec.CommandContext(ctx, filepath.Join(root, "System32", "WindowsPowerShell", "v1.0", "powershell.exe"), "-NoLogo", "-NoProfile", "-NonInteractive", "-Command", observe)
	c.SysProcAttr = &syscall.SysProcAttr{HideWindow: true}
	b, err := c.Output()
	var s struct{ Gateway, VPN *bool }
	if err != nil || json.Unmarshal(b, &s) != nil {
		return Reading{}
	}
	return Reading{Gateway: s.Gateway, VPN: s.VPN}
}

func dialog(title, text string, flags uintptr) uintptr {
	p := syscall.NewLazyDLL("user32.dll").NewProc("MessageBoxW")
	t, _ := syscall.UTF16PtrFromString("Pulse Internet · " + title)
	b, _ := syscall.UTF16PtrFromString(text)
	result, _, _ := p.Call(0, uintptr(unsafe.Pointer(b)), uintptr(unsafe.Pointer(t)), flags)
	return result
}
func main() {
	if len(os.Args) == 2 && os.Args[1] == "--demo" {
		dialog("Демо без сети", "Вымышленные результаты\n\n"+(Reading{At: time.Now(), DNS: 2, Web: 2, Gateway: ptr(false)}).line()+"\n\nРоутер может блокировать ping при рабочей связи.", 0)
		return
	}
	hosts := []string{"example.com", "www.apple.com"}
	if len(os.Args) == 2 && os.Args[1] == "--ru" {
		hosts = []string{"ya.ru", "example.com"}
	}
	if dialog("Начать наблюдение?", "OK запускает проверки. Закройте окно мониторинга крестиком, чтобы остановить их. Обычно раз в минуту, при сбоях чаще. Меню по правому щелчку на значке в трее.\n\nПроверяем роутер, DNS и HTTPS к "+hosts[0]+" и "+hosts[1]+". Сайты увидят адрес выхода. Скорость не измеряется.\n\nНа ПК останутся до 100 событий без адресов и имён сетей.", 1|256) != 1 {
		return
	}
	window(hosts)
}
func ptr(v bool) *bool { return &v }
