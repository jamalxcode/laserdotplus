package core

import (
	"bytes"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"syscall"

	"github.com/jamalxcode/laserdotplus/internal/media"
)

// Duplicate cleanup (spec §4.4) never deletes: chosen copies move to the
// Trash or a folder, after a dry run, and a group is left alone unless
// every kept copy is unchanged since the scan.

// CleanupItem is a file as the scan saw it.
type CleanupItem struct {
	Path     string `json:"path"`
	Size     uint64 `json:"size"`
	Modified int64  `json:"modified"`
	// Inode: the file the scan saw (0: not known). A file put in its place
	// since, even with the same size and date, is a different file.
	Inode uint64 `json:"inode,omitempty"`
}

// CleanupGroup: copies to keep and copies to move away.
type CleanupGroup struct {
	Keep   []CleanupItem `json:"keep"`
	Remove []CleanupItem `json:"remove"`
	// Exact: the copies are the same bytes (an exact-duplicate group), so
	// each one let go is checked against a kept copy's content (Check).
	Exact bool `json:"exact,omitempty"`
}

// CleanupDest is where removed copies go: the Trash, or a folder.
// JSON: {"to":"trash"} or {"to":"folder","folder":"/path"}.
type CleanupDest struct {
	To     string `json:"to"` // "trash" or "folder"
	Folder string `json:"folder,omitempty"`
}

// CleanupRequest is a cleanup to plan or apply.
type CleanupRequest struct {
	Groups []CleanupGroup `json:"groups"`
	Dest   CleanupDest    `json:"dest"`
	// Check, for exact groups: "quick" compares the start, middle and end
	// of each copy with the kept copy (the preview); "full" compares every
	// byte (right before the files move): a file whose remembered
	// fingerprint went stale, or that was replaced, is not moved as a copy
	// of the one kept. "": sizes and dates only.
	Check string `json:"check,omitempty"`
}

// PlannedMove is one move; To is empty for the Trash.
type PlannedMove struct {
	From string  `json:"from"`
	To   *string `json:"to"`
	Size uint64  `json:"size"`
}

// CleanupPlan is a dry run.
type CleanupPlan struct {
	Moves   []PlannedMove `json:"moves"`
	Bytes   uint64        `json:"bytes"`
	Skipped []string      `json:"skipped"`
}

func unchanged(i CleanupItem) (os.FileInfo, error) {
	fi, err := os.Lstat(i.Path)
	if err != nil {
		return nil, fmt.Errorf("%s: %v", i.Path, err)
	}
	if !fi.Mode().IsRegular() {
		return nil, fmt.Errorf("%s is no longer a regular file", i.Path)
	}
	if uint64(fi.Size()) != i.Size || fi.ModTime().Unix() != i.Modified {
		return nil, fmt.Errorf("%s changed since the scan", i.Path)
	}
	if i.Inode != 0 && fileInode(fi) != 0 && fileInode(fi) != i.Inode {
		return nil, fmt.Errorf("%s was replaced since the scan", i.Path)
	}
	return fi, nil
}

// sameContent says whether a and b hold the same bytes: all of them
// (full), or the start, middle and end (quick).
func sameContent(a, b string, size uint64, full bool) (bool, error) {
	if !full {
		ha, err := media.QuickHash(a, size)
		if err != nil {
			return false, err
		}
		hb, err := media.QuickHash(b, size)
		return err == nil && ha == hb, err
	}
	fa, err := os.Open(a)
	if err != nil {
		return false, err
	}
	defer fa.Close()
	fb, err := os.Open(b)
	if err != nil {
		return false, err
	}
	defer fb.Close()
	ba, bb := make([]byte, 1<<20), make([]byte, 1<<20)
	for {
		na, ea := io.ReadFull(fa, ba)
		nb, eb := io.ReadFull(fb, bb)
		if na != nb || !bytes.Equal(ba[:na], bb[:nb]) {
			return false, nil
		}
		endA := ea == io.EOF || ea == io.ErrUnexpectedEOF
		endB := eb == io.EOF || eb == io.ErrUnexpectedEOF
		if ea != nil && !endA {
			return false, ea
		}
		if eb != nil && !endB {
			return false, eb
		}
		if endA || endB {
			return endA && endB, nil
		}
	}
}

