//go:build !windows

package media

import "os"

// OpenRead opens a person's file to read it.
func OpenRead(path string) (*os.File, error) { return os.Open(path) }
