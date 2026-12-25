package scan

import (
	"os"
	"syscall"
)

type stat struct {
	inode, dev, nlink uint64
	created           int64
	dataless          bool
}

// statOf: Windows keeps the creation time in the directory entry; the file
// ID and link count need the file opened, which the walk does not do (a
// handle per file is slow on Windows), so they stay 0 and 1.
func statOf(_ string, info os.FileInfo) stat {
	s := stat{nlink: 1}
	if d, ok := info.Sys().(*syscall.Win32FileAttributeData); ok {
		s.created = d.CreationTime.Nanoseconds() / 1e9
		// Cloud placeholders (OneDrive "online-only"): reading would download.
		const recallOnOpen, recallOnData, offline = 0x40000, 0x400000, 0x1000
		s.dataless = d.FileAttributes&(recallOnOpen|recallOnData|offline) != 0
	}
	return s
}

// devOf: no device numbers on Windows; drives are told apart by letter.
func devOf(os.FileInfo) uint64 { return 0 }
