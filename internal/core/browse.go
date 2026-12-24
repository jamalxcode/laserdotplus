package core

// Browsing (0.1.37, the owner's "better browsing, discovering content,
// finding similar"): the list in groups, what a folder holds, the files that
// don't fit their folder, the files related to one, and pictures that look
// alike. All of it is worked out from the indexes in memory (and the
// pictures' fingerprints, kept where the duplicate finder keeps them); none
// of it is written down.

import (
	"cmp"
	"fmt"
	"math"
	"path/filepath"
	"slices"
	"sort"
	"strings"
	"time"

	"github.com/RoaringBitmap/roaring/v2"

	"github.com/jamalxcode/laserdotplus/internal/fold"
	"github.com/jamalxcode/laserdotplus/internal/index"
	"github.com/jamalxcode/laserdotplus/internal/media"
	"github.com/jamalxcode/laserdotplus/internal/query"
)

// placed is an index with the drive it belongs to (nil: this Mac).
type placed struct {
	s   *index.Store
	vol *string
}

// placesFor: the indexes of place — "" every one, "local" this Mac's, else
// the drive of that name. Under ld.mu.
func (ld *Laserdot) placesFor(place string) []placed {
	out := []placed{}
	if place == "" || place == "local" {
		out = append(out, placed{ld.store, nil})
	}
	for _, d := range ld.drives {
		if place == "" || place != "local" && fold.Fold(d.name) == fold.Fold(place) {
			name := d.name
			out = append(out, placed{d.store, &name})
		}
	}
	return out
}

func (p placed) hit(id uint32) Hit {
	h := hitOf(p.s, id, false)
	h.Volume = p.vol
	return h
}

// locate: the index and entry of path. Under ld.mu.
func (ld *Laserdot) locate(path string) (placed, uint32, bool) {
	for _, p := range ld.placesFor("") {
		if id, ok := p.s.Resolve(path); ok {
			return p, id, true
		}
	}
	return placed{}, 0, false
}

// ---- Groups --------------------------------------------------------------

// Group is one heading of the grouped list: its files' count and size, a
// search that narrows to it (Token; "" for the files without the detail),
// and its first files (newest first).
type Group struct {
	Label string `json:"label"`
	Token string `json:"token"`
	Count uint64 `json:"count"`
	Bytes uint64 `json:"bytes"`
	Files []Hit  `json:"files"`
}

// MaxGroups headings are given (the biggest, or the newest dates).
const MaxGroups = 300

// GroupBys are the groupings the window offers: dates and folders, then any
// filter with values (kind, res, artist, album, camera…).
var GroupBys = []string{"year", "month", "folder", "kind", "res", "artist", "album", "camera", "genre", "ext"}

