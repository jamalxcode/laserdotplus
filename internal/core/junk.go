package core

import (
	"io/fs"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"

	"github.com/RoaringBitmap/roaring/v2"
	"github.com/jamalxcode/laserdotplus/internal/index"
	"github.com/jamalxcode/laserdotplus/internal/scan"
)

// JunkItem is a file or folder nobody needs: a system bookkeeping file
// (.DS_Store, ._name, Thumbs.db…), a download left unfinished, an empty file
// or an empty folder. Found by walking the folder (they are never indexed).
type JunkItem struct {
	Path string `json:"path"`
	Size int64  `json:"size"`
	// Why: system, partial, empty_file, empty_folder.
	Why string `json:"why"`
}

// Not offered as junk: they carry something the user sees (a folder's
// custom icon, a drive's icon, a folder's localized name).
var keepJunk = map[string]bool{"icon\r": true, ".volumeicon.icns": true, ".localized": true}

// Folders a walk for junk never enters: the system's and Laserdot's own.
var junkSkipDirs = map[string]bool{
	".laserdot": true, ".trashes": true, ".spotlight-v100": true, ".fseventsd": true, ".temporaryitems": true,
	".documentrevisions-v100": true, ".mobilebackups": true, ".trash": true,
}

var homeLibrary = func() string { h, _ := os.UserHomeDir(); return filepath.Join(h, "Library") }()

// FindJunk walks root and lists the junk in it, biggest first (an empty
// folder after its contents: deepest first). A download is unfinished only
// when untouched for a day (one still in progress is left alone). stop, when
// it answers true, ends the walk early with what was found.
func FindJunk(root string, stop func() bool) []JunkItem { return findJunk(root, stop, nil) }

// junkWatch: what a walk reports as it goes (the owner: "show results as soon
// as something is found rather than finish the whole drive").
type junkWatch struct {
	found func(JunkItem)
	dir   func(string)
}

func findJunk(root string, stop func() bool, w *junkWatch) []JunkItem {
	var out []JunkItem
	add := func(j JunkItem) {
		out = append(out, j)
		if w != nil {
			w.found(j)
		}
	}
	nonEmpty := map[string]bool{} // folders holding something that is not junk
	var dirs []string
	dayAgo := time.Now().Add(-24 * time.Hour)
	_ = filepath.WalkDir(root, func(p string, d fs.DirEntry, err error) error {
		if err != nil {
			// Something here could not be read (a folder without permission,
			// a drive that stopped answering): what it holds is unknown, so
			// neither it nor the folders above it are ever offered as empty.
			nonEmpty[p] = true
			nonEmpty[filepath.Dir(p)] = true
			if d != nil && d.IsDir() {
				return filepath.SkipDir
			}
			return nil
		}
		if stop != nil && stop() {
			return filepath.SkipAll
		}
		name := d.Name()
		lower := strings.ToLower(name)
		if d.IsDir() {
			if p != root && (junkSkipDirs[lower] || p == homeLibrary) {
				nonEmpty[filepath.Dir(p)] = true
				return filepath.SkipDir
			}
			if p != root && scan.IsHiddenPackage(name, scan.DefaultOptions()) {
				nonEmpty[filepath.Dir(p)] = true // an app or a photo library: opaque
				return filepath.SkipDir
			}
			dirs = append(dirs, p)
			if w != nil {
				w.dir(p)
			}
			return nil
		}
		info, err := d.Info()
		if err != nil {
			nonEmpty[filepath.Dir(p)] = true
			return nil
		}
		switch {
		case keepJunk[lower]:
			nonEmpty[filepath.Dir(p)] = true
		case scan.IsSystemJunk(name):
			add(JunkItem{p, info.Size(), "system"})
		case scan.IsPartialDownload(name) && info.ModTime().Before(dayAgo):
			add(JunkItem{p, info.Size(), "partial"})
		case info.Size() == 0 && info.Mode().IsRegular() && !strings.HasPrefix(name, "."):
			add(JunkItem{p, 0, "empty_file"})
		default:
			nonEmpty[filepath.Dir(p)] = true
		}
		return nil
	})
	// A walk that was stopped has not seen every folder's contents: a folder
	// it left before reaching its files would look empty. So a stopped walk
	// offers no empty folders at all (the owner stopped one on a big drive;
	// folders full of media must never be offered as junk).
	if stop != nil && stop() {
		sort.SliceStable(out, func(i, j int) bool { return out[i].Size > out[j].Size })
		return out
	}
	// Empty folders: deepest first, so a folder whose only content is empty
	// folders is empty too. The root itself is never offered.
	sort.Slice(dirs, func(i, j int) bool { return len(dirs[i]) > len(dirs[j]) })
	for _, d := range dirs {
		if d == root {
			continue
		}
		if nonEmpty[d] {
			nonEmpty[filepath.Dir(d)] = true
			continue
		}
		add(JunkItem{d, 0, "empty_folder"})
	}
	sort.SliceStable(out, func(i, j int) bool { return out[i].Size > out[j].Size })
	return out
}

