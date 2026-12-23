package main

import (
	"encoding/json"
	"path/filepath"
	"strings"
	"testing"
)

// An addon with a verified release and a newer experimental one lands on the verified release, as vela addon enable
// installs it from the default registry; the experimental release has pages of its own, marked as such.
func TestVerifiedReleaseLands(t *testing.T) {
	exp := &Release{Version: "4.0.0", Tag: "release/sample/4.0.0", Path: "experimental/addons/sample", Minors: []string{"1.12"}, Included: true}
	ver := &Release{Version: "3.0.3", Tag: "release/sample/3.0.3", Path: "addons/sample", Minors: []string{"1.12"}, Included: true}
	history := []*Release{exp, ver}
	if got := landing(history); got != ver {
		t.Fatalf("lands on %s, want the verified 3.0.3", got.Version)
	}
	if got := landing([]*Release{exp}); got != exp {
		t.Errorf("an addon only in experimental lands on %v, want its newest release", got)
	}

	a, err := LoadAddon(filepath.Join("testdata", "sample", "addon"))
	if err != nil {
		t.Fatal(err)
	}
	p := Page{Name: "sample", Release: ver, History: history, Latest: true, Config: testConfig(t)}
	out, err := Render(a, p)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(out["index.md"], "sample 4.0.0 is in the experimental registry: [its pages](/addons/catalog/sample/4.0.0/).") {
		t.Errorf("the verified overview doesn't point at the experimental release:\n%s", out["index.md"])
	}
	if strings.Contains(out["index.md"], ":::caution Experimental") {
		t.Error("the verified overview says it is experimental")
	}
	for _, want := range []string{"| [4.0.0](/addons/catalog/sample/4.0.0/) (experimental) |", "| [3.0.3](/addons/catalog/sample/) |"} {
		if !strings.Contains(out["versions.md"], want) {
			t.Errorf("versions.md lacks %q:\n%s", want, out["versions.md"])
		}
	}

	expOut, err := Render(a, Page{Name: "sample", Release: exp, History: history, Config: testConfig(t)})
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(expOut["index.md"], ":::caution Experimental") {
		t.Error("the experimental release's overview doesn't say so")
	}

	data, err := VersionsJSON(a, p, map[string][]string{"4.0.0": {""}, "3.0.3": {""}})
	if err != nil {
		t.Fatal(err)
	}
	var v struct {
		Latest       string `json:"latest"`
		Experimental bool   `json:"experimental"`
		Versions     []struct {
			Version      string `json:"version"`
			Experimental bool   `json:"experimental"`
		} `json:"versions"`
	}
	if err := json.Unmarshal(data, &v); err != nil {
		t.Fatal(err)
	}
	if v.Latest != "3.0.3" || v.Experimental || len(v.Versions) != 2 || !v.Versions[0].Experimental || v.Versions[1].Experimental {
		t.Errorf("versions.json: %s", data)
	}
}
