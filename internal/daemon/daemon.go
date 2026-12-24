// Package daemon serves the index over the IPC socket (spec §13.2a). It is
// the single writer of the index; the app and the CLI are clients.
package daemon

import (
	"bufio"
	"encoding/json"
	"errors"
	"fmt"
	"github.com/jamalxcode/laserdotplus/internal/crash"
	"net"
	"os"
	"path/filepath"
	"runtime/debug"
	"sync"
	"sync/atomic"
	"time"

	"github.com/jamalxcode/laserdotplus/internal/core"
	"github.com/jamalxcode/laserdotplus/internal/index"
	"github.com/jamalxcode/laserdotplus/internal/ipc"
	"github.com/jamalxcode/laserdotplus/internal/sandbox"
)

// Version of laserdot.
// Version is stamped at build time (app/scripts/build-go.sh, -X) with the
// app's version; the app replaces a running daemon that reports another.
var Version = "dev"

// maxLine bounds one request. Most are short, but a duplicate cleanup lists
// every file to move and every copy kept (tens of thousands of paths): the
// app sends those in batches, and this leaves room for a big batch while
// still stopping a runaway client.
const maxLine = 64 << 20

// Server answers requests for one index.
type Server struct {
	ld *core.Laserdot
	// paused: background work (Tier 2) waits — on battery, hot, or in Low
	// Power Mode, as the app reports.
	paused atomic.Bool
	// watcher keeps the index current (nil when not watching).
	watcher *core.Watcher
	socket  string
	ln      net.Listener
	once    sync.Once
	done    chan struct{}
	conns   sync.WaitGroup
}

// Listen opens the socket (owner-only) for ld. An existing live daemon on
// the socket is an error; a stale socket file is replaced.
func Listen(ld *core.Laserdot, socket string) (*Server, error) {
	if err := os.MkdirAll(filepath.Dir(socket), 0o700); err != nil {
		return nil, err
	}
	if c := ipc.ConnectLive(socket); c != nil {
		c.Close()
		return nil, fmt.Errorf("already running on %s", socket)
	}
	os.Remove(socket)
	ln, err := net.Listen("unix", socket)
	if err != nil {
		return nil, err
	}
	if err := os.Chmod(socket, 0o600); err != nil {
		ln.Close()
		return nil, err
	}
	return &Server{ld: ld, socket: socket, ln: ln, done: make(chan struct{})}, nil
}

// SetWatcher attaches the watcher (status reports its backend, roots
// changes restart it).
func (s *Server) SetWatcher(w *core.Watcher) { s.watcher = w }

func (s *Server) rootsChanged() {
	if s.watcher != nil {
		s.watcher.RootsChanged()
	}
}

// RunBackground starts the Tier 2 and mount loops until Stop. log may be
// nil.
func (s *Server) RunBackground(volumeEvery time.Duration, log func(string)) {
	if log == nil {
		log = func(string) {}
	}
	// Tier 2 at idle: a few files at a time, never on the indexing path.
	go crash.Keep("deep probe", 5*time.Second, func() {
		for {
			select {
			case <-s.done:
				return
			case <-time.After(2 * time.Minute):
			}
			if s.paused.Load() {
				continue
			}
			st, err := s.ld.DeepProbe(20)
			if err != nil {
				log("deep probe failed: " + err.Error())
			} else if st.Updated > 0 {
				log(fmt.Sprintf("deep probe: %d files updated (%d left)", st.Updated, st.Remaining))
			}
		}
	})
	if volumeEvery <= 0 {
		return
	}
	go crash.Keep("drive watch", 5*time.Second, func() {
		for {
			attached, gone := s.ld.SyncDrives()
			for _, m := range attached {
				log("attached drive " + m)
			}
			for _, m := range gone {
				log("detached drive " + m)
			}
			if len(gone) > 0 {
				// A drive left: its index kept on this Mac (read-only
				// drives) goes too.
				for _, p := range s.ld.PurgeOffDriveIndexes() {
					log("deleted the index of a drive that is gone: " + p)
				}
			}
			if len(attached)+len(gone) > 0 {
				s.rootsChanged()
			}
			select {
			case <-s.done:
				return
			case <-time.After(volumeEvery):
			}
		}
	})
}

