package sandbox

import (
	"errors"
	"time"

	"golang.org/x/sys/windows"
)

// IsEnforced probes whether Windows refuses this process network access: a
// TCP connection to 192.0.2.1 (TEST-NET-1, reserved for documentation and
// never routed) is refused at once by the firewall when its rule is in
// force. Without the rule the attempt goes nowhere and is given up after
// two seconds. (A UDP datagram is not refused synchronously, so cannot be
// the probe.)
func IsEnforced() bool {
	var d windows.WSAData
	if windows.WSAStartup(0x202, &d) != nil {
		return false
	}
	defer windows.WSACleanup()
	fd, err := windows.Socket(windows.AF_INET, windows.SOCK_STREAM, windows.IPPROTO_TCP)
	if err != nil {
		return errors.Is(err, windows.WSAEACCES)
	}
	done := make(chan error, 1)
	go func() { done <- windows.Connect(fd, &windows.SockaddrInet4{Port: 9, Addr: [4]byte{192, 0, 2, 1}}) }()
	select {
	case err = <-done:
		windows.Closesocket(fd)
		return errors.Is(err, windows.WSAEACCES)
	case <-time.After(2 * time.Second):
		windows.Closesocket(fd) // ends the attempt
		<-done
		return false
	}
}