// Groups splits the results of q by `by` (one of GroupBys, or another
// filter with values), with up to per files in each.
func (ld *Laserdot) Groups(q, by string, per int) ([]Group, error) {
	type ref struct {
		p  int
		id uint32
	}
	type acc struct {
		g    Group
		refs []ref
	}
	var def *query.FilterDef
	switch by {
	case "year", "month", "folder", "ext":
	default:
		def = query.Lookup(by, query.NoScope)
		if def == nil || def.Value.Kind != query.VEnum && def.Value.Kind != query.VText {
			return nil, fmt.Errorf("cannot group by %q", by)
		}
	}
	ld.mu.RLock()
	defer ld.mu.RUnlock()
	ps := ld.placesFor("")
	groups := map[string]*acc{}
	put := func(key, label, token string, p int, id uint32) {
		a := groups[key]
		if a == nil {
			a = &acc{g: Group{Label: label, Token: token, Files: []Hit{}}}
			groups[key] = a
		}
		a.g.Count++
		a.g.Bytes += ps[p].s.Size(id)
		a.refs = append(a.refs, ref{p, id})
	}
	// A place the query can't run on (a folder filter naming a folder on
	// another drive) is skipped; it fails only when no place could run it.
	var firstErr error
	ran := 0
	for pi, p := range ps {
		hits, err := queryHits(p.s, q)
		if err != nil {
			if firstErr == nil {
				firstErr = err
			}
			continue
		}
		ran++
		if by != "kind" {
			hits = filesOnly(p.s, hits)
		}
		switch {
		case by == "year" || by == "month":
			layout := "2006"
			if by == "month" {
				layout = "2006-01"
			}
			for it := hits.Iterator(); it.HasNext(); {
				id := it.Next()
				k := time.Unix(p.s.Modified(id), 0).Local().Format(layout)
				put(k, k, "modified:"+k, pi, id)
			}
		case by == "folder":
			for it := hits.Iterator(); it.HasNext(); {
				id := it.Next()
				dir := p.s.Path(p.s.Parent(id))
				put(dir, dir, "in:"+quoteValue(folderToken(dir)), pi, id)
			}
		case by == "ext":
			// The type is read from the name (it is not a media detail).
			for it := hits.Iterator(); it.HasNext(); {
				id := it.Next()
				name := p.s.Name(id)
				ext := ""
				if i := strings.LastIndexByte(name, '.'); i > 0 && i < len(name)-1 {
					ext = fold.Fold(name[i+1:])
				}
				if ext == "" {
					put("", "", "", pi, id)
				} else {
					put(ext, ext, "ext:"+quoteValue(ext), pi, id)
				}
			}
		default:
			rest := hits.Clone()
			values := def.Value.Values
			var sets []*roaring.Bitmap
			if def.Value.Kind == query.VText {
				m := p.s.FacetBitmaps(def.ID)
				values = values[:0:0]
				for v := range m {
					if v != "" {
						values = append(values, v)
					}
				}
				sort.Strings(values)
				for _, v := range values {
					sets = append(sets, m[v])
				}
			} else {
				for _, v := range values {
					bm, err := queryHits(p.s, def.Key+":"+v)
					if err != nil {
						bm = roaring.New()
					}
					sets = append(sets, bm)
				}
			}
			for i, v := range values {
				in := roaring.And(rest, sets[i])
				if in.IsEmpty() {
					continue
				}
				rest.AndNot(in)
				label := v
				if def.Value.Kind == query.VText {
					label = displayValue(v)
				}
				for it := in.Iterator(); it.HasNext(); {
					put(def.Key+":"+v, label, def.Key+":"+quoteValue(v), pi, it.Next())
				}
			}
			for it := rest.Iterator(); it.HasNext(); {
				put("", "", "", pi, it.Next())
			}
		}
	}
	if ran == 0 && firstErr != nil {
		return nil, firstErr
	}
	out := make([]*acc, 0, len(groups))
	for _, a := range groups {
		out = append(out, a)
	}
	slices.SortFunc(out, func(a, b *acc) int {
		if (a.g.Token == "") != (b.g.Token == "") {
			if a.g.Token == "" {
				return 1 // the files without the detail come last
			}
			return -1
		}
		switch by {
		case "year", "month":
			return strings.Compare(b.g.Label, a.g.Label)
		case "folder":
			return strings.Compare(fold.Fold(a.g.Label), fold.Fold(b.g.Label))
		}
		if c := cmp.Compare(b.g.Count, a.g.Count); c != 0 {
			return c
		}
		return strings.Compare(a.g.Label, b.g.Label)
	})
	if len(out) > MaxGroups {
		out = out[:MaxGroups]
	}
	res := make([]Group, len(out))
	for i, a := range out {
		slices.SortFunc(a.refs, func(x, y ref) int {
			if c := cmp.Compare(ps[y.p].s.Modified(y.id), ps[x.p].s.Modified(x.id)); c != 0 {
				return c
			}
			return strings.Compare(ps[x.p].s.FoldedName(x.id), ps[y.p].s.FoldedName(y.id))
		})
		for _, r := range a.refs[:min(len(a.refs), max(per, 0))] {
			a.g.Files = append(a.g.Files, ps[r.p].hit(r.id))
		}
		res[i] = a.g
	}
	return res, nil
}

// filesOnly: hits without folders.
func filesOnly(s *index.Store, hits *roaring.Bitmap) *roaring.Bitmap {
	out := roaring.New()
	for it := hits.Iterator(); it.HasNext(); {
		if id := it.Next(); !s.IsDir(id) {
			out.Add(id)
		}
	}
	return out
}

