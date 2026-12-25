package daemon

import (
	"fmt"
	"os"
	"strconv"
	"strings"
	"time"

	"golang.org/x/sys/windows"
)

// TakeOver makes this the only engine for an index (see takeover.go): an
// exclusive lock on path; an older engine still holding it is ended.
func TakeOver(path string) (*os.File, error) {
	f, err := os.OpenFile(path, os.O_RDWR|os.O_CREATE, 0o600)
	if err != nil {
		return nil, err
	}
	try := func() bool {
		var ol windows.Overlapped
		return windows.LockFileEx(windows.Handle(f.Fd()), windows.LOCKFILE_EXCLUSIVE_LOCK|windows.LOCKFILE_FAIL_IMMEDIATELY, 0, 1, 0, &ol) == nil
	}
	wait := func(d time.Duration) bool {
		for end := time.Now().Add(d); time.Now().Before(end); time.Sleep(100 * time.Millisecond) {
			if try() {
				return true
			}
		}
		return false
	}
	if !try() && !wait(3*time.Second) {
		pid := lockOwner(path)
		if pid > 0 && pid != os.Getpid() {
			if h, err := windows.OpenProcess(windows.PROCESS_TERMINATE, false, uint32(pid)); err == nil {
				_ = windows.TerminateProcess(h, 1)
				windows.CloseHandle(h)
			}
		}
		if !wait(5 * time.Second) {
			f.Close()
			return nil, fmt.Errorf("another engine (pid %d) holds %s and did not stop", pid, path)
		}
	}
	// The lock covers byte 0 only, so the pid goes after it.
	_, _ = f.WriteAt([]byte(" "+strconv.Itoa(os.Getpid())+"\n"), 1)
	return f, nil
}

func lockOwner(path string) int {
	f, err := os.Open(path)
	if err != nil {
		return 0
	}
	defer f.Close()
	b := make([]byte, 32)
	n, _ := f.ReadAt(b, 1) // byte 0 is the locked one
	pid, err := strconv.Atoi(strings.TrimSpace(string(b[:n])))
	if err != nil {
		return 0
	}
	return pid
}
