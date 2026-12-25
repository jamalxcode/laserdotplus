package daemon

import "golang.org/x/sys/windows"

// stepBack: background mode lowers the engine's CPU, disk and memory
// priority together, so indexing never slows what the person is doing.
func stepBack() string {
	const processModeBackgroundBegin = 0x00100000
	if err := windows.SetPriorityClass(windows.CurrentProcess(), processModeBackgroundBegin); err != nil {
		if err := windows.SetPriorityClass(windows.CurrentProcess(), windows.BELOW_NORMAL_PRIORITY_CLASS); err != nil {
			return "priority failed: " + err.Error()
		}
		return "below normal"
	}
	return "background mode"
}