// ---- What's in a folder --------------------------------------------------

// KindCount: how many files of a kind, and their size.
type KindCount struct {
	Kind  string `json:"kind"`
	Count uint64 `json:"count"`
	Bytes uint64 `json:"bytes"`
}

// DetailCount: a detail value many of a folder's files share (artist: …).
type DetailCount struct {
	Field string `json:"field"`
	Value string `json:"value"`
	Count uint64 `json:"count"`
}

// FolderSummary is what a folder holds, at a glance (the owner's "see what a
// folder is without opening it").
type FolderSummary struct {
	Path    string        `json:"path"`
	Files   uint64        `json:"files"`
	Folders uint64        `json:"folders"`
	Bytes   uint64        `json:"bytes"`
	Kinds   []KindCount   `json:"kinds"`
	Oldest  int64         `json:"oldest"`
	Newest  int64         `json:"newest"`
	Top     []DetailCount `json:"top"`
	Biggest []Hit         `json:"biggest"`
}

// summaryFields: the details a folder summary names the most common of.
var summaryFields = []query.FilterID{query.FCamera, query.FArtist, query.FAlbum, query.FAuthor, query.FGenre}

// SummarizeFolder describes the folder at path and everything inside it.
func (ld *Laserdot) SummarizeFolder(path string) (*FolderSummary, error) {
	ld.mu.RLock()
	defer ld.mu.RUnlock()
	p, dir, ok := ld.locate(path)
	if !ok || !p.s.IsDir(dir) {
		return nil, fmt.Errorf("%s is not an indexed folder", filepath.Base(path))
	}
	out := &FolderSummary{Path: path, Kinds: []KindCount{}, Top: []DetailCount{}, Biggest: []Hit{}}
	inside := p.s.Within(dir)
	inside.Remove(dir)
	files := roaring.New()
	kinds := map[media.Kind]*KindCount{}
	for it := inside.Iterator(); it.HasNext(); {
		id := it.Next()
		if p.s.IsDir(id) {
			out.Folders++
			continue
		}
		files.Add(id)
		size, mod := p.s.Size(id), p.s.Modified(id)
		out.Files++
		out.Bytes += size
		k := p.s.Kind(id)
		if kinds[k] == nil {
			kinds[k] = &KindCount{Kind: k.String()}
		}
		kinds[k].Count++
		kinds[k].Bytes += size
		if mod > 0 && (out.Oldest == 0 || mod < out.Oldest) {
			out.Oldest = mod
		}
		out.Newest = max(out.Newest, mod)
	}
	for _, k := range kinds {
		out.Kinds = append(out.Kinds, *k)
	}
	slices.SortFunc(out.Kinds, func(a, b KindCount) int { return cmp.Compare(b.Bytes, a.Bytes) })
	for _, f := range summaryFields {
		for _, v := range p.s.FacetCountsIn(f, facetScopeOf(f), files, 2) {
			if v.Count >= 2 {
				out.Top = append(out.Top, DetailCount{query.ByID(f).Key, v.Value, v.Count})
			}
		}
	}
	slices.SortFunc(out.Top, func(a, b DetailCount) int { return cmp.Compare(b.Count, a.Count) })
	if len(out.Top) > 4 {
		out.Top = out.Top[:4]
	}
	ids := files.ToArray()
	slices.SortFunc(ids, func(a, b uint32) int { return cmp.Compare(p.s.Size(b), p.s.Size(a)) })
	for _, id := range ids[:min(len(ids), 5)] {
		out.Biggest = append(out.Biggest, p.hit(id))
	}
	return out, nil
}

func facetScopeOf(f query.FilterID) query.Scope {
	if def := query.ByID(f); len(def.Scopes) > 0 {
		return def.Scopes[0]
	}
	return query.NoScope
}

// ---- Odd ones out --------------------------------------------------------

