package main

import (
	"testing"
	"unsafe"
)

func TestTrayLayoutAMD64(t *testing.T) {
	if unsafe.Sizeof(iconData{}) != 976 || unsafe.Offsetof(iconData{}.Tip) != 40 {
		t.Fatal("NOTIFYICONDATAW layout")
	}
}
