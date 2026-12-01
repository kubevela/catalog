package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// A crate-backed definition (KEP-2.20) in definitions/ is keyed by its short name, with its crate and apiVersion in
// its attributes; KubeVela stores it as <crate>-<apiVersion>-<name> and it is referenced as <crate>/<apiVersion>/<name>:
// it loads, its page and the overview name it that way, and the page says to.
func TestCrateDefinition(t *testing.T) {
	a, err := LoadAddon(filepath.Join("testdata", "sample", "addon"))
	if err != nil {
		t.Fatal(err)
	}
	var d Definition
	for _, x := range a.Definitions {
		if x.File == "sample-v1alpha1-worker" {
			d = x
		}
	}
	if d.Err != nil {
		t.Fatalf("doesn't load: %v", d.Err)
	}
	if d.Name != "sample-v1alpha1-worker" || d.Crate != "sample" || d.APIVersion != "v1alpha1" || d.Kind != "component" {
		t.Fatalf("got name %q crate %q apiVersion %q kind %q", d.Name, d.Crate, d.APIVersion, d.Kind)
	}
	if got := d.Type(); got != "sample/v1alpha1/worker" {
		t.Errorf("Type() = %q, want sample/v1alpha1/worker", got)
	}
	if len(d.Fields) != 1 || d.Fields[0].Name != "image" {
		t.Errorf("want its one parameter, image; got %d fields", len(d.Fields))
	}

	rel := &Release{Version: "1.0.0", Tag: "release/sample/1.0.0", Path: "addons/sample", Minors: []string{"1.12"}, Included: true}
	p := Page{Name: "sample", Release: rel, History: []*Release{rel}, Latest: true, Config: testConfig(t)}
	out, err := Render(a, p)
	if err != nil {
		t.Fatal(err)
	}
	page, ok := out["definitions/sample-v1alpha1-worker.md"]
	if !ok {
		t.Fatal("the page is named for the file, the stored name")
	}
	for _, want := range []string{
		"title: sample/v1alpha1/worker\n",
		"type: sample/v1alpha1/worker\n",
		"`sample-v1alpha1-worker`",
		"a failed Job is retried",
	} {
		if !strings.Contains(page, want) {
			t.Errorf("page lacks %q:\n%s", want, page)
		}
	}
	if !strings.Contains(out["index.md"], "| [`sample/v1alpha1/worker`](./definitions/sample-v1alpha1-worker) | Component |") {
		t.Errorf("the overview's table names it by its type:\n%s", out["index.md"])
	}
}

// A definition that sets one of crate and apiVersion, or is keyed by its full name rather than its short one, is
// refused: it would install under the wrong name, so its page says it doesn't load.
func TestCrateDefinitionMismatch(t *testing.T) {
	for _, c := range []struct{ name, attrs, want string }{
		{"crate without apiVersion", `a: {type: "trait", attributes: {crate: "x"}}`, "set both or neither"},
		{"apiVersion without crate", `a: {type: "trait", attributes: {apiVersion: "v1alpha1"}}`, "set both or neither"},
		{"keyed by its full name", `"x-v1alpha1-a": {type: "trait", attributes: {crate: "x", apiVersion: "v1alpha1"}}`, "short name"},
	} {
		t.Run(c.name, func(t *testing.T) {
			f := filepath.Join(t.TempDir(), "d.cue")
			if err := os.WriteFile(f, []byte(c.attrs+"\ntemplate: parameter: {}\n"), 0o600); err != nil {
				t.Fatal(err)
			}
			if _, err := loadDefinition(f); err == nil || !strings.Contains(err.Error(), c.want) {
				t.Errorf("want an error saying %q, got %v", c.want, err)
			}
		})
	}
}

// A mismatched crate-backed definition keeps the addon's other pages: its own page says it doesn't load, and why.
func TestCrateDefinitionMismatchPage(t *testing.T) {
	dir := t.TempDir()
	for name, body := range map[string]string{
		"metadata.yaml":         "name: x\nversion: 1.0.0\n",
		"definitions/x-a.cue":   `"x-v1alpha1-a": {type: "trait", attributes: {crate: "x", apiVersion: "v1alpha1"}}` + "\ntemplate: parameter: {}\n",
		"definitions/x-app.cue": `"x-app": {type: "component", attributes: {}}` + "\ntemplate: parameter: {}\n",
	} {
		if err := writeFile(filepath.Join(dir, name), []byte(body)); err != nil {
			t.Fatal(err)
		}
	}
	a, err := LoadAddon(dir)
	if err != nil {
		t.Fatal(err)
	}
	rel := &Release{Version: "1.0.0", Tag: "release/x/1.0.0", Path: "addons/x", Minors: []string{"1.12"}, Included: true}
	out, err := Render(a, Page{Name: "x", Release: rel, History: []*Release{rel}, Latest: true, Config: testConfig(t)})
	if err != nil {
		t.Fatal(err)
	}
	page := out["definitions/x-a.md"]
	for _, want := range []string{"title: x-a\n", ":::danger Doesn't load", "key the definition by its short name"} {
		if !strings.Contains(page, want) {
			t.Errorf("page lacks %q:\n%s", want, page)
		}
	}
	if strings.Contains(page, "**Use it as**") {
		t.Error("a definition that doesn't load has no usage")
	}
	if !strings.Contains(out["index.md"], "| [`x-a`](./definitions/x-a) |  | Doesn't load: see its page. |") {
		t.Errorf("the overview's row says it doesn't load:\n%s", out["index.md"])
	}
	if _, ok := out["definitions/x-app.md"]; !ok {
		t.Error("the addon's other definitions keep their pages")
	}
}
