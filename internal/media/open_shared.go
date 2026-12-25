package media

import "io"

// readAll reads a whole file through OpenRead.
func readAll(path string) ([]byte, error) {
	f, err := OpenRead(path)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	return io.ReadAll(f)
}
