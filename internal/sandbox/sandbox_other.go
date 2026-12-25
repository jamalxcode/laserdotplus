//go:build !linux && !darwin && !windows

package sandbox

import "errors"

func denyNetwork(string) (Enforcement, error) {
	return 0, errors.New("unsupported platform")
}
