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
		"addons/good/metadata.yaml":                        "name: good\nversion: 1.0.0\n",
		"addons/good/conditional/a.cue":                    "// +if parameter.x\n// +if-label=X\n// +if-text=x is on\n",
		"addons/docs/metadata.yaml":                        "name: docs\nversion: 1.0.0\n",
		"addons/docs/docs/definitions/nope.md":             "Extra prose for a definition the addon doesn't have.\n",
		"addons/good/definitions/b.cue":                    "\"b\": {}\n",
		"addons/bad/conditional/a.cue":                     "// +if parameter.x\n// +if-label=X\n",
		"experimental/addons/worse/definitions/c.cue":      "// +if-label=X\n",
		"experimental/addons/worse/variants/major/2/d.cue": "// +if-text=major is 2\n",
		"experimental/addons/worse/definitions/c_test.cue": "// +if-label=tests are not definitions\n",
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
	} {
		if !strings.Contains(got, want) {
			t.Errorf("want a problem for %s, got:\n%s", strings.TrimSuffix(want, ": "), got)
		}
	}
	if len(problems) != 4 {
		t.Errorf("want 4 problems, got %d:\n%s", len(problems), got)
	}
}

// -check fails a path that isn't a catalog, rather than passing it with nothing checked.
func TestCheckNotACatalog(t *testing.T) {
	if problems, _ := checkConditions(t.TempDir()); len(problems) == 0 {
		t.Fatal("want a problem for a directory with no addons/")
	}
}

// -check lints metadata.cue as vela def test and vela addon package do: a scenario without an example fails it.
func TestCheckLintsConditions(t *testing.T) {
	repo := t.TempDir()
	for f, body := range map[string]string{
		"addons/demo/metadata.yaml":              "name: demo\nversion: 1.0.0\ndescription: Demo\nsystem:\n  vela: \">=1.12.0-alpha.3\"\n",
		"addons/demo/parameter.cue":              "parameter: {\n\textras: *false | bool\n}\n",
		"addons/demo/metadata.cue":               "scenarios: extras: {label: \"Extras\", when: parameter.extras}\ndefinitions: [{name: \"demo-extra\", scenario: \"extras\"}]\n",
		"addons/demo/definitions/demo-extra.cue": "\"demo-extra\": {type: \"trait\", attributes: {}}\ntemplate: parameter: {}\n",
	} {
		if err := writeFile(filepath.Join(repo, f), []byte(body)); err != nil {
			t.Fatal(err)
		}
	}
	problems, _ := checkConditions(repo)
	got := strings.Join(problems, "\n")
	if !strings.Contains(got, "addons/demo/metadata.cue: scenarios.extras") || !strings.Contains(got, "example is required") {
		t.Errorf("want the missing example reported against metadata.cue, got:\n%s", got)
	}
}
