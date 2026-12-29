package main

import (
	"syscall"
	"unsafe"
)

// NOTIFYICONDATAW for the supported amd64 ABI.
type iconData struct {
	Size                uint32
	Window              uintptr
	ID, Flags, Callback uint32
	Icon                uintptr
	Tip                 [128]uint16
	State, Mask         uint32
	Info                [256]uint16
	Timeout             uint32
	Title               [64]uint16
	InfoFlags           uint32
	GUID                [16]byte
	Balloon             uintptr
}

func installTray(win uintptr, dir string) func() {
	const callback = 0x8001
	notify := syscall.NewLazyDLL("shell32.dll").NewProc("Shell_NotifyIconW")
	icon, _, _ := ui.NewProc("LoadIconW").Call(0, 32512)
	data := iconData{Window: win, ID: 1, Flags: 7, Callback: callback, Icon: icon}
	data.Size = uint32(unsafe.Sizeof(data))
	copy(data.Tip[:], syscall.StringToUTF16("Pulse Internet · меню правой кнопкой"))
	send := func(action uintptr) bool {
		ok, _, _ := notify.Call(action, uintptr(unsafe.Pointer(&data)))
		return ok != 0
	}
	taskbar, _, _ := ui.NewProc("RegisterWindowMessageW").Call(uintptr(unsafe.Pointer(wide("TaskbarCreated"))))
	show := func() { ui.NewProc("ShowWindow").Call(win, 9); ui.NewProc("SetForegroundWindow").Call(win) }
	popup := func() {
		menu, _, _ := ui.NewProc("CreatePopupMenu").Call()
		defer ui.NewProc("DestroyMenu").Call(menu)
		for i, label := range []string{"Показать", "Скрыть", "Сохранить CSV", "Выход"} {
			ui.NewProc("AppendMenuW").Call(menu, 0, uintptr(i+1), uintptr(unsafe.Pointer(wide(label))))
		}
		var point struct{ X, Y int32 }
		ui.NewProc("GetCursorPos").Call(uintptr(unsafe.Pointer(&point)))
		ui.NewProc("SetForegroundWindow").Call(win)
		choice, _, _ := ui.NewProc("TrackPopupMenu").Call(menu, 0x102, uintptr(point.X), uintptr(point.Y), 0, win, 0)
		ui.NewProc("PostMessageW").Call(win, 0, 0, 0)
		switch choice {
		case 1:
			show()
		case 2:
			ui.NewProc("ShowWindow").Call(win, 0)
		case 3:
			name, err := exportDaily(dir)
			if err != nil {
				dialog("CSV", "Нет доступной истории или не удалось записать файл.", 0)
			} else {
				dialog("CSV", "Локальный файл в %LOCALAPPDATA%\\PulseInternetBeta\\"+name, 0)
			}
		case 4:
			ui.NewProc("PostMessageW").Call(win, 0x10, 0, 0)
		}
	}
	var old uintptr
	proc := syscall.NewCallback(func(hwnd, msg, w, l uintptr) uintptr {
		switch msg {
		case callback:
			if l == 0x205 {
				popup()
			} else if l == 0x202 {
				show()
			}
			return 0
		case taskbar:
			if !send(0) {
				show()
			}
			return 0
		case 2:
			send(2)
		}
		result, _, _ := ui.NewProc("CallWindowProcW").Call(old, hwnd, msg, w, l)
		return result
	})
	old, _, _ = ui.NewProc("SetWindowLongPtrW").Call(win, ^uintptr(3), proc)
	if old == 0 || !send(0) {
		dialog("Панель задач", "Значок недоступен. Мониторинг работает в окне.", 0)
	}
	return func() { send(2) }
}

func watchChanges(ch chan<- struct{}) func() {
	dll := syscall.NewLazyDLL("iphlpapi.dll")
	var handle uintptr
	cb := syscall.NewCallback(func(_, _row, _kind uintptr) uintptr {
		select {
		case ch <- struct{}{}:
		default:
		}
		return 0
	})
	code, _, _ := dll.NewProc("NotifyUnicastIpAddressChange").Call(0, cb, 0, 0, uintptr(unsafe.Pointer(&handle)))
	return func() {
		if code == 0 {
			dll.NewProc("CancelMibChangeNotify2").Call(handle)
		}
	}
}
