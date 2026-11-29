package main

import (
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"strings"
	"testing"

	"cuelang.org/go/cue"
	"cuelang.org/go/cue/cuecontext"
)

// A field with any default can be left out, whether or not the default prints.
func TestDefaultMeansOptional(t *testing.T) {
	v := cuecontext.New().CompileString(`
ctx: string
parameter: {
	secretName: *"\(ctx)-tls" | string
	tags: *[] | [...string]
	prefix: *"" | string
}`).LookupPath(cue.ParsePath("parameter"))
	for _, f := range fields(v) {
		if f.Required {
			t.Errorf("%s has a default, so it isn't required", f.Name)
		}
		if f.Name == "secretName" && f.Default != `\(ctx)-tls` {
			t.Errorf("secretName's default is printed as written, got %q", f.Default)
		}
	}
}

func TestDefaultInUsage(t *testing.T) {
	for usage, want := range map[string][2]string{
		"Port to listen on. Default: 8080":              {"Port to listen on.", "8080"},
		"Chart version, defaults to 1.5.":               {"Chart version", "1.5"},
		"Replicas. Defaults to 1. Set 0 to pause it.":   {"Replicas. Defaults to 1. Set 0 to pause it.", ""},
		"Registry. Default: quay.io, or your mirror's.": {"Registry.", "quay.io, or your mirror's"},
	} {
		row := fieldRow(&Field{Name: "x", Type: "string", Usage: usage}, "x", false)
		if !strings.Contains(row, `addon-param-desc">`+esc(want[0])+`</div>`) {
			t.Errorf("%q: usage should read %q, got %s", usage, want[0], row)
		}
		if gotDef := strings.Contains(row, "addon-param-default"); gotDef != (want[1] != "") ||
			(want[1] != "" && !strings.Contains(row, "<code>"+esc(want[1])+"</code>")) {
			t.Errorf("%q: default should be %q, got %s", usage, want[1], row)
		}
	}
}

func TestSemverOpaqueVersions(t *testing.T) {
	if !semverLess("1beta2-1.3.8-3.1.1", "0.0.1") {
		t.Error("a version that isn't numeric sorts before every numeric one")
	}
	if semverLess("0.0.1", "1beta2-1.3.8-3.1.1") {
		t.Error("a numeric version never sorts before one that isn't")
	}
	if !semverLess("a", "b") || semverLess("b", "a") {
		t.Error("versions that aren't numeric sort by their text")
	}
}

// Once the current minor is released, its real date decides which addon versions it went with.
func TestClassifyReleasedCurrent(t *testing.T) {
	cfg := Config{Current: "1.12", CurrentReleased: true, Oldest: "1.9",
		Minors: map[string]string{"1.10": "2025-02-03", "1.11": "2026-07-17", "1.12": "2026-12-01"}}
	rels := []*Release{
		{Version: "2.0.0", Date: "2026-12-10"},
		{Version: "1.0.0", Date: "2026-08-01"},
	}
	Classify(cfg, rels, "2026-12-20")
	if got := strings.Join(rels[1].Minors, ","); got != "1.11,1.12" {
		t.Errorf("1.0.0 was newest when 1.12 came out on 2026-12-01, so it is for 1.11,1.12; got %s", got)
	}
}

func TestDocsCollideWithGeneratedPages(t *testing.T) {
	cfg := Config{Current: "1.12", Oldest: "1.9"}
	rel := &Release{Version: "1.0.0", Tag: "release/x/1.0.0", Path: "addons/x", Minors: []string{"1.12"}, Included: true}
	p := Page{Name: "x", Release: rel, History: []*Release{rel}, Latest: true, Config: cfg}
	for name, docs := range map[string]map[string]string{
		"a docs page named after a generated one": {"parameters.md": "# P\n"},
		"two guides": {"index.md": "a\n", "guide.md": "b\n"},
	} {
		a := &Addon{Meta: Metadata{Name: "x"}, HasParams: true, Docs: docs}
		if _, err := Render(a, p); err == nil {
			t.Errorf("%s: want an error, not one page silently replacing the other", name)
		}
	}
}

func TestMalformedMetadata(t *testing.T) {
	if _, err := readMetadata([]byte("name: x\ndescription: [unclosed\n")); err == nil {
		t.Error("metadata.yaml that doesn't parse is an error")
	}
	if m, err := readMetadata([]byte("name: x\nsomethingNew: 1\n")); err != nil || m.Name != "x" {
		t.Errorf("a field this tool doesn't know is fine: %v", err)
	}
}

