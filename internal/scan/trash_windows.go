package scan

import (
	"errors"
	"syscall"
	"unsafe"

	"golang.org/x/sys/windows"
)

var (
	shell32         = windows.NewLazySystemDLL("shell32.dll")
	shFileOperation = shell32.NewProc("SHFileOperationW")
)

type shFileOpStruct struct {
	hwnd                  uintptr
	wFunc                 uint32
	pFrom, pTo            *uint16
	fFlags                uint16
	fAnyOperationsAborted int32
	hNameMappings         uintptr
	lpszProgressTitle     *uint16
}

// trash: the Recycle Bin (undoable from it), without any dialog. Windows
// chooses the name inside the bin, so the returned path is "".
func trash(path string) (string, error) {
	const foDelete, fofSilent, fofNoConfirmation, fofAllowUndo, fofNoErrorUI = 3, 0x4, 0x10, 0x40, 0x400
	from, err := syscall.UTF16FromString(path)
	if err != nil {
		return "", err
	}
	from = append(from, 0) // a double-NUL-terminated list
	op := shFileOpStruct{wFunc: foDelete, pFrom: &from[0], fFlags: fofSilent | fofNoConfirmation | fofAllowUndo | fofNoErrorUI}
	r, _, _ := shFileOperation.Call(uintptr(unsafe.Pointer(&op)))
	if r != 0 {
		return "", errors.New("could not move to the Recycle Bin: " + windows.Errno(r).Error())
	}
	if op.fAnyOperationsAborted != 0 {
		return "", errors.New("moving to the Recycle Bin was cancelled")
	}
	return "", nil
}
