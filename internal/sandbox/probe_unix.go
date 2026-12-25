//go:build !windows

package sandbox

import (
	"errors"

	"golang.org/x/sys/unix"
)

// IsEnforced probes whether the OS refuses this process network access:
// an IPv4 UDP socket is created and connected to the loopback discard
// port. Connecting a UDP socket sends nothing, so the probe never produces
// traffic either way.
func IsEnforced() bool {
	fd, err := unix.Socket(unix.AF_INET, unix.SOCK_DGRAM, 0)
	if err != nil {
		return errors.Is(err, unix.EACCES) || errors.Is(err, unix.EPERM)
	}
	defer unix.Close(fd)
	err = unix.Connect(fd, &unix.SockaddrInet4{Port: 9, Addr: [4]byte{127, 0, 0, 1}})
	return errors.Is(err, unix.EACCES) || errors.Is(err, unix.EPERM)
}