// Paused: background work waits (battery, heat, Low Power Mode).
func (s *Server) Paused() bool { return s.paused.Load() }

func (s *Server) catchUp() *ipc.CatchUp {
	if s.watcher == nil {
		return nil
	}
	h := s.watcher.Health()
	return &ipc.CatchUp{LastCatchUp: h.LastCatchUp, Missed: h.Missed, Restarts: h.Restarts}
}

func (s *Server) watcherName() string {
	if s.watcher == nil {
		return "None"
	}
	return s.watcher.Backend()
}

// Serve accepts connections until Stop (or a shutdown request).
func (s *Server) Serve() error {
	for {
		c, err := s.ln.Accept()
		if err != nil {
			select {
			case <-s.done:
				s.conns.Wait()
				return nil
			default:
			}
			if errors.Is(err, net.ErrClosed) {
				return nil
			}
			return err
		}
		s.conns.Add(1)
		go func() {
			defer s.conns.Done()
			s.serveConn(c)
		}()
	}
}

// Stop closes the socket; Serve returns once open requests finish.
func (s *Server) Stop() {
	s.once.Do(func() {
		close(s.done)
		s.ln.Close()
		os.Remove(s.socket)
	})
}

// Done is closed when the server stops.
func (s *Server) Done() <-chan struct{} { return s.done }

func (s *Server) serveConn(c net.Conn) {
	defer c.Close()
	sc := bufio.NewScanner(c)
	sc.Buffer(make([]byte, 64<<10), maxLine)
	w := bufio.NewWriter(c)
	// The connection closes when the server stops; the watcher ends with
	// the connection (one per client would otherwise pile up).
	left := make(chan struct{})
	defer close(left)
	go func() {
		select {
		case <-s.done:
			c.Close()
		case <-left:
		}
	}()
	for sc.Scan() {
		var req ipc.Request
		var resp ipc.Response
		if err := json.Unmarshal(sc.Bytes(), &req); err != nil {
			resp = fail(&ipc.RemoteError{Message: "bad request: " + err.Error(), Code: "bad_request"})
		} else {
			resp = s.Handle(&req)
		}
		line, _ := json.Marshal(resp)
		w.Write(line)
		w.WriteByte('\n')
		if w.Flush() != nil {
			return
		}
		if req.Op == ipc.OpShutdown && resp.OK {
			s.Stop()
			return
		}
	}
}

func ok(v any) ipc.Response {
	b, err := json.Marshal(v)
	if err != nil {
		return fail(ipc.ErrorOf(err))
	}
	return ipc.Response{OK: true, Result: b}
}

func fail(e *ipc.RemoteError) ipc.Response { return ipc.Response{Error: e} }

func badRequest(err error) ipc.Response {
	return fail(&ipc.RemoteError{Message: "bad request: " + err.Error(), Code: "bad_request"})
}

func deref(p *string) string {
	if p == nil {
		return ""
	}
	return *p
}

func result(v any, err error) ipc.Response {
	if err != nil {
		return fail(ipc.ErrorOf(err))
	}
	return ok(v)
}

// Handle answers one request. A bug in it is caught and recorded (crash
// log) and answered as an error; the daemon carries on. If the bug left the
// index locked, the daemon exits so the app starts a fresh one, rather than
// hanging.
func (s *Server) Handle(req *ipc.Request) (resp ipc.Response) {
	defer func() {
		if v := recover(); v != nil {
			crash.Record("request "+req.Op, v, debug.Stack())
			resp = fail(&ipc.RemoteError{
				Message: fmt.Sprintf("Laserdot hit a bug in %q and kept running (details in Save Diagnostics): %v", req.Op, v),
				Code:    "internal",
			})
			if !s.ld.Healthy(3 * time.Second) {
				crash.Record("health check", "the index stayed locked after the bug: restarting laserdotd", nil)
				s.Stop()
				go func() { time.Sleep(200 * time.Millisecond); os.Exit(3) }()
			}
		}
	}()
	return s.handle(req)
}

