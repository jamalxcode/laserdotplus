//go:build !darwin

package scan

// volumeUUID: macOS only; elsewhere drives are told apart by name, format
// and size.
func volumeUUID(string) string { return "" }
