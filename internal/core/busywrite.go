package core

import (
	"os"
	"sync"
)

// While a drive's first index runs (it holds the drive's writer lock for as
// long as it reads — hours on the owner's 8 TB drive), a change the user made
// (moved to the Trash, moved away, Refresh) must not wait for it: what is gone
// leaves the in-memory index at once, and the change is applied to the
// database as soon as the index lets go (the owner: "when a few deletes are
// made, it is not being reflected").

type pendingChanges struct {
	mu      sync.Mutex
	changes []Change
}

func (p *pendingChanges) add(cs []Change) {
	p.mu.Lock()
	p.changes = append(p.changes, cs...)
	p.mu.Unlock()
}

func (p *pendingChanges) take() []Change {
	p.mu.Lock()
	defer p.mu.Unlock()
	cs := p.changes
	p.changes = nil
	return cs
}

// hideGone removes from d's in-memory index each changed path that no longer
// exists, and, for a changed folder, its children that no longer exist (the
// app names the folders of files it moved). Disk checks happen outside the
// index lock; searches wait only for the removals.
func (ld *Laserdot) hideGone(d *drive, changes []Change) UpdateStats {
	type cand struct {
		id   uint32
		path string
	}
	var cands []cand
	ld.mu.RLock()
	s := d.store
	for _, c := range changes {
		id, ok := s.Resolve(c.Path)
		if !ok {
			continue
		}
		cands = append(cands, cand{id, c.Path})
		if s.IsDir(id) {
			for _, k := range s.Children(id) {
				cands = append(cands, cand{k, s.Path(k)})
			}
		}
	}
	ld.mu.RUnlock()
	var gone []cand
	for _, c := range cands {
		if _, err := os.Lstat(c.path); os.IsNotExist(err) {
			gone = append(gone, c)
		}
	}
	u := UpdateStats{OfflineRoots: []string{}}
	if len(gone) == 0 {
		return u
	}
	ld.mu.Lock()
	if d.store == s { // not replaced meanwhile (the index reloads as it resumes)
		for _, c := range gone {
			if !s.IsAlive(c.id) {
				continue
			}
			for _, x := range append([]uint32{c.id}, s.Descendants(c.id)...) {
				s.Kill(x)
				u.Removed++
			}
		}
	}
	ld.mu.Unlock()
	ld.noteChanges(u)
	return u
}

// applyPending applies the changes made while d was being indexed.
func (ld *Laserdot) applyPending(d *drive) {
	if cs := d.pending.take(); len(cs) > 0 {
		ld.applyDrive(d.mount, cs, false)
	}
}
