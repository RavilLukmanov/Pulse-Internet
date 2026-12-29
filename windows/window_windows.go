package main

import (
	"context"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"syscall"
	"time"
	"unsafe"
)

var ui = syscall.NewLazyDLL("user32.dll")

func wide(s string) *uint16 { p, _ := syscall.UTF16PtrFromString(s); return p }
func window(hosts []string) {
	runtime.LockOSThread()
	defer runtime.UnlockOSThread()
	lock, _, err := syscall.NewLazyDLL("kernel32.dll").NewProc("CreateMutexW").Call(0, 0, uintptr(unsafe.Pointer(wide("Local\\PulseInternetBetaMonitor"))))
	if lock != 0 {
		defer syscall.CloseHandle(syscall.Handle(lock))
	}
	if lock == 0 || err == syscall.ERROR_ALREADY_EXISTS {
		dialog("Запуск", "Не удалось начать наблюдение. Проверьте, не открыто ли другое окно.", 0)
		return
	}
	create := ui.NewProc("CreateWindowExW")
	win, _, _ := create.Call(0, uintptr(unsafe.Pointer(wide("STATIC"))), uintptr(unsafe.Pointer(wide("Pulse Internet · Закройте окно для остановки"))), 0x10ca0000, 0x80000000, 0, 760, 465, 0, 0, 0, 0)
	if win == 0 {
		dialog("Ошибка", "Не удалось открыть окно.", 0)
		return
	}
	edit, _, _ := create.Call(0, uintptr(unsafe.Pointer(wide("EDIT"))), uintptr(unsafe.Pointer(wide("Проверяем соединение…"))), 0x50200844, 10, 10, 720, 395, win, 0, 0, 0)
	timer, _, _ := ui.NewProc("SetTimer").Call(win, 1, 500, 0)
	if edit == 0 || timer == 0 {
		ui.NewProc("DestroyWindow").Call(win)
		dialog("Ошибка", "Не удалось запустить монитор.", 0)
		return
	}
	ctx, stop := context.WithCancel(context.Background())
	done := make(chan struct{})
	updates := make(chan string, 1)
	dir := filepath.Join(os.Getenv("LOCALAPPDATA"), "PulseInternetBeta")
	removeTray := installTray(win, dir)
	defer removeTray()
	changes := make(chan struct{}, 1)
	unsubscribe := watchChanges(changes)
	defer unsubscribe()
	go func() {
		defer close(done)
		monitorChanges(ctx, time.Minute, 32*time.Second, func(c context.Context) Reading { return probe(c, local(c), hosts) }, func(r Reading, restart bool) {
			text, e := appendHistory(dir, r, restart)
			if e != nil {
				text = r.line() + "\nИстория не сохранена."
			}
			select {
			case updates <- text:
			case <-ctx.Done():
			}
		}, changes)
	}()
	var msg struct {
		Window  uintptr
		ID      uint32
		W, L    uintptr
		Time    uint32
		X, Y    int32
		Private uint32
	}
	get := ui.NewProc("GetMessageW")
	dispatch := ui.NewProc("DispatchMessageW")
	for {
		n, _, _ := get.Call(uintptr(unsafe.Pointer(&msg)), 0, 0, 0)
		if int32(n) <= 0 {
			break
		}
		if msg.ID == 0x100 && msg.W == 65 && msg.Window == edit {
			if key, _, _ := ui.NewProc("GetKeyState").Call(17); key&0x8000 != 0 {
				ui.NewProc("SendMessageW").Call(edit, 0xb1, 0, ^uintptr(0))
				continue
			}
		}
		if msg.ID == 0x113 {
			select {
			case result := <-updates:
				text := "Наблюдение · 15–60 с, при смене сети раньше. Для остановки закройте окно.\r\nПоследние события сверху · Ctrl+A и Ctrl+C для копирования.\r\n\r\n" + strings.ReplaceAll(result, "\n", "\r\n") + "\r\n\r\nРоутер может блокировать ping. VPN виден не всегда."
				ui.NewProc("SetWindowTextW").Call(edit, uintptr(unsafe.Pointer(wide(text))))
			default:
			}
		}
		ui.NewProc("TranslateMessage").Call(uintptr(unsafe.Pointer(&msg)))
		dispatch.Call(uintptr(unsafe.Pointer(&msg)))
		if alive, _, _ := ui.NewProc("IsWindow").Call(win); alive == 0 {
			break
		}
	}
	stop()
	<-done
}