// Odd is a file that does not fit its folder: Reason "kind" (a video among
// photos; Detail: the folder's kind), "resolution" (an SD video among 4K
// ones; Detail: the folder's res: class, the file's own in Own), "bigger" or
// "smaller" (far from its siblings' usual size; Detail: how many times).
type Odd struct {
	Hit
	Reason string `json:"reason"`
	Detail string `json:"detail"`
	Own    string `json:"own,omitempty"`
}

// MaxOdd odd files are listed.
const MaxOdd = 2000

// The rules: a folder speaks for its files when it has at least oddMin of
// them and oddShare of them agree; sizes are odd beyond oddFactor times the
// usual (for files of at least oddSmallest).
const (
	oddMin      = 6
	oddShare    = 0.85
	oddFactor   = 20
	oddSmallest = 100 << 10
)

// oddKinds: what is worth pointing out among another kind's files (a stray
// readme or subtitle is not; a video, a picture, a song, an archive is).
var oddKinds = map[media.Kind]bool{media.Video: true, media.Image: true, media.Audio: true, media.Archive: true, media.App: true}

// OddOnesOut finds the files of place ("" everywhere, "local", a drive's
// name) that don't fit their folder (the owner: "odd ones out").
func (ld *Laserdot) OddOnesOut(place string) ([]Odd, error) {
	ld.mu.RLock()
	defer ld.mu.RUnlock()
	out := []Odd{}
	for _, p := range ld.placesFor(place) {
		s := p.s
		for it := s.Live().Iterator(); it.HasNext() && len(out) < MaxOdd; {
			dir := it.Next()
			if !s.IsDir(dir) {
				continue
			}
			var files []uint32
			for _, c := range s.Children(dir) {
				if s.IsAlive(c) && !s.IsDir(c) && !strings.HasPrefix(s.Name(c), ".") {
					files = append(files, c)
				}
			}
			if len(files) < oddMin {
				continue
			}
			flagged := map[uint32]bool{}
			add := func(id uint32, reason, detail, own string) {
				if !flagged[id] && len(out) < MaxOdd {
					flagged[id] = true
					out = append(out, Odd{p.hit(id), reason, detail, own})
				}
			}
			// A kind the folder is not about.
			byKind := map[media.Kind]int{}
			for _, id := range files {
				byKind[s.Kind(id)]++
			}
			if k, n := mostOf(byKind); float64(n) >= oddShare*float64(len(files)) {
				for _, id := range files {
					if s.Kind(id) != k && oddKinds[s.Kind(id)] {
						add(id, "kind", k.String(), s.Kind(id).String())
					}
				}
			}
			// A resolution the folder's videos are not.
			res := map[uint32]int{}
			byRes := map[int]int{}
			for _, id := range files {
				if s.Kind(id) != media.Video {
					continue
				}
				if w, h, ok := s.Dimensions(id); ok {
					if b, ok := media.ResBucket(w, h); ok {
						res[id] = b
						byRes[b]++
					}
				}
			}
			if len(res) >= oddMin-1 {
				if b, n := mostOf(byRes); float64(n) >= 0.8*float64(len(res)) {
					for _, id := range files {
						if r, ok := res[id]; ok && r != b {
							add(id, "resolution", query.Res[b], query.Res[r])
						}
					}
				}
			}
			// A size far from its kind's usual one.
			sizes := map[media.Kind][]uint64{}
			for _, id := range files {
				sizes[s.Kind(id)] = append(sizes[s.Kind(id)], s.Size(id))
			}
			for k, list := range sizes {
				if len(list) < oddMin {
					continue
				}
				slices.Sort(list)
				median := list[len(list)/2]
				if median < oddSmallest {
					continue
				}
				for _, id := range files {
					if s.Kind(id) != k {
						continue
					}
					switch sz := s.Size(id); {
					case sz >= median*oddFactor:
						add(id, "bigger", fmt.Sprint(sz/median), "")
					case sz*oddFactor <= median:
						add(id, "smaller", fmt.Sprint(median/max(sz, 1)), "")
					}
				}
			}
		}
	}
	slices.SortFunc(out, func(a, b Odd) int {
		if c := strings.Compare(filepath.Dir(a.Path), filepath.Dir(b.Path)); c != 0 {
			return c
		}
		return strings.Compare(a.Name, b.Name)
	})
	return out, nil
}

