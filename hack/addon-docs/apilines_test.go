package main

import (
	"strings"
	"testing"
)

// Each crate API line gets a page of its own, like an API reference: its stability, when the addon installs it
// (its scenario from metadata.cue, and its own enabled), what it needs, its members, and what happens when it is
// left out. The overview lists the lines, and each member's page links its line.
func TestAPILinePages(t *testing.T) {
	_, out := renderScenarios(t)
	v2, ok := out["api/demo-v2alpha1.md"]
	if !ok {
		t.Fatalf("no api/demo-v2alpha1.md; pages: %v", PageKeys(out))
	}
	for _, want := range []string{
		"title: demo/v2alpha1",
		"**Stability:** alpha",
		"## Installed when",
		"**Demo 2**: the second line. `parameter.version =~ \"^2\"`, for example `version=2.0.0`.",
		"\n\n## Requires\n\nKubeVela `>=1.12.0`.\n\nWith Flux too, it needs Kubernetes `>=1.31.0`.\n\n## Members",
		"## Members",
		"| [`demo/v2alpha1/worker`](../definitions/demo-v2alpha1-worker.md) |",
		"## Leaving this line",
		"[`demo/v1alpha1`](./demo-v1alpha1.md)",
		"/docs/next/platform-engineers/crate/crate-install#move-to-a-new-api-line",
	} {
		if !strings.Contains(v2, want) {
			t.Errorf("api/demo-v2alpha1.md lacks %q:\n%s", want, v2)
		}
	}
	if v1 := out["api/demo-v1alpha1.md"]; !strings.Contains(v1, "Its own `enabled`: `parameter.installWith != \"argo\"`.") {
		t.Errorf("api/demo-v1alpha1.md doesn't show the line's own enabled:\n%s", v1)
	}
	if !strings.Contains(out["index.md"], "## API lines") ||
		!strings.Contains(out["index.md"], "| [`demo/v2alpha1`](./api/demo-v2alpha1.md) | alpha | Demo 2 | 1 |") {
		t.Errorf("the overview doesn't list the lines:\n%s", out["index.md"])
	}
	if !strings.Contains(out["definitions/demo-v2alpha1-worker.md"], "[`demo/v2alpha1`](../api/demo-v2alpha1.md)") {
		t.Errorf("the member's page doesn't link its line:\n%s", out["definitions/demo-v2alpha1-worker.md"])
	}
}

// stability reads a line's name as Kubernetes reads an API version.
func TestStability(t *testing.T) {
	for line, want := range map[string]string{"v1alpha1": "alpha", "v2beta3": "beta", "v1": "stable", "v10": "stable", "beta": ""} {
		if got := stability(line); got != want {
			t.Errorf("%s: %q, want %q", line, got, want)
		}
	}
}