// An addon that fails part way leaves nothing behind for publish.sh to push; the same addon, healthy, is written.
func TestFailedAddonLeavesNoPages(t *testing.T) {
	for name, older := range map[string]string{"healthy": "parameter: {}\n", "1.0.0 broken": "parameter: {\n"} {
		t.Run(name, func(t *testing.T) {
			repo := addonRepo(t, older)
			out := t.TempDir()
			cfg := Config{Current: "1.12", Oldest: "1.9", Minors: map[string]string{"1.11": "2020-01-01"}}
			g := &generator{repo: repo, out: out, cfg: cfg, today: "2030-01-01"}
			_, err := g.addon("x")
			_, statErr := os.Stat(filepath.Join(out, "x", "versions.json"))
			if name == "healthy" {
				if err != nil || statErr != nil {
					t.Fatalf("a healthy addon is written: %v, %v", err, statErr)
				}
				return
			}
			if err == nil || !strings.Contains(err.Error(), "1.0.0: parameter.cue") {
				t.Fatalf("want 1.0.0's parameter.cue to fail the addon, got %v", err)
			}
			if _, err := os.Stat(filepath.Join(out, "x")); !os.IsNotExist(err) {
				t.Errorf("the failed addon left %s behind (%v)", filepath.Join(out, "x"), err)
			}
		})
	}
}

// addonRepo is a catalog with addon x at 1.0.0, whose parameter.cue is the one given, and a healthy 2.0.0.
func addonRepo(t *testing.T, olderParams string) string {
	t.Helper()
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
	write("addons/x/metadata.yaml", "name: x\nversion: 1.0.0\n")
	write("addons/x/parameter.cue", olderParams)
	run("add", "-A")
	run("commit", "-q", "-m", "1.0.0")
	run("tag", "release/x/1.0.0")
	write("addons/x/metadata.yaml", "name: x\nversion: 2.0.0\n")
	write("addons/x/parameter.cue", "parameter: {}\n")
	run("commit", "-q", "-am", "2.0.0")
	run("tag", "release/x/2.0.0")
	return repo
}

func TestJobsAtLeastOne(t *testing.T) {
	if checkJobs(0) == nil || checkJobs(-1) == nil || checkJobs(1) != nil {
		t.Error("-jobs below 1 has no workers, so it's refused")
	}
}

func TestRedactURL(t *testing.T) {
	got := redact("https://user:secret@example.com/logo.png?sig=abc#x")
	if strings.Contains(got, "secret") || strings.Contains(got, "sig=") || !strings.Contains(got, "example.com/logo.png") {
		t.Errorf("redact kept credentials or the query: %s", got)
	}
}

func TestPageKey(t *testing.T) {
	for path, want := range map[string]string{"index.md": "", "reindex.md": "reindex", "definitions/helm.md": "definitions/helm",
		"parameters.md": "parameters"} {
		if got := pageKey(path); got != want {
			t.Errorf("pageKey(%q) = %q, want %q", path, got, want)
		}
	}
}

// Docs for a definition the addon doesn't have would be dropped without a word, so they fail the addon instead.
func TestDefinitionDocsNameADefinition(t *testing.T) {
	dir := t.TempDir()
	for name, body := range map[string]string{
		"metadata.yaml":            "name: x\nversion: 1.0.0\n",
		"definitions/x-app.cue":    "\"x-app\": {type: \"component\", attributes: {}, description: \"\"}\ntemplate: parameter: {}\n",
		"docs/definitions/x-ap.md": "A typo in the name.\n",
	} {
		f := filepath.Join(dir, name)
		if err := os.MkdirAll(filepath.Dir(f), 0o750); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(f, []byte(body), 0o600); err != nil {
			t.Fatal(err)
		}
	}
	_, err := LoadAddon(dir)
	if err == nil || !strings.Contains(err.Error(), "docs/definitions/x-ap.md") {
		t.Fatalf("want an error naming docs/definitions/x-ap.md, got %v", err)
	}
	if err := os.Rename(filepath.Join(dir, "docs/definitions/x-ap.md"), filepath.Join(dir, "docs/definitions/x-app.md")); err != nil {
		t.Fatal(err)
	}
	a, err := LoadAddon(dir)
	if err != nil || a.DefinitionDocs["x-app"] == "" {
		t.Fatalf("docs for x-app load: %v", err)
	}
}

