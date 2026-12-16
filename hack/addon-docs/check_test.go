package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// -check reports every file whose condition lines aren't set together, across both addon directories, and an addon
// the generator would refuse.
func TestCheckConditions(t *testing.T) {
	repo := t.TempDir()
	for f, body := range map[string]string{
		"addons/good/metadata.yaml":                                    "name: good\nversion: 1.0.0\n",
		"addons/good/conditional/a.cue":                                "// +if parameter.x\n// +if-label=X\n// +if-text=x is on\n",
		"addons/docs/metadata.yaml":                                    "name: docs\nversion: 1.0.0\n",
		"addons/docs/docs/definitions/nope.md":                         "Extra prose for a definition the addon doesn't have.\n",
		"addons/good/definitions/b.cue":                                "\"b\": {}\n",
		"addons/bad/conditional/a.cue":                                 "// +if parameter.x\n// +if-label=X\n",
		"experimental/addons/worse/definitions/c.cue":                  "// +if-label=X\n",
		"experimental/addons/worse/variants/major/2/d.cue":             "// +if-text=major is 2\n",
		"experimental/addons/worse/definitions/c_test.cue":             "// +if-label=tests are not definitions\n",
		"experimental/addons/worse/crates/k/v1/definitions/e.cue":      "// +if-label=X\n",
		"experimental/addons/worse/crates/k/v1/definitions/e_test.cue": "// +if-label=tests are not definitions\n",
	} {
		p := filepath.Join(repo, f)
		if err := os.MkdirAll(filepath.Dir(p), 0o750); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(p, []byte(body), 0o600); err != nil {
			t.Fatal(err)
		}
	}
	problems, checked := checkConditions(repo)
	if checked != 4 {
		t.Errorf("checked %d addons, want 4", checked)
	}
	got := strings.Join(problems, "\n")
	for _, want := range []string{
		"addons/bad/conditional/a.cue: ",
		"addons/docs/docs/definitions/nope.md: ",
		"experimental/addons/worse/definitions/c.cue: ",
		"experimental/addons/worse/variants/major/2/d.cue: ",
		"experimental/addons/worse/crates/k/v1/definitions/e.cue: ",
	} {
		if !strings.Contains(got, want) {
			t.Errorf("want a problem for %s, got:\n%s", strings.TrimSuffix(want, ": "), got)
		}
	}
	if len(problems) != 5 {
		t.Errorf("want 5 problems, got %d:\n%s", len(problems), got)
	}
}

// -check fails a path that isn't a catalog, rather than passing it with nothing checked.
func TestCheckNotACatalog(t *testing.T) {
	if problems, _ := checkConditions(t.TempDir()); len(problems) == 0 {
		t.Fatal("want a problem for a directory with no addons/")
	}
}
