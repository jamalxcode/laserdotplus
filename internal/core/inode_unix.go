//go:build !windows

package core

import (
	"os"
	"syscall"
)

// fileInode is the file's inode number (0: not known).
func fileInode(fi os.FileInfo) uint64 {
	if st, ok := fi.Sys().(*syscall.Stat_t); ok {
		return uint64(st.Ino)
	}
	return 0
}
