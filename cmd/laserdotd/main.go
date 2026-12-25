// laserdotd is the index daemon (spec §13.2a).
//
//   - Denies itself network access before anything else (§7.1).
//   - Is the single writer of the index; the app and the CLI are clients.
//   - Serves JSON-line requests on a Unix socket (owner-only permissions).
package main

import (
	"fmt"
	"os"
	"os/signal"
	"path/filepath"
	"strconv"
	"syscall"
	"time"

	"github.com/jamalxcode/laserdotplus/internal/crash"

	"github.com/jamalxcode/laserdotplus/internal/core"
	"github.com/jamalxcode/laserdotplus/internal/daemon"
	"github.com/jamalxcode/laserdotplus/internal/ipc"
	"github.com/jamalxcode/laserdotplus/internal/sandbox"
	"github.com/jamalxcode/laserdotplus/internal/watch"
)

const usage = "laserdotd [--db PATH] [--socket PATH] [--poll SECONDS] [--no-watch] [--volumes DIR] [--volumes-any] [--volume-interval SECONDS] [--no-sandbox] [--check-network]"

func main() {
	if err := run(); err != nil {
		fmt.Fprintln(os.Stderr, "laserdotd:", err)
		os.Exit(1)
	}
}

func run() error {
	db, socket, noSandbox, noWatch, checkNetwork := core.DefaultDBPath(), "", false, false, false
	wopts := watch.DefaultOptions()
	vols := core.DefaultVolumeConfig()
	volumeEvery := 3 * time.Second
	args := os.Args[1:]
	for i := 0; i < len(args); i++ {
		next := func() (string, error) {
			if i+1 >= len(args) {
				return "", fmt.Errorf("%s needs a value", args[i])
			}
			i++
			return args[i], nil
		}
		var err error
		switch args[i] {
		case "--db":
			db, err = next()
		case "--socket":
			socket, err = next()
		case "--poll": // poll every N seconds instead of using file events
			var v string
			if v, err = next(); err == nil {
				var n int
				if n, err = strconv.Atoi(v); err == nil && n > 0 {
					wopts.ForcePoll, wopts.PollInterval = true, time.Duration(n)*time.Second
				} else {
					err = fmt.Errorf("--poll needs seconds")
				}
			}
		case "--volumes": // where drives mount (default /Volumes); tests use a folder
			vols.Dir, err = next()
		case "--volumes-any":
			vols.MountsOnly = false
		case "--volume-interval":
			var v string
			if v, err = next(); err == nil {
				var n int
				if n, err = strconv.Atoi(v); err == nil && n > 0 {
					volumeEvery = time.Duration(n) * time.Second
				} else {
					err = fmt.Errorf("--volume-interval needs seconds")
				}
			}
		case "--no-watch":
			noWatch = true
		case "--no-sandbox": // for debugging only; the app never passes it
			noSandbox = true
		case "--check-network": // says whether the OS blocks the network, then exits (the installer's test)
			checkNetwork = true
		case "--version":
			fmt.Println("laserdotd", daemon.Version)
			return nil
		case "-h", "--help":
			fmt.Println(usage)
			return nil
		default:
			return fmt.Errorf("unknown argument `%s`\n%s", args[i], usage)
		}
		if err != nil {
			return err
		}
	}
	if socket == "" {
		socket = ipc.SocketFor(db)
	}
	dir := filepath.Dir(socket)
	for _, d := range []string{dir, filepath.Dir(db)} {
		if err := os.MkdirAll(d, 0o700); err != nil {
			return err
		}
	}

	// 1. No network, before anything else runs (§7.1). On macOS this
	// re-executes laserdotd under the sandbox profile.
	if noSandbox {
		fmt.Fprintln(os.Stderr, "laserdotd: WARNING running without the network sandbox (--no-sandbox)")
	} else {
		e, err := sandbox.DenyNetwork(dir)
		if err != nil {
			return err
		}
		fmt.Fprintf(os.Stderr, "laserdotd: network access denied by the OS (%s)\n", e)
		if checkNetwork {
			fmt.Println("network blocked:", e)
			return nil
		}
	}

	// 2. One daemon per socket.
	if c := ipc.ConnectLive(socket); c != nil {
		c.Close()
		fmt.Fprintln(os.Stderr, "laserdotd: already running on", socket)
		return nil
	}

	// 3. One engine per index: an older one that no longer answers (left
	// behind by a force quit or an update) is stopped, or it keeps drives'
	// indexes open and the new one waits on them for ever.
	lock, err := daemon.TakeOver(filepath.Join(filepath.Dir(db), "laserdotd.lock"))
	if err != nil {
		return err
	}
	defer lock.Close()

	// A bug is caught, written beside the index (laserdotd-crash.log, never
	// sent anywhere; Save Diagnostics includes it) and the daemon carries on.
	crash.SetLog(filepath.Join(filepath.Dir(db), "laserdotd-crash.log"))

	// 4. The index (read as a background process: never at the expense of
	// the user's apps).
	background := daemon.StepBack()
	ld, err := core.Open(db)
	if err != nil {
		return err
	}
	defer ld.Close()
	ld.SetVolumeConfig(vols)
	// Indexes kept on this Mac for drives that are gone are deleted: now,
	// every minute, after mounts change, and when laserdotd quits.
	purge := func(when string) {
		for _, p := range ld.PurgeOffDriveIndexes() {
			fmt.Fprintf(os.Stderr, "laserdotd: deleted the index of a drive that is gone (%s): %s\n", when, p)
		}
	}
	purge("start")
	defer purge("quit")
	how := "rebuilt from SQLite"
	if ld.Stats().FromSnapshot {
		how = "mapped from the snapshot"
	}
	fmt.Fprintf(os.Stderr, "laserdotd: index %s\n", how)
	fmt.Fprintf(os.Stderr, "laserdotd: soft memory limit %d MB\n", daemon.SetMemoryLimit()>>20)
	fmt.Fprintf(os.Stderr, "laserdotd: running in the background (%s)\n", background)
	if q := ld.OpenReport().Quarantined; q != nil {
		fmt.Fprintf(os.Stderr, "laserdotd: index was damaged; moved to %s and rebuilt\n", *q)
	}
	st := ld.Stats()
	fmt.Fprintf(os.Stderr, "laserdotd: %d entries loaded in %d ms\n", st.Entries, st.LoadMS)

	// 5. Serve. The socket opens first: writing the snapshot after a rebuild
	// takes a while on a big index, and the app waits for an answer.
	srv, err := daemon.Listen(ld, socket)
	if err != nil {
		return err
	}
	// Serve from the snapshot: file-backed columns, not dirty memory.
	crash.Go("writing the snapshot", func() {
		if err := ld.Remap(); err != nil {
			fmt.Fprintln(os.Stderr, "laserdotd: could not write the snapshot:", err)
		}
	})
	if !noWatch {
		w := ld.Watch(wopts, core.WatchEvents{
			Started:    func(b watch.Backend) { fmt.Fprintln(os.Stderr, "laserdotd: watching with", b) },
			Error:      func(err error) { fmt.Fprintln(os.Stderr, "laserdotd: update failed:", err) },
			CanCatchUp: func() bool { return !srv.Paused() },
			Missed: func(u core.UpdateStats) {
				fmt.Fprintf(os.Stderr, "laserdotd: catch-up found %d changes the events missed; watching again\n",
					u.Added+u.Removed+u.Modified+u.Renamed)
			},
			Applied: func(u core.UpdateStats) {
				fmt.Fprintf(os.Stderr, "laserdotd: +%d −%d ~%d renamed %d (%d ms)\n", u.Added, u.Removed, u.Modified, u.Renamed, u.MS)
			},
		})
		defer w.Stop()
		srv.SetWatcher(w)
	}
	// Keep the snapshot current, so the next launch maps it: written once the
	// index has been quiet for a minute (or every 30 minutes of constant
	// change), and at quit.
	go crash.Keep("snapshot check", 5*time.Second, func() {
		for {
			select {
			case <-srv.Done():
				return
			case <-time.After(time.Minute):
			}
			purge("periodic check")
			if wrote, err := ld.CheckpointWhenQuiet(time.Now()); err != nil {
				fmt.Fprintln(os.Stderr, "laserdotd: could not write the snapshot:", err)
			} else if wrote {
				fmt.Fprintln(os.Stderr, "laserdotd: snapshot written")
			}
		}
	})

	defer ld.Checkpoint()
	srv.RunBackground(volumeEvery, func(m string) { fmt.Fprintln(os.Stderr, "laserdotd:", crash.Redact(m)) })
	sig := make(chan os.Signal, 1)
	signal.Notify(sig, syscall.SIGINT, syscall.SIGTERM)
	go func() {
		select {
		case <-sig:
			srv.Stop()
		case <-srv.Done():
		}
		// Stopping finishes what is being written; if something hangs (a
		// drive that stopped answering mid-read), it does not keep the old
		// engine alive — the owner's T5 EVO waited on one that ignored the
		// stop. The index is SQLite in WAL mode: leaving now loses nothing
		// committed. A second signal leaves at once.
		time.AfterFunc(10*time.Second, func() {
			fmt.Fprintln(os.Stderr, "laserdotd: stopping took too long; leaving now")
			os.Exit(0)
		})
		<-sig
		os.Exit(0)
	}()
	fmt.Fprintln(os.Stderr, "laserdotd: listening on", socket)
	return srv.Serve()
}
