package index

import (
	"io"
	"os"
)

// mapFile reads the snapshot into memory: Windows cannot replace a file that
// is mapped, and the next snapshot is written over this one.
func mapFile(f *os.File, size int) ([]byte, error) {
	b := make([]byte, size)
	if _, err := f.ReadAt(b, 0); err != nil && err != io.EOF {
		return nil, err
	}
	return b, nil
}

func unmapFile([]byte) {}