// Junk lists the junk in the folders of a place: a drive's mount, or (for
// "") every attached drive and this Mac's indexed folders.
func (ld *Laserdot) Junk(root string) ([]JunkItem, error) {
	roots := []string{root}
	if root == "" {
		roots = nil
		if rs, err := ld.Roots(); err == nil {
			for _, r := range rs {
				roots = append(roots, r.Path)
			}
		}
		ld.mu.RLock()
		for _, d := range ld.drives {
			roots = append(roots, d.mount)
		}
		ld.mu.RUnlock()
	}
	ld.junkMu.Lock()
	ld.junk = JunkProgress{Running: true, Items: []JunkItem{}}
	ld.junkMu.Unlock()
	ld.junkStop.Store(false)
	w := &junkWatch{
		found: func(j JunkItem) {
			ld.junkMu.Lock()
			ld.junk.Items = append(ld.junk.Items, j)
			ld.junkMu.Unlock()
		},
		dir: func(d string) {
			ld.junkMu.Lock()
			ld.junk.Folders++
			ld.junk.Current = d
			ld.junkMu.Unlock()
		},
	}
	var out []JunkItem
	for _, r := range roots {
		if fi, err := os.Stat(r); err == nil && fi.IsDir() {
			out = append(out, findJunk(r, ld.junkStop.Load, w)...)
		}
	}
	ld.junkMu.Lock()
	ld.junk = JunkProgress{Items: []JunkItem{}}
	ld.junkMu.Unlock()
	return out, nil
}

// JunkProgress: a junk walk while it runs — what it found so far, how many
// folders it went through and the one it is in.
type JunkProgress struct {
	Running bool       `json:"running"`
	Folders uint64     `json:"folders"`
	Current string     `json:"current"`
	Items   []JunkItem `json:"items"` // the finds from From on
	From    int        `json:"from"`
	Total   int        `json:"total"` // finds so far
}

// JunkFound: the running walk's progress and its finds from the from'th on
// (the app asks only for what is new: a big drive has tens of thousands).
func (ld *Laserdot) JunkFound(from int) JunkProgress {
	ld.junkMu.Lock()
	defer ld.junkMu.Unlock()
	p := ld.junk
	p.Total = len(p.Items)
	from = min(max(from, 0), p.Total)
	p.From = from
	p.Items = append([]JunkItem{}, p.Items[from:]...)
	return p
}

// StopJunk ends the running walk early; it returns what it found.
func (ld *Laserdot) StopJunk() { ld.junkStop.Store(true) }

// JunkIndexed: the junk the index already knows — empty files, downloads left
// unfinished for a day, empty folders (a folder holding only system files
// counts: those are never indexed) — under root ("" every place). Instant: no
// disk is read. The walk (Junk) adds the system files (.DS_Store, ._…).
func (ld *Laserdot) JunkIndexed(root string) []JunkItem {
	// The index holds real paths (macOS's /var is /private/var): the self-test
	// asked for a temporary folder by its short name and got nothing.
	if root != "" {
		if r, err := filepath.EvalSymlinks(root); err == nil {
			root = r
		}
	}
	noted := ld.notedJunk(root) // system files and old downloads the walk noted
	ld.mu.RLock()
	defer ld.mu.RUnlock()
	out := noted
	dayAgo := time.Now().Add(-24 * time.Hour).Unix()
	stores := []*index.Store{ld.store}
	for _, d := range ld.drives {
		stores = append(stores, d.store)
	}
	for _, s := range stores {
		var ids *roaring.Bitmap
		if root == "" {
			ids = s.Live()
		} else if dir, ok := s.Resolve(root); ok && s.IsDir(dir) {
			ids = s.Within(dir)
		} else {
			continue
		}
		it := ids.Iterator()
		for it.HasNext() {
			id := it.Next()
			if s.IsRoot(id) || s.IsSymlink(id) || s.IsDataless(id) {
				continue
			}
			p := s.Path(id)
			if within(p, homeLibrary) || strings.Contains(p, "/.laserdot/") {
				continue
			}
			name := s.Name(id)
			switch {
			case s.IsDir(id):
				// The index may not have reached its files yet (still
				// indexing, or a change not seen): checked on the disk.
				if len(s.Children(id)) == 0 && !scan.IsHiddenPackage(name, scan.DefaultOptions()) && !junkSkipDirs[strings.ToLower(name)] && EmptyOnDisk(p) {
					out = append(out, JunkItem{p, 0, "empty_folder"})
				}
			case keepJunk[strings.ToLower(name)]:
			case scan.IsPartialDownload(name) && s.Modified(id) < dayAgo:
				out = append(out, JunkItem{p, int64(s.Size(id)), "partial"})
			case s.Size(id) == 0 && !strings.HasPrefix(name, "."):
				if fi, err := os.Lstat(p); err == nil && fi.Mode().IsRegular() && fi.Size() == 0 {
					out = append(out, JunkItem{p, 0, "empty_file"})
				}
			}
		}
	}
	return out
}

// EmptyOnDisk reports a folder that holds nothing but system files (.DS_Store,
// ._…), read from the disk now. One that can't be read is not empty.
func EmptyOnDisk(dir string) bool {
	fi, err := os.Lstat(dir)
	if err != nil || !fi.IsDir() {
		return false
	}
	des, err := os.ReadDir(dir)
	if err != nil {
		return false
	}
	for _, de := range des {
		if !scan.IsSystemJunk(de.Name()) || keepJunk[strings.ToLower(de.Name())] {
			return false
		}
	}
	return true
}