// mostOf: the most common key and how many have it.
func mostOf[K cmp.Ordered](m map[K]int) (K, int) {
	var best K
	n := -1
	for k, c := range m {
		if c > n || c == n && k < best {
			best, n = k, c
		}
	}
	return best, n
}

// ---- Related -------------------------------------------------------------

// RelatedHit is a file related to another, and how: "looks" (a picture that
// looks alike), "shoot" (same camera, within hours), "place" (taken nearby),
// "album", "artist", "length" (a video of about the same length), "folder"
// (next to it).
type RelatedHit struct {
	Hit
	Reason string `json:"reason"`
}

// MaxRelated files are given, at most relatedPer for each reason.
const (
	MaxRelated = 8
	relatedPer = 3
)

// Related lists files related to the one at path (the owner's "related
// strip"): the reasons strongest first, a few of each.
func (ld *Laserdot) Related(path string) ([]RelatedHit, error) {
	out := []RelatedHit{}
	seen := map[string]bool{path: true}
	add := func(reason string, hits []Hit) {
		n := 0
		for _, h := range hits {
			if len(out) >= MaxRelated || n >= relatedPer {
				return
			}
			if !seen[h.Path] && !h.IsDir {
				seen[h.Path] = true
				out = append(out, RelatedHit{h, reason})
				n++
			}
		}
	}
	// Pictures that look alike in its own folder (quick: a few files read).
	// On a drive nothing is read (0.1.39, the review: a slow drive must not
	// stall the side panel): only the fingerprints already saved count.
	if kind := media.Classify(media.Extension(fold.Fold(filepath.Base(path))), false, 1); kind == media.Image {
		ld.mu.RLock()
		p, _, ok := ld.locate(path)
		onDrive := ok && p.vol != nil
		ld.mu.RUnlock()
		if l, err := ld.lookAlike(path, "kind:image in:"+quoteValue(filepath.Dir(path)), 1500*time.Millisecond, 60, true, onDrive); err == nil {
			hits := make([]Hit, len(l.Hits))
			for i, h := range l.Hits {
				hits[i] = h.Hit
			}
			add("looks", hits)
		}
	}
	ld.mu.RLock()
	defer ld.mu.RUnlock()
	p, id, ok := ld.locate(path)
	if !ok {
		return out, nil
	}
	s := p.s
	search := func(q string, by func(a, b Hit) int) []Hit {
		var hits []Hit
		for _, x := range ld.placesFor("") {
			bm, err := queryHits(x.s, q)
			if err != nil {
				continue
			}
			for it := bm.Iterator(); it.HasNext() && len(hits) < 400; {
				hits = append(hits, x.hit(it.Next()))
			}
		}
		slices.SortFunc(hits, by)
		return hits
	}
	near := func(t int64) func(a, b Hit) int {
		return func(a, b Hit) int { return cmp.Compare(absDiff(a.Modified, t), absDiff(b.Modified, t)) }
	}
	// The same shoot: its camera, within three hours of it.
	if cam := s.FacetOf(id, query.FCamera); cam != "" {
		if t, ok := s.Taken(id); ok {
			day := func(u int64) string { return time.Unix(u, 0).UTC().Format("2006-01-02") }
			q := fmt.Sprintf("camera:%s taken:%s..%s", quoteValue(cam), day(t-3*3600), day(t+3*3600))
			var hits []Hit
			for _, h := range search(q, near(t)) {
				if x, xid, ok := ld.locate(h.Path); ok {
					if ht, ok := x.s.Taken(xid); ok && absDiff(ht, t) <= 3*3600 {
						hits = append(hits, h)
					}
				}
			}
			add("shoot", hits)
		}
	}
	// Taken nearby (about 300 m), any day.
	if lat, lon, ok := s.Position(id); ok {
		q := fmt.Sprintf("lat:%.4f..%.4f lon:%.4f..%.4f", lat-0.003, lat+0.003, lon-0.004, lon+0.004)
		add("place", search(q, near(s.Modified(id))))
	}
	// The same album, then the same artist.
	if album := s.FacetOf(id, query.FAlbum); album != "" {
		add("album", search("album:"+quoteValue(album), func(a, b Hit) int { return strings.Compare(a.Name, b.Name) }))
	}
	if artist := s.FacetOf(id, query.FArtist); artist != "" {
		add("artist", search("artist:"+quoteValue(artist), func(a, b Hit) int { return strings.Compare(a.Name, b.Name) }))
	}
	// A video of about the same length (another copy, cut or version).
	if s.Kind(id) == media.Video {
		if d := float64(s.DurationMS(id)) / 1000; d >= 60 {
			spread := math.Max(d*0.02, 1)
			q := fmt.Sprintf("kind:video duration:%s..%s", secs(d-spread), secs(d+spread))
			add("length", search(q, func(a, b Hit) int { return cmp.Compare(b.Size, a.Size) }))
		}
	}
	// Next to it in its folder: the files before and after it by name.
	if dir := s.Parent(id); dir != index.None {
		var sib []uint32
		for _, c := range s.Children(dir) {
			if s.IsAlive(c) && !s.IsDir(c) && !strings.HasPrefix(s.Name(c), ".") {
				sib = append(sib, c)
			}
		}
		slices.SortFunc(sib, func(a, b uint32) int { return strings.Compare(s.FoldedName(a), s.FoldedName(b)) })
		if at := slices.Index(sib, id); at >= 0 {
			var hits []Hit
			for _, d := range []int{1, -1, 2, -2} {
				if j := at + d; j >= 0 && j < len(sib) {
					hits = append(hits, p.hit(sib[j]))
				}
			}
			add("folder", hits)
		}
	}
	return out, nil
}

