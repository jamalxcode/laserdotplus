package scan

import (
	"os"
	"path/filepath"
	"testing"
)

func TestDescribesAVolume(t *testing.T) {
	dir, _ := filepath.EvalSymlinks(t.TempDir())
	v, err := VolumeAt(dir)
	if err != nil {
		t.Fatal(err)
	}
	if v.TotalBytes == 0 || v.FreeBytes > v.TotalBytes || v.FSType == "" || v.Dev == 0 && v.Name == "" {
		t.Errorf("%+v", v)
	}
	if err := os.MkdirAll(filepath.Join(dir, "vols/Archive"), 0o755); err != nil {
		t.Fatal(err)
	}
	write(t, filepath.Join(dir, "vols/not-a-folder"), "x")
	if vs := ListVolumes(filepath.Join(dir, "vols"), true); len(vs) != 0 {
		t.Errorf("plain folders are not mount points: %+v", vs)
	}
	vs := ListVolumes(filepath.Join(dir, "vols"), false)
	if len(vs) != 1 || vs[0].Name != "Archive" || vs[0].Mount != filepath.Join(dir, "vols/Archive") {
		t.Errorf("%+v", vs)
	}
	if ListVolumes(filepath.Join(dir, "missing"), false) != nil {
		t.Error("missing folder has volumes")
	}
}

func TestSameContainer(t *testing.T) {
	for _, c := range []struct {
		a, b string
		want bool
	}{
		{"/dev/disk3s1s1", "/dev/disk3s3", true},
		{"/dev/disk3s1s1", "/dev/disk7s1", false},
		{"/dev/disk3s1s1", "/dev/disk33s1", false},
		{"map auto_home", "/dev/disk3s3", false},
	} {
		if got := sameContainer(c.a, c.b); got != c.want {
			t.Errorf("%s %s: %v", c.a, c.b, got)
		}
	}
}

func TestOnlyVolumesListsOnlyThose(t *testing.T) {
	dir := t.TempDir()
	for _, n := range []string{"LDPlus", "Personal"} {
		if err := os.Mkdir(filepath.Join(dir, n), 0o755); err != nil {
			t.Fatal(err)
		}
	}
	if got := ListVolumes(dir, false); len(got) != 2 {
		t.Fatalf("without the setting: %d volumes, want 2", len(got))
	}
	t.Setenv("LASERDOT_ONLY_VOLUMES", filepath.Join(dir, "LDPlus"))
	got := ListVolumes(dir, false)
	if len(got) != 1 || filepath.Base(got[0].Mount) != "LDPlus" {
		t.Fatalf("with LASERDOT_ONLY_VOLUMES: %+v, want only LDPlus", got)
	}
}
