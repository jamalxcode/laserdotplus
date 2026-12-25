//go:build !windows

package index

import (
	"os"

	"golang.org/x/sys/unix"
)

// mapFile maps the snapshot copy-on-write: the store's columns point into
// it, and a change copies the page, never touching the file.
func mapFile(f *os.File, size int) ([]byte, error) {
	return unix.Mmap(int(f.Fd()), 0, size, unix.PROT_READ|unix.PROT_WRITE, unix.MAP_PRIVATE)
}

func unmapFile(b []byte) { _ = unix.Munmap(b) }
