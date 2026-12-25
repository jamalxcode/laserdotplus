package index

import (
	"database/sql"
	"os"
	"path/filepath"
	"testing"

	"github.com/jamalxcode/laserdotplus/internal/scan"
)

// A drive's index uses SQLite's plain rollback journal: no memory-mapped
// -shm file and no -wal file on the drive (a slow SD card wedged under the
// mapped file on Windows), even for an index made before, in WAL mode.
func TestADrivesIndexKeepsNoWALFilesOnTheDrive(t *testing.T) {
	mount := t.TempDir()
	path := filepath.Join(mount, ".laserdot", "index.db")
	os.MkdirAll(filepath.Dir(path), 0o755)

	// An older index, made in WAL mode.
	old, err := OpenDrive(path, mount)
	if err != nil {
		t.Fatal(err)
	}
	old.Close()
	c, err := sql.Open("sqlite", "file:"+path)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := c.Exec("PRAGMA journal_mode=WAL"); err != nil {
		t.Fatal(err)
	}
	c.Close()
	if mode := journalMode(t, path); mode != "wal" {
		t.Fatalf("the older index is in %q mode, not wal", mode)
	}

	db, err := OpenDrive(path, mount)
	if err != nil {
		t.Fatal(err)
	}
	if err := db.ReplaceRoot(mount, []scan.Entry{{Path: mount, Parent: -1, IsDir: true}, {Path: filepath.Join(mount, "a.jpg"), Parent: 0, Size: 1}}, nil); err != nil {
		t.Fatal(err)
	}
	for _, ext := range []string{"-wal", "-shm"} {
		if _, err := os.Stat(path + ext); err == nil {
			t.Errorf("index.db%s is on the drive while it is open", ext)
		}
	}
	db.Close()
	for _, ext := range []string{"-wal", "-shm", "-journal"} {
		if _, err := os.Stat(path + ext); err == nil {
			t.Errorf("index.db%s was left on the drive", ext)
		}
	}
	if mode := journalMode(t, path); mode != "delete" {
		t.Errorf("the drive's index is in %q mode, not delete", mode)
	}

	// This computer's own index keeps WAL.
	sys := filepath.Join(t.TempDir(), "index.db")
	own, _, err := Open(sys)
	if err != nil {
		t.Fatal(err)
	}
	own.Close()
	if mode := journalMode(t, sys); mode != "wal" {
		t.Errorf("this computer's index is in %q mode, not wal", mode)
	}
}

func journalMode(t *testing.T, path string) string {
	t.Helper()
	c, err := sql.Open("sqlite", "file:"+path+"?mode=ro")
	if err != nil {
		t.Fatal(err)
	}
	defer c.Close()
	var mode string
	if err := c.QueryRow("PRAGMA journal_mode").Scan(&mode); err != nil {
		t.Fatal(err)
	}
	return mode
}
