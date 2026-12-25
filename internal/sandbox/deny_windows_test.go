package sandbox

// Privacy gate on Windows (spec §7.1, §15.5): with the installer's firewall
// rules for the program, DenyNetwork succeeds and a connection out is
// refused; without them DenyNetwork refuses to go on. The test adds the
// rules for its own binary (it needs administrator rights, which CI has)
// and removes them after.

import (
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"

	"golang.org/x/sys/windows"
)

const winRoleEnv = "LASERDOT_SANDBOX_WIN_ROLE"

// tcpOut tries to connect to 192.0.2.1 (TEST-NET-1, never routed).
func tcpOut() string {
	var d windows.WSAData
	if windows.WSAStartup(0x202, &d) != nil {
		return "no winsock"
	}
	defer windows.WSACleanup()
	fd, err := windows.Socket(windows.AF_INET, windows.SOCK_STREAM, windows.IPPROTO_TCP)
	if err != nil {
		return "blocked"
	}
	defer windows.Closesocket(fd)
	err = windows.Connect(fd, &windows.SockaddrInet4{Port: 9, Addr: [4]byte{192, 0, 2, 1}})
	if errors.Is(err, windows.WSAEACCES) {
		return "blocked"
	}
	return fmt.Sprintf("open (%v)", err)
}

func TestWindowsFirewallDeniesTheNetwork(t *testing.T) {
	if os.Getenv(winRoleEnv) == "child" {
		_, err := DenyNetwork("")
		fmt.Printf("RESULT deny=%v tcp=%s\n", err == nil, tcpOut())
		return
	}
	exe, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	if long, err := filepath.EvalSymlinks(exe); err == nil { // RUNNER~1 → runneradmin: netsh needs the long name
		exe = long
	}
	run := func() string {
		cmd := exec.Command(exe, "-test.run=^TestWindowsFirewallDeniesTheNetwork$", "-test.v")
		cmd.Env = append(os.Environ(), winRoleEnv+"=child")
		out, _ := cmd.CombinedOutput()
		for _, l := range strings.Split(string(out), "\n") {
			if i := strings.Index(l, "RESULT"); i >= 0 {
				return strings.TrimSpace(l[i:])
			}
		}
		t.Fatalf("no result:\n%s", out)
		return ""
	}
	// Without the rules: DenyNetwork must refuse (it cannot block by itself).
	if r := run(); !strings.Contains(r, "deny=false") {
		t.Fatalf("without the firewall rules DenyNetwork must fail: %s", r)
	}
	for _, args := range FirewallRules(exe) {
		if out, err := exec.Command("netsh", args...).CombinedOutput(); err != nil {
			t.Skipf("cannot add the firewall rule (needs administrator rights): %v %s", err, out)
		}
	}
	defer exec.Command("netsh", RemoveFirewallRules()...).Run()
	r := run()
	t.Log(r)
	if !strings.Contains(r, "deny=true") || !strings.Contains(r, "tcp=blocked") {
		t.Errorf("with the firewall rules the network must be blocked: %s", r)
	}
}
