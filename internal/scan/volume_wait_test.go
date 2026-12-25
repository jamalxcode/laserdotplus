package scan

import (
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

// A drive that does not answer (a card reader's slot on Windows) must not
// hold up the list: it is left out after the wait, asked about only once
// however often the list is made, and a drive that answered before keeps its
// last answer while it is slow.
func TestADriveThatHangsDoesNotHoldUpTheList(t *testing.T) {
	const root = "Q:\\"
	var mu sync.Mutex
	gate := make(chan struct{}) // the drive answers when this is closed
	setGate := func(c chan struct{}) { mu.Lock(); gate = c; mu.Unlock() }
	var asked atomic.Int32
	volumeAt = func(root string) (Volume, error) {
		asked.Add(1)
		mu.Lock()
		g := gate
		mu.Unlock()
		<-g
		return Volume{Mount: root, Name: "Card"}, nil
	}
	first := gate
	var opened []chan struct{} // every gate is opened at the end, so no probe is left waiting
	defer func() {
		for _, g := range append(opened, first) {
			select {
			case <-g:
			default:
				close(g)
			}
		}
		for inFlight(root) {
			time.Sleep(time.Millisecond)
		}
		volumeAt = VolumeAt
	}()

	probesMu.Lock()
	delete(lastGood, root)
	probesMu.Unlock()
	start := time.Now()
	for range 2 {
		if _, err := volumeAtWithin(root, 50*time.Millisecond); err != errDriveNotAnswering {
			t.Fatalf("a hanging drive: got %v, want errDriveNotAnswering", err)
		}
	}
	if d := time.Since(start); d > time.Second {
		t.Fatalf("the list waited %v", d)
	}
	// Known to be stuck: the next list does not wait for it again.
	again := time.Now()
	if _, err := volumeAtWithin(root, 50*time.Millisecond); err != errDriveNotAnswering {
		t.Fatalf("still stuck: %v", err)
	}
	if d := time.Since(again); d > 20*time.Millisecond {
		t.Fatalf("a drive known to be stuck was waited for again (%v)", d)
	}
	if n := asked.Load(); n != 1 {
		t.Fatalf("a hanging drive was asked %d times, want once", n)
	}
	// It is there but stuck: listed as not answering, to say so.
	old := DriveWait
	DriveWait = 50 * time.Millisecond
	stuck := NotAnswering()
	DriveWait = old
	if len(stuck) != 1 || stuck[0] != root {
		t.Fatalf("not answering: %v, want [%s]", stuck, root)
	}

	close(first) // it answers at last
	first = make(chan struct{})
	if v, err := volumeAtWithin(root, time.Second); err != nil || v.Name != "Card" {
		t.Fatalf("after it answered: %v %v", v, err)
	}
	for inFlight(root) {
		time.Sleep(time.Millisecond)
	}
	if stuck := NotAnswering(); len(stuck) != 0 {
		t.Fatalf("answered, yet not answering: %v", stuck)
	}
	for inFlight(root) {
		time.Sleep(time.Millisecond)
	}

	// Slow now, but it answered before: its last answer stands.
	slow := make(chan struct{})
	opened = append(opened, slow)
	setGate(slow)
	if v, err := volumeAtWithin(root, 50*time.Millisecond); err != nil || v.Name != "Card" {
		t.Fatalf("a slow drive that answered before: %v %v", v, err)
	}
}

func inFlight(root string) bool {
	probesMu.Lock()
	defer probesMu.Unlock()
	return probes[root] != nil
}