func absDiff(a, b int64) int64 {
	if a > b {
		return a - b
	}
	return b - a
}

// ---- Looks like this -----------------------------------------------------

// LooksHit is a picture that looks like another, and how far (0: the same
// picture; up to LooksDistance).
type LooksHit struct {
	Hit
	Distance int `json:"distance"`
}

// Looks is the answer to "looks like this": the pictures found so far,
// closest first, how many of the place's pictures were compared out of how
// many, and whether every one was (each call reads more, within a budget;
// what it reads is kept as the duplicate finder keeps it).
type Looks struct {
	Hits    []LooksHit `json:"hits"`
	Checked uint64     `json:"checked"`
	Total   uint64     `json:"total"`
	Done    bool       `json:"done"`
}

// LooksDistance: how different two pictures' fingerprints may be (the
// duplicate finder allows 7; edits, crops of a few percent, other colours
// stay within this).
const LooksDistance = 16

// LooksBudget: how long one call may read pictures for.
const LooksBudget = 8 * time.Second

// MaxLooks pictures are given.
const MaxLooks = 500

// LooksLike finds pictures in place ("" everywhere, "local", a drive's
// name) that look like the one at path.
func (ld *Laserdot) LooksLike(path, place string) (*Looks, error) {
	scope := "kind:image"
	switch {
	case place == "local":
		scope += " volume:local"
	case place != "":
		scope += " volume:" + quoteValue(fold.Fold(place))
	}
	return ld.lookAlike(path, scope, LooksBudget, MaxLooks, false, false)
}