// panicOnOp: tests make this op hit a bug.
var panicOnOp string

func (s *Server) handle(req *ipc.Request) ipc.Response {
	if panicOnOp != "" && req.Op == panicOnOp {
		var m map[string]int
		m["bug"]++ // a real runtime panic: assignment to a nil map
	}
	switch req.Op {
	case ipc.OpPing:
		return ok("pong")
	case ipc.OpStatus:
		st := ipc.Status{
			Protocol: ipc.ProtocolVersion, Version: Version, PID: os.Getpid(),
			NetworkDenied: sandbox.IsEnforced(), Watcher: s.watcherName(), CatchUp: s.catchUp(),
			DB: s.ld.DBPath(), Entries: s.ld.Stats().Entries, BugsCaught: crash.Count(),
			Changes: s.ld.Changes(),
		}
		if p := s.ld.Progress(); p != nil {
			st.Indexing = &ipc.IndexProgress{Root: p.Root, Phase: p.Phase, Done: p.Done, Total: p.Total}
		}
		if p := s.ld.DupeProgress(); p != nil {
			st.Dupes = &ipc.DupeProgress{Phase: p.Phase, Done: p.Done, Total: p.Total, Current: p.Current}
		}
		return ok(st)
	case ipc.OpSearch:
		srt, valid := index.ParseSort(req.Sort)
		if !valid {
			return fail(&ipc.RemoteError{Message: fmt.Sprintf("unknown sort `%s`", req.Sort), Code: "bad_request"})
		}
		opts := core.SearchOptions{
			Page:         index.Page{Sort: srt, Reverse: req.Reverse, Offset: max(req.Offset, 0), Limit: max(req.LimitOr(), 0)},
			TypoFallback: req.TypoOr(),
		}
		return result(s.ld.Search(req.Query, opts))
	case ipc.OpIndex:
		defer s.rootsChanged()
		// A full index builds the index in memory; serve it from the
		// snapshot instead (file-backed pages, as after a restart) and give
		// the build's memory back to the system.
		defer func() {
			crash.Go("writing the snapshot", func() {
				_ = s.ld.Remap()
				debug.FreeOSMemory()
			})
		}()
		return result(s.ld.Index(req.Path))
	case ipc.OpRefresh:
		return result(s.ld.Refresh())
	case ipc.OpRoots:
		return result(s.ld.Roots())
	case ipc.OpShutdown:
		return ok("bye")
	case ipc.OpDrives:
		return ok(s.ld.Drives())
	case ipc.OpDriveIndex:
		defer s.rootsChanged()
		return result(s.ld.CreateDriveIndex(req.Mount, core.DriveOptions{Passphrase: deref(req.Passphrase)}))
	case ipc.OpDriveAttach:
		defer s.rootsChanged()
		return result(s.ld.AttachDrive(req.Mount, deref(req.Passphrase)))
	case ipc.OpDriveDelete:
		defer s.rootsChanged()
		return result(s.ld.DeleteDriveIndex(req.Mount))
	case ipc.OpDriveEject:
		defer s.rootsChanged()
		if err := s.ld.EjectDrive(req.Mount); err != nil {
			return fail(ipc.ErrorOf(err))
		}
		return ok("ejected")
	case ipc.OpDupesStop:
		return ok(s.ld.StopDuplicates())
	case ipc.OpDupesFound:
		return ok(s.ld.DupeFound())
	case ipc.OpDupes:
		opts := core.DefaultDupeOptions()
		if len(req.Options) > 0 {
			if err := json.Unmarshal(req.Options, &opts); err != nil {
				return badRequest(err)
			}
		}
		return result(s.ld.FindDuplicates(opts))
	case ipc.OpCleanupPlan:
		var cr core.CleanupRequest
		if err := json.Unmarshal(req.Request, &cr); err != nil {
			return badRequest(err)
		}
		return ok(s.ld.PlanCleanup(cr))
	case ipc.OpDetails:
		return result(s.ld.Details(req.Path))
	case ipc.OpFileTimes:
		return ok(s.ld.FileTimes(req.Paths))
	case ipc.OpByOpened:
		return result(s.ld.ByOpened(req.Query, req.Offset, req.LimitOr(), req.Reverse))
	case ipc.OpWaitChange:
		return ok(s.ld.WaitChange(uint64(max(req.Offset, 0)), 25*time.Second))
	case ipc.OpBroken:
		return result(s.ld.Broken(req.Query))
	case ipc.OpChecksumStatus:
		return result(s.ld.ChecksumStatus(req.Mount))
	case ipc.OpChecksumSave:
		return result(s.ld.SaveChecksums(req.Mount))
	case ipc.OpChecksumCheck:
		return result(s.ld.CheckChecksums(req.Mount))
	case ipc.OpChecksumProgress:
		return ok(s.ld.ChecksumProgress())
	case ipc.OpChecksumStop:
		s.ld.StopChecksums()
		return ok(true)
	case ipc.OpJunkFound:
		return ok(s.ld.JunkFound(req.Offset))
	case ipc.OpJunkIndexed:
		return ok(s.ld.JunkIndexed(req.Path))
	case ipc.OpJunkStop:
		s.ld.StopJunk()
		return ok(true)
	case ipc.OpJunk:
		return result(s.ld.Junk(req.Path))
	case ipc.OpStorage:
		limit := 50
		if req.Limit != nil {
			limit = *req.Limit
		}
		rep, err := s.ld.Storage(req.Path, limit)
		if err != nil {
			return fail(ipc.ErrorOf(err))
		}
		return ok(rep)
	case ipc.OpBackground:
		if req.Paused != nil {
			s.paused.Store(*req.Paused)
			s.ld.SetBackgroundPaused(*req.Paused)
		}
		return ok(map[string]bool{"paused": s.paused.Load()})
	case ipc.OpRefine:
		return result(s.ld.Refinements(req.Query))
	case ipc.OpRelax:
		return ok(s.ld.RelaxQuery(req.Query, req.Paths))
	case ipc.OpSimilar:
		return result(s.ld.SimilarBy(req.Path, req.By))
	case ipc.OpHistogram:
		return result(s.ld.Histogram(req.Query, req.By))
	case ipc.OpCommon:
		return result(s.ld.Common(req.Paths))
	case ipc.OpSuggest:
		return ok(s.ld.Suggest(req.Query, req.Cursor, req.Place))
	case ipc.OpGroups:
		return result(s.ld.Groups(req.Query, req.By, req.LimitOr()))
	case ipc.OpFolderSummary:
		return result(s.ld.SummarizeFolder(req.Path))
	case ipc.OpOdd:
		return result(s.ld.OddOnesOut(req.Place))
	case ipc.OpCopies:
		return result(s.ld.Copies(req.Paths))
	case ipc.OpRelated:
		return result(s.ld.Related(req.Path))
	case ipc.OpLooksLike:
		return result(s.ld.LooksLike(req.Path, req.Place))
	case ipc.OpCompare:
		var cr ipc.CompareRequest
		if err := json.Unmarshal(req.Request, &cr); err != nil {
			return fail(ipc.ErrorOf(fmt.Errorf("compare needs a request: %v", err)))
		}
		if cr.Limit <= 0 {
			cr.Limit = 2000
		}
		return result(s.ld.Compare(cr.A, cr.B, cr.Scope, cr.Mode, cr.Limit))
	case ipc.OpTouched:
		if req.Path == "" {
			return fail(ipc.ErrorOf(fmt.Errorf("touched needs a folder")))
		}
		return result(s.ld.ApplyChanges([]core.Change{{Path: req.Path}}))

	}
	return fail(&ipc.RemoteError{
		Message: fmt.Sprintf("`%s` is not supported by this laserdotd yet", req.Op),
		Code:    "unsupported",
	})
}
