package main

import (
	"strings"
	"testing"
)

// An addon with migrations/ gets an Upgrading page: its docs/upgrading.md, then the steps an upgrade runs, checks
// first, then the migrations before the chart in the order they run (after: places one behind the step it names),
// then those after it. The overview's Upgrading section links to it.
func TestUpgradingPage(t *testing.T) {
	_, out := renderScenarios(t)
	page, ok := out["upgrading.md"]
	if !ok {
		t.Fatal("no upgrading.md")
	}
	for _, want := range []string{
		"title: Upgrading",
		"## Upgrading from 0.x\n\nRun the upgrade with `migration.enabled=true`.",
		"## What an upgrade runs",
		"### Checks\n\n- `detect-0x`: Reports the 0.x version that installed the demo, as 0.x installed no chart to read a version from.\n" +
			"- `installed-by-0x`, from 0.x: Refuses a takeover of an install that doesn't look as the 0.x addon made it.",
		"### Before the chart\n\n- `stop-0x`, from 0.x: Deletes 0.x's controller, which would reconcile beside the chart's.\n" +
			"- `adopt-0x`, from 0.x: Stamps Helm's ownership on 0.x's CRDs, so the chart adopts them in place.",
		"### After the chart\n\n- `clean-up-0x`, from 0.x (minor `>=1`) to 1.x: Deletes 0.x's ServiceAccount and roles.",
		"`migration.<name>.enabled=false` leaves one out.\n\n### Checks",
		".\n\n### Before the chart",
	} {
		if !strings.Contains(page, want) {
			t.Errorf("upgrading.md lacks %q:\n%s", want, page)
		}
	}
	if !strings.Contains(out["index.md"], "[Upgrading](./upgrading)") {
		t.Errorf("the overview doesn't link the Upgrading page:\n%s", out["index.md"])
	}
}
