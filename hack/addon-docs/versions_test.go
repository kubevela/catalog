package main

import (
	"os/exec"
	"path/filepath"
	"testing"
)

// A verified and an experimental addon of one name: each release is read from the directory whose metadata.yaml has
// its version, whichever directories its tag holds.
func TestReleasesReadTheirOwnDirectory(t *testing.T) {
	repo := t.TempDir()
	run := func(args ...string) {
		t.Helper()
		cmd := exec.Command("git", append([]string{"-C", repo, "-c", "user.name=t", "-c", "user.email=t@t"}, args...)...)
		if out, err := cmd.CombinedOutput(); err != nil {
			t.Fatalf("git %v: %v: %s", args, err, out)
		}
	}
	write := func(path, body string) {
		t.Helper()
		if err := writeFile(filepath.Join(repo, path), []byte(body)); err != nil {
			t.Fatal(err)
		}
	}
	run("init", "-q")
	write("experimental/addons/x/metadata.yaml", "name: x\nversion: 0.1.0\n")
	run("add", "-A")
	run("commit", "-q", "-m", "0.1.0")
	run("tag", "release/x/0.1.0")
	write("addons/x/metadata.yaml", "name: x\nversion: 3.0.2\n")
	run("add", "-A")
	run("commit", "-q", "-m", "3.0.2")
	run("tag", "release/x/3.0.2")
	write("experimental/addons/x/metadata.yaml", "name: x\nversion: 4.0.0\n")
	run("commit", "-q", "-am", "4.0.0")
	run("tag", "release/x/4.0.0")
	// A tag whose metadata names another version (a hand-made tag) keeps the verified directory first.
	run("tag", "release/x/3.0.3")

	rels, err := Releases(repo, "x")
	if err != nil {
		t.Fatal(err)
	}
	want := map[string]string{
		"4.0.0": "experimental/addons/x",
		"3.0.3": "addons/x",
		"3.0.2": "addons/x",
		"0.1.0": "experimental/addons/x",
	}
	if len(rels) != len(want) {
		t.Fatalf("got %d releases, want %d", len(rels), len(want))
	}
	for _, r := range rels {
		if r.Path != want[r.Version] {
			t.Errorf("%s: read from %s, want %s", r.Version, r.Path, want[r.Version])
		}
	}
}
