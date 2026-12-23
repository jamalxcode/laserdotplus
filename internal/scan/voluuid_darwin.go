//go:build darwin

package scan

import (
	"encoding/hex"
	"sync"
	"unsafe"

	"github.com/ebitengine/purego"
)

// volumeUUID is the volume's own UUID (getattrlist ATTR_VOL_UUID): set when
// the volume was formatted, so two drives with the same name, format and
// size still tell apart. "" when the file system has none.
func volumeUUID(mount string) string {
	uuidOnce.Do(func() {
		lib, err := purego.Dlopen("/usr/lib/libSystem.B.dylib", purego.RTLD_NOW|purego.RTLD_GLOBAL)
		if err != nil {
			return
		}
		if sym, err := purego.Dlsym(lib, "getattrlist"); err == nil {
			purego.RegisterFunc(&getattrlist, sym)
		}
	})
	if getattrlist == nil {
		return ""
	}
	const attrVolInfo, attrVolUUID = 0x80000000, 0x00040000
	req := attrList{bitmapCount: attrBitMapCount, volAttr: attrVolInfo | attrVolUUID}
	var buf [4 + 16]byte
	if getattrlist(mount, unsafe.Pointer(&req), unsafe.Pointer(&buf[0]), uintptr(len(buf)), 0) != 0 {
		return ""
	}
	id := buf[4:]
	if [16]byte(id) == [16]byte{} {
		return ""
	}
	return hex.EncodeToString(id)
}

var (
	uuidOnce    sync.Once
	getattrlist func(path string, list unsafe.Pointer, buf unsafe.Pointer, size uintptr, options uint32) int32
)