// savedOnly reads no file at all: the picture's own fingerprint and the
// others' must already be saved (Related on a drive); without its own, none.
func (ld *Laserdot) lookAlike(path, scope string, budget time.Duration, limit int, quick, savedOnly bool) (*Looks, error) {
	var target uint64
	if !savedOnly {
		ext := media.Extension(fold.Fold(filepath.Base(path)))
		g, ok := media.ImageGray(path, ext)
		if !ok {
			return nil, fmt.Errorf("%s cannot be read as a picture", filepath.Base(path))
		}
		target = media.PHash(&g)
	}
	cands, err := ld.dupeCandidates(DupeOptions{Scope: scope, MinSize: 1})
	if err != nil {
		return nil, err
	}
	cands = slices.DeleteFunc(cands, func(c cand) bool { return c.kind != media.Image || !media.HashableImage(c.ext) })
	store, err := ld.openFingerprintsAs(cands, quick)
	if err != nil {
		return nil, err
	}
	fps := store.fps
	if savedOnly {
		i := slices.IndexFunc(cands, func(c cand) bool { return c.path == path })
		if i < 0 || fps[i].Image == nil {
			_, _ = store.close()
			return &Looks{Hits: []LooksHit{}, Total: uint64(len(cands))}, nil
		}
		target = *fps[i].Image
	}
	var need []int
	for i := range cands {
		if !savedOnly && fps[i].Image == nil && fps[i].Flags&index.FPImageFailed == 0 {
			need = append(need, i)
		}
	}
	deadline := time.Now().Add(budget)
	run := &dupeRun{prog: func(string, uint64, uint64) {}, stop: func() bool { return time.Now().After(deadline) },
		current: func(string) {}, released: ld.released, found: func([]DupeGroup) {}, save: store.save}
	var rep DupeReport
	compute(cands, fps, need, &rep, "images", run, func(c *cand, fp *index.Fingerprint) (uint64, bool) {
		g, ok := media.ImageGray(c.path, c.ext)
		if !ok {
			fp.Flags |= index.FPImageFailed
			return 0, false
		}
		h := media.PHash(&g)
		fp.Image = &h
		if media.IsFlat(&g) {
			fp.Flags |= index.FPImageFlat
		}
		return 0, true
	})
	if _, err := store.close(); err != nil {
		return nil, err
	}
	out := &Looks{Hits: []LooksHit{}, Total: uint64(len(cands)), Done: true}
	type near struct {
		i, d int
	}
	var found []near
	for i := range cands {
		switch {
		case fps[i].Image != nil:
			out.Checked++
			if fps[i].Flags&index.FPImageFlat == 0 && cands[i].path != path {
				if d := media.Hamming(*fps[i].Image, target); d <= LooksDistance {
					found = append(found, near{i, d})
				}
			}
		case fps[i].Flags&index.FPImageFailed != 0:
			out.Checked++
		default:
			out.Done = false
		}
	}
	slices.SortFunc(found, func(a, b near) int {
		if a.d != b.d {
			return a.d - b.d
		}
		return strings.Compare(cands[a.i].path, cands[b.i].path)
	})
	ld.mu.RLock()
	defer ld.mu.RUnlock()
	for _, f := range found[:min(len(found), limit)] {
		if p, id, ok := ld.locate(cands[f.i].path); ok {
			out.Hits = append(out.Hits, LooksHit{p.hit(id), f.d})
		}
	}
	return out, nil
}

// MaxCopies is how many files one Copies call looks at (a screenful and more).
const MaxCopies = 400

// Copies says, for each file, how many other files indexed anywhere (this
// Mac and every drive plugged in) have the same name and the same size: a
// copy made by Finder or a backup keeps both (0.1.48, the owner's redesign:
// "2 copies" on the thumbnails). Files of no size, folders and files with no
// copy are left out. Nothing is read from the disks.
func (ld *Laserdot) Copies(paths []string) (map[string]int, error) {
	out := map[string]int{}
	ld.mu.RLock()
	defer ld.mu.RUnlock()
	places := ld.placesFor("")
	for i, path := range paths {
		if i >= MaxCopies {
			break
		}
		p, id, ok := ld.locate(path)
		if !ok {
			continue
		}
		h := p.hit(id)
		if h.IsDir || h.Size == 0 {
			continue
		}
		name := fold.Fold(filepath.Base(path))
		q := quoteValue(filepath.Base(path))
		n := 0
		for _, x := range places {
			bm, err := queryHits(x.s, q)
			if err != nil {
				continue
			}
			for it := bm.Iterator(); it.HasNext(); {
				o := x.hit(it.Next())
				if o.Path != path && !o.IsDir && o.Size == h.Size && fold.Fold(filepath.Base(o.Path)) == name {
					n++
				}
			}
		}
		if n > 0 {
			out[path] = n
		}
	}
	return out, nil
}