func TestConditionPills(t *testing.T) {
	for expr, want := range map[string][]string{
		`parameter.major == 2`:                         {"major=2"},
		`parameter.major == "2"`:                       {"major=2"},
		`parameter.activation`:                         {"activation"},
		`parameter.major == 2 && parameter.activation`: {"major=2", "activation"},
		`parameter.major >= 2`:                         {"major >= 2"},
		`parameter.a == 1 || parameter.b == 2`:         {"a == 1 || b == 2"},
	} {
		if got := pills(expr); !reflect.DeepEqual(got, want) {
			t.Errorf("pills(%q) = %q, want %q", expr, got, want)
		}
	}
}

func TestIfTag(t *testing.T) {
	src := "// Some comment\n// +if parameter.major == 1\n\"x\": {}\n"
	if got := ifTag([]byte(src)); got != "parameter.major == 1" {
		t.Fatalf("ifTag = %q", got)
	}
	if got := ifTag([]byte("\"x\": {}\n")); got != "" {
		t.Fatalf("no tag: %q", got)
	}
}

func TestIfLabel(t *testing.T) {
	src := "// +if parameter.major == 2\n// +if-label=Crossplane 2\n\"x\": {}\n"
	if got := ifLabel([]byte(src)); got != "Crossplane 2" {
		t.Fatalf("ifLabel = %q", got)
	}
	d := Definition{When: "parameter.major == 2", Label: "Crossplane 2"}
	if got := d.pillNames(); !reflect.DeepEqual(got, []string{"Crossplane 2"}) {
		t.Fatalf("a label replaces the generated pills: %q", got)
	}
	d.Label = ""
	if got := d.pillNames(); !reflect.DeepEqual(got, []string{"major=2"}) {
		t.Fatalf("without a label the condition is shown: %q", got)
	}
}

// The default variant is the one whose condition holds for parameter.cue's defaults, whatever the expression.
func TestDefaultVariantEvaluatesCondition(t *testing.T) {
	a := &Addon{paramSrc: []byte(`parameter: version: *"2" | =~"^v?[12](\\.\\d+\\.\\d+)?$"`)}
	g := []Definition{
		{Name: "x", Description: "one", When: `parameter.version =~ "^v?1(\\.|$)"`},
		{Name: "x", Description: "two", When: `parameter.version =~ "^v?2(\\.|$)"`},
	}
	if got := a.defaultVariant(g).Description; got != "two" {
		t.Fatalf("default variant = %q, want two", got)
	}
}

// A definition's +if-text is how its page states the condition; without one the expression is shown as written.
func TestIfText(t *testing.T) {
	src := "// +if parameter.version =~ \"^v?2(\\\\.|$)\"\n// +if-label=Crossplane 2\n// +if-text=version >= 2.0.0, < 3.0.0\n\"x\": {}\n"
	if got := ifText([]byte(src)); got != "version >= 2.0.0, < 3.0.0" {
		t.Fatalf("ifText = %q", got)
	}
	d := Definition{When: `parameter.version =~ "^v?2(\\.|$)"`, Label: "Crossplane 2", Text: "version >= 2.0.0, < 3.0.0"}
	if got := installedFor(d); !strings.Contains(got, "`version >= 2.0.0, < 3.0.0`") || strings.Contains(got, "=~") {
		t.Fatalf("installedFor shows the text, not the expression: %s", got)
	}
	d.Text = ""
	if got := installedFor(d); !strings.Contains(got, "=~") {
		t.Fatalf("without a text the expression is shown: %s", got)
	}
}

// A condition's lines are set together, so no page shows a condition half described, and definitions/, which is
// always installed, carries none.
func TestConditionLinesSetTogether(t *testing.T) {
	def := "\"x-app\": {type: \"component\", attributes: {}, description: \"\"}\ntemplate: parameter: {}\n"
	const all = "// +if parameter.major == 2\n// +if-label=Two\n// +if-text=major is 2\n"
	for name, c := range map[string]struct {
		file, head, wantErr string
	}{
		"conditional with all three":     {"conditional/x-app.cue", all, ""},
		"conditional without +if":        {"conditional/x-app.cue", "// +if-label=Two\n// +if-text=major is 2\n", "missing +if"},
		"conditional without +if-text":   {"conditional/x-app.cue", "// +if parameter.major == 2\n// +if-label=Two\n", "missing +if-text"},
		"conditional without +if-label":  {"conditional/x-app.cue", "// +if parameter.major == 2\n// +if-text=major is 2\n", "missing +if-label"},
		"a file under variants/":         {"variants/major/2/x-app.cue", all, "move it to conditional/"},
		"variants/ at another depth":     {"variants/x-app.cue", all, "move it to conditional/"},
		"definitions/ with a condition":  {"definitions/x-app.cue", all, "move it to conditional/"},
		"definitions/ with only a label": {"definitions/x-app.cue", "// +if-label=Two\n", "move it to conditional/"},
	} {
		t.Run(name, func(t *testing.T) {
			dir := t.TempDir()
			for f, body := range map[string]string{"metadata.yaml": "name: x\nversion: 1.0.0\n", c.file: c.head + def} {
				p := filepath.Join(dir, f)
				if err := os.MkdirAll(filepath.Dir(p), 0o750); err != nil {
					t.Fatal(err)
				}
				if err := os.WriteFile(p, []byte(body), 0o600); err != nil {
					t.Fatal(err)
				}
			}
			_, err := LoadAddon(dir)
			if c.wantErr == "" {
				if err != nil {
					t.Fatalf("want no error, got %v", err)
				}
				return
			}
			if err == nil || !strings.Contains(err.Error(), c.file) || !strings.HasSuffix(err.Error(), c.wantErr) {
				t.Fatalf("want an error naming %s and %s, got %v", c.file, c.wantErr, err)
			}
		})
	}
}

