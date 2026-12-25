package scan

import (
	"os"
	"syscall"
)

// changedOf: Windows has no inode change time; the last write stands in.
func changedOf(fi os.FileInfo) int64 {
	if d, ok := fi.Sys().(*syscall.Win32FileAttributeData); ok {
		return d.LastWriteTime.Nanoseconds() / 1e9
	}
	return fi.ModTime().Unix()
}

// platformTimes: macOS only.
func platformTimes(string) (opened, added int64) { return 0, 0 }
