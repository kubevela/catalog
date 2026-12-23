package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func renderScenarios(t *testing.T) (*Addon, map[string]string) {
	t.Helper()
	a, err := LoadAddon(filepath.Join("testdata", "scenarios", "addon"))
	if err != nil {
		t.Fatal(err)
	}
	rel := &Release{Version: "1.0.0", Tag: "release/demo/1.0.0", Path: "addons/demo", Minors: []string{"1.12"}, Included: true}
	out, err := Render(a, Page{Name: "demo", Release: rel, History: []*Release{rel}, Latest: true, Config: testConfig(t)})
	if err != nil {
		t.Fatal(err)
	}
	return a, out
}

// A crate's lines under crates/ take their identity from the folders, and each line's definitions get the scenario
// metadata.cue installs the line in, as a plain definition gets its own entry's.
func TestCrateLinesFromFolders(t *testing.T) {
	a, out := renderScenarios(t)
	want := map[string]struct{ typ, label string }{
		"demo-v1alpha1-worker": {"demo/v1alpha1/worker", "Demo 1"},
		"demo-v2alpha1-worker": {"demo/v2alpha1/worker", "Demo 2"},
		"demo-extra":           {"demo-extra", "Extras"},
		"demo-base":            {"demo-base", ""},
	}
	for _, d := range a.Definitions {
		w, ok := want[d.Name]
		if !ok {
			t.Errorf("unexpected definition %q", d.Name)
			continue
		}
		if d.Err != nil {
			t.Errorf("%s doesn't load: %v", d.Name, d.Err)
		}
		if d.Type() != w.typ || d.Label != w.label {
			t.Errorf("%s: type %q label %q, want %q %q", d.Name, d.Type(), d.Label, w.typ, w.label)
		}
		delete(want, d.Name)
	}
	if len(want) > 0 {
		t.Errorf("missing definitions: %v", want)
	}
	for _, page := range []string{"definitions/demo-v1alpha1-worker.md", "definitions/demo-v2alpha1-worker.md"} {
		if _, ok := out[page]; !ok {
			t.Errorf("no page %s: each line's definition has its own", page)
		}
	}
	index := out["index.md"]
	if !strings.Contains(index, "| [`demo/v1alpha1/worker`](./definitions/demo-v1alpha1-worker) | Component | A worker on the v1alpha1 line. "+
		`<span className="badge badge--warning">Deprecated</span> | <span className="badge badge--info">Demo 1</span> |`) {
		t.Errorf("the v1alpha1 worker's row names its scenario and is deprecated, under definition.oam.dev/deprecated:\n%s", index)
	}
}

// The overview says what installs always and in each visible scenario, folding each hidden scenario into the
// visible one it narrows, or into always.
func TestScenariosSection(t *testing.T) {
	_, out := renderScenarios(t)
	index := out["index.md"]
	for _, want := range []string{
		"## What it installs\n",
		"**Always:** `demo-base`.\n",
		"Unless gatewayAPI is existing, it needs the [envoy-gateway](/addons/catalog/envoy-gateway/) addon.\n",
		"### Installed with Flux\n\nFor example, `installWith=flux`. Needs the [fluxcd](/addons/catalog/fluxcd/) addon `>=4.0.0`.\n",
		"### Demo 1\n\nFor example, `version=1.0.0`. Installs `demo/v1alpha1/worker`.\n",
		"### Demo 2\n\nThe second line. For example, `version=2.0.0`. Installs `demo/v2alpha1/worker`. Needs KubeVela `>=1.12.0`.\n\n" +
			"With Flux too, it needs Kubernetes `>=1.31.0`.\n",
		"### Extras\n\nFor example, `extras=true`. Installs `demo-extra`. Needs the `EnableGlobalPolicies` feature gate on vela-core.\n",
	} {
		if !strings.Contains(index, want) {
			t.Errorf("overview lacks %q:\n%s", want, index)
		}
	}
	if strings.Contains(index, "### with Flux too") || strings.Contains(index, "### if the cluster") {
		t.Error("a hidden scenario has no section of its own")
	}
}

// The Upgrading section reads metadata.cue's upgrades: the moves refused by default, then the rules.
func TestUpgradingSection(t *testing.T) {
	_, out := renderScenarios(t)
	index := out["index.md"]
	for _, want := range []string{
		"## Upgrading\n\nUpgrades compare the `version` parameter, and are checked before anything runs. " +
			"Published versions are read from the `demo` chart in https://charts.example.com.\n",
		"Refused unless a rule below allows it:\n\n- A downgrade\n- An upgrade that skips a minor version\n",
		"Allowed:\n\n- From `~1.9.0` to `~2.0.0`: 2.0 upgrades from 1.9.\n",
		"Refused:\n\n- From `1.0.0` to `>=2.0.0`: 1.0 must go through 1.9 first.\n",
		"- `v2`, from `<2.0.0` to `>=2.0.0`: the v1alpha1 definitions stay deprecated.\n",
	} {
		if !strings.Contains(index, want) {
			t.Errorf("overview lacks %q:\n%s", want, index)
		}
	}
}

// An addon without metadata.cue has neither section.
func TestNoConditions(t *testing.T) {
	a, err := LoadAddon(filepath.Join("testdata", "sample", "addon"))
	if err != nil {
		t.Fatal(err)
	}
	if a.Conditions != nil {
		t.Fatal("no metadata.cue, no conditions")
	}
	if s := scenariosSection(a); s != nil {
		t.Errorf("got a scenarios section: %v", s)
	}
	if s := upgradingSection(a); s != nil {
		t.Errorf("got an upgrading section: %v", s)
	}
}

// metadata.cue is read by KubeVela's own parser, so the generator refuses what vela addon enable refuses.
func TestConditionsReadAsKubeVelaReadsThem(t *testing.T) {
	dir := t.TempDir()
	write := func(name, body string) {
		if err := os.WriteFile(filepath.Join(dir, name), []byte(body), 0o600); err != nil {
			t.Fatal(err)
		}
	}
	write("metadata.yaml", "name: demo\nversion: 1.0.0\ndescription: Demo\n")
	write("parameter.cue", "parameter: {\n\textras: *false | bool\n}\n")
	write("metadata.cue", `scenarios: extras: {label: "Extras", when: parameter.missing}`+"\n")
	if _, err := readConditions(dir, "demo"); err == nil || !strings.Contains(err.Error(), "missing") {
		t.Fatalf("a scenario naming an undeclared parameter is refused, as KubeVela refuses it; got %v", err)
	}
}