// KubeVela's own definition metadata reaches the docs: deprecated and ui-hidden labels, alias and example-url.
func TestDefinitionMetadata(t *testing.T) {
	f := filepath.Join(t.TempDir(), "x.cue")
	src := `"x": {
	type:        "trait"
	description: "X."
	annotations: {
		"definition.oam.dev/alias":       "ex"
		"definition.oam.dev/example-url": "https://example.com/x.yaml"
	}
	labels: {
		"deprecated": "true"
		"ui-hidden":  "true"
	}
	attributes: appliesToWorkloads: ["*"]
}
template: parameter: {}
`
	if err := os.WriteFile(f, []byte(src), 0o600); err != nil {
		t.Fatal(err)
	}
	d, err := loadDefinition(f)
	if err != nil {
		t.Fatal(err)
	}
	if !d.Deprecated || !d.Hidden || d.Alias != "ex" || d.ExampleURL != "https://example.com/x.yaml" {
		t.Fatalf("metadata not read: deprecated=%v hidden=%v alias=%q example=%q", d.Deprecated, d.Hidden, d.Alias, d.ExampleURL)
	}
}

// Metadata the docs can't show safely or unambiguously fails the check.
func TestMetadataChecked(t *testing.T) {
	for name, c := range map[string]struct{ src, want string }{
		"http example":     {`"definition.oam.dev/example-url": "http://example.com/x.yaml"`, "example-url"},
		"deprecated yes":   {`"custom.definition.oam.dev/deprecated": "yes"`, "deprecated"},
		"ui-hidden in CUE": {`"ui-hidden": "1"`, "ui-hidden"},
		"fine":             {`"ui-hidden": "false"`, ""},
	} {
		err := metadataLines("definitions/x.cue", []byte("labels: {\n\t"+c.src+"\n}\n"))
		if c.want == "" {
			if err != nil {
				t.Errorf("%s: want no error, got %v", name, err)
			}
			continue
		}
		if err == nil || !strings.Contains(err.Error(), c.want) || !strings.Contains(err.Error(), "definitions/x.cue") {
			t.Errorf("%s: want an error naming the file and %s, got %v", name, c.want, err)
		}
	}
}

// An empty condition draws no pill, and an alias stays one code span whatever it holds.
func TestPillsAndCodeSpan(t *testing.T) {
	if got := pills(""); got != nil {
		t.Errorf("pills(\"\") = %q, want none", got)
	}
	for in, want := range map[string]string{
		"helm":       "`helm`",
		"a`b":        "``a`b``",
		"`x`":        "`` `x` ``",
		"two\nlines": "`two lines`",
	} {
		if got := codeSpan(in); got != want {
			t.Errorf("codeSpan(%q) = %q, want %q", in, got, want)
		}
	}
}

// Two definitions whose pages would share a file fail the addon, rather than one page replacing the other.
func TestRenderRefusesSharedPage(t *testing.T) {
	a := &Addon{Docs: map[string]string{}, DefinitionDocs: map[string]string{}, Definitions: []Definition{
		{File: "crossplane-xrd", Name: "xrd-legacy"},
		{File: "xrd-v1", Name: "crossplane-xrd", When: "parameter.v == 1"},
		{File: "xrd-v2", Name: "crossplane-xrd", When: "parameter.v == 2"},
	}}
	if _, err := Render(a, Page{}); err == nil || !strings.Contains(err.Error(), "definitions/crossplane-xrd.md") {
		t.Fatalf("want an error naming the shared page, got %v", err)
	}
}