func freeName(dir, name string, taken []string) string {
	for n := 1; ; n++ {
		c := name
		if n > 1 {
			if i := strings.LastIndexByte(name, '.'); i > 0 {
				c = fmt.Sprintf("%s (%d)%s", name[:i], n, name[i:])
			} else {
				c = fmt.Sprintf("%s (%d)", name, n)
			}
		}
		p := filepath.Join(dir, c)
		if _, err := os.Lstat(p); err != nil && !slices.Contains(taken, p) {
			return p
		}
	}
}

// PlanCleanup is the dry run: what would move where, and what is left
// alone and why.
func (ld *Laserdot) PlanCleanup(req CleanupRequest) CleanupPlan {
	plan := CleanupPlan{Moves: []PlannedMove{}, Skipped: []string{}}
	if req.Dest.To == "folder" {
		if fi, err := os.Stat(req.Dest.Folder); err != nil || !fi.IsDir() {
			plan.Skipped = append(plan.Skipped, req.Dest.Folder+" is not a folder")
			return plan
		}
	} else if req.Dest.To != "trash" {
		plan.Skipped = append(plan.Skipped, fmt.Sprintf("unknown destination %q", req.Dest.To))
		return plan
	}
	var taken []string
	for _, g := range req.Groups {
		if len(g.Keep) == 0 {
			plan.Skipped = append(plan.Skipped, "a group with no copy to keep was left alone")
			continue
		}
		var kept []os.FileInfo
		var why error
		for _, k := range g.Keep {
			fi, err := unchanged(k)
			if err != nil {
				why = err
				break
			}
			kept = append(kept, fi)
		}
		if why != nil {
			plan.Skipped = append(plan.Skipped, "group left alone: "+why.Error())
			continue
		}
		for _, r := range g.Remove {
			if slices.ContainsFunc(g.Keep, func(k CleanupItem) bool { return k.Path == r.Path }) {
				plan.Skipped = append(plan.Skipped, r.Path+" is also marked to keep")
				continue
			}
			fi, err := unchanged(r)
			if err != nil {
				plan.Skipped = append(plan.Skipped, err.Error())
				continue
			}
			if slices.ContainsFunc(kept, func(k os.FileInfo) bool { return os.SameFile(k, fi) }) {
				plan.Skipped = append(plan.Skipped, r.Path+" is the kept file itself (a hard link)")
				continue
			}
			if g.Exact && (req.Check == "quick" || req.Check == "full") {
				same, err := sameContent(g.Keep[0].Path, r.Path, r.Size, req.Check == "full")
				if err != nil {
					plan.Skipped = append(plan.Skipped, fmt.Sprintf("%s could not be compared with the kept copy: %v", r.Path, err))
					continue
				}
				if !same || r.Size != g.Keep[0].Size {
					plan.Skipped = append(plan.Skipped, r.Path+" is no longer the same as the kept copy")
					continue
				}
			}
			if slices.ContainsFunc(plan.Moves, func(m PlannedMove) bool { return m.From == r.Path }) {
				continue
			}
			mv := PlannedMove{From: r.Path, Size: r.Size}
			if req.Dest.To == "folder" {
				p := freeName(req.Dest.Folder, filepath.Base(r.Path), taken)
				taken = append(taken, p)
				mv.To = &p
			}
			plan.Bytes += r.Size
			plan.Moves = append(plan.Moves, mv)
		}
	}
	return plan
}

// fileInode is the file's inode number (0: not known).
func fileInode(fi os.FileInfo) uint64 {
	if st, ok := fi.Sys().(*syscall.Stat_t); ok {
		return uint64(st.Ino)
	}
	return 0
}
