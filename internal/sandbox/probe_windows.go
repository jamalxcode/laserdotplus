package sandbox

import (
	"errors"

	"golang.org/x/sys/windows"
)

// IsEnforced probes whether Windows refuses this process network access:
// an empty UDP datagram to 192.0.2.1 (TEST-NET-1, reserved for
// documentation and never routed) is refused by the firewall when its
// rule is in force. If the rule is missing the datagram goes nowhere.
func IsEnforced() bool {
	var d windows.WSAData
	if windows.WSAStartup(0x202, &d) != nil {
		return false
	}
	defer windows.WSACleanup()
	fd, err := windows.Socket(windows.AF_INET, windows.SOCK_DGRAM, windows.IPPROTO_UDP)
	if err != nil {
		return errors.Is(err, windows.WSAEACCES)
	}
	defer windows.Closesocket(fd)
	err = windows.Sendto(fd, nil, 0, &windows.SockaddrInet4{Port: 9, Addr: [4]byte{192, 0, 2, 1}})
	return errors.Is(err, windows.WSAEACCES)
}
