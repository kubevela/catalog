package main

import (
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"

	"cuelang.org/go/cue/ast"
	"cuelang.org/go/cue/format"
	"cuelang.org/go/cue/parser"
	pkgaddon "github.com/oam-dev/kubevela/pkg/addon"
)

// lineMoveDocs is the site's section on what an API line promises and how an Application moves to another.
const lineMoveDocs = "/docs/next/platform-engineers/crate/crate-install#move-to-a-new-api-line"

// APILine is one API line of a crate, as its page shows it: the definitions an Application names <crate>/<line>/<name>.
type APILine struct {
	Crate, APIVersion string
	// Line is the line's crates/ entry, nil for a line made only of crate-backed definitions in definitions/.
	Line    *CrateLine
	Members []Definition
}

// Name is the line as Applications write it, <crate>/<line>.
func (l APILine) Name() string { return l.Crate + "/" + l.APIVersion }

// page is the line's page, relative to the addon's overview.
func (l APILine) page() string { return "api/" + l.Crate + "-" + l.APIVersion + ".md" }

var lineVersion = regexp.MustCompile(`^v\d+(alpha|beta)?(\d+)?$`)

// stability reads a line's name as Kubernetes reads an API version: v1alpha1 is alpha, v1beta1 beta, v1 stable.
func stability(line string) string {
	m := lineVersion.FindStringSubmatch(line)
	switch {
	case m == nil:
		return ""
	case m[1] == "":
		return "stable"
	default:
		return m[1]
	}
}

// APILines are the addon's crate API lines, by crate then line: those it ships under crates/, and those its
// crate-backed definitions in definitions/ make up.
func (a *Addon) APILines() []APILine {
	at := map[string]int{}
	var out []APILine
	get := func(crate, version string) *APILine {
		key := crate + "/" + version
		if i, ok := at[key]; ok {
			return &out[i]
		}
		at[key] = len(out)
		out = append(out, APILine{Crate: crate, APIVersion: version})
		return &out[len(out)-1]
	}
	for i := range a.Lines {
		get(a.Lines[i].Crate, a.Lines[i].APIVersion).Line = &a.Lines[i]
	}
	for _, g := range a.DefinitionGroups() {
		if d := g[0]; d.Crate != "" {
			l := get(d.Crate, d.APIVersion)
			l.Members = append(l.Members, d)
		}
	}
	sort.SliceStable(out, func(i, j int) bool {
		if out[i].Crate != out[j].Crate {
			return out[i].Crate < out[j].Crate
		}
		return out[i].APIVersion > out[j].APIVersion
	})
	return out
}

// lineOf is the API line a crate-backed definition is a member of.
func (a *Addon) lineOf(d Definition) *APILine {
	for _, l := range a.APILines() {
		if l.Crate == d.Crate && l.APIVersion == d.APIVersion {
			return &l
		}
	}
	return nil
}

// apiLinesSection is the overview's list of the addon's API lines, each linking its page.
func apiLinesSection(a *Addon) []string {
	lines := a.APILines()
	if len(lines) == 0 {
		return nil
	}
	b := lines2("\n## API lines\n",
		"Applications name a crate-backed definition with its API line, `<crate>/<line>/<name>`, so a new line never "+
			"changes the Applications using another. Each line is a page of its own.\n",
		"| Line | Stability | Installed | Members |", "| --- | --- | --- | --- |")
	for _, l := range lines {
		b.add(fmt.Sprintf("| [`%s`](./%s) | %s | %s | %d |", l.Name(), l.page(), stability(l.APIVersion),
			esc(lineInstalled(a, l)), len(l.Members)))
	}
	return b
}

// lineInstalled is when the addon installs the line, in a word: its scenario's label, or always.
func lineInstalled(a *Addon, l APILine) string {
	if a.Conditions != nil {
		if s := a.Conditions.scenario(a.Conditions.lineScenario(l.Name())); s != nil {
			return s.Label
		}
	}
	if l.Line != nil && l.Line.Enabled != "" {
		return "when enabled"
	}
	return "always"
}

// apiLinePage is a line's own page: what it is, when it is installed, what it needs, its members, and leaving it.
func apiLinePage(a *Addon, l APILine, all []APILine) string {
	b := lines2("---\ntitle: "+l.Name()+"\nsidebar_label: "+l.Name()+"\nsidebar_position: 15\n---\n",
		"<!-- Generated from the addon's crates/ and metadata.cue in kubevela/catalog. -->\n")
	intro := fmt.Sprintf("The `%s` API line of the `%s` crate, from the %s addon. Applications name its definitions "+
		"`%s/<name>`.", l.APIVersion, l.Crate, a.Meta.Name, l.Name())
	if s := stability(l.APIVersion); s != "" {
		intro += "\n\n**Stability:** " + s + "."
	}
	b.add(intro + "\n")

	b.add("## Installed when\n")
	var c *Conditions = a.Conditions
	scenario := ""
	if c != nil {
		scenario = c.lineScenario(l.Name())
	}
	if s := c.scenarioOrNil(scenario); s != nil {
		item := "**" + esc(s.Label) + "**"
		if s.Description != "" {
			item += ": " + esc(lowerFirst(strings.TrimRight(s.Description, "."))) + "."
		} else {
			item += "."
		}
		item = strings.TrimSuffix(item, ".")
		cond := ""
		if s.When != "" {
			cond = " `" + s.When + "`"
		}
		if len(s.Example) > 0 {
			cond += ", for example `" + strings.Join(s.Example, " ") + "`"
		}
		b.add(item + "." + cond + ".")
	} else {
		b.add("Whenever the addon is installed.")
	}
	if l.Line != nil && l.Line.Enabled != "" {
		b.add("\nIts own `enabled`: `" + l.Line.Enabled + "`.")
	}

	// What the line's scenario needs covers the line's own system block, and a line always installed has what the
	// addon always needs; a scenario narrowing the line's adds its own, qualified.
	var paras []string
	if c != nil {
		if _, needs := contributes(a, scenario); len(needs) > 0 {
			paras = append(paras, capitalise(joinAnd(needs))+".")
		}
		for _, h := range c.Scenarios {
			if p := c.parent(h); h.Hidden && scenario != "" && p != nil && p.Name == scenario {
				paras = append(paras, strings.TrimSuffix(strings.Join(folded(a, h), ""), "\n"))
			}
		}
	} else if l.Line != nil {
		if needs := requirementNeeds(l.Line.Vela, l.Line.Kubernetes, l.Line.FeatureGates); len(needs) > 0 {
			paras = append(paras, capitalise(joinAnd(needs))+".")
		}
	}
	if len(paras) > 0 {
		b.add("\n## Requires\n", strings.Join(paras, "\n\n"))
	}
	if l.Line != nil && l.Line.Placement != "" {
		b.add("Its auxiliary objects are placed on the " + l.Line.Placement + " cluster.\n")
	}

	b.add("\n## Members\n", "| Definition | Kind | Description |", "| --- | --- | --- |")
	for _, d := range l.Members {
		name := fmt.Sprintf("[`%s`](../definitions/%s.md)", d.Type(), d.Name)
		if c != nil {
			if own := c.definitionScenario(d); own != scenario {
				if s := c.scenario(own); s != nil {
					name += " (" + esc(s.Label) + ")"
				}
			}
		}
		b.add(fmt.Sprintf("| %s | %s | %s |", name, capitalise(d.Kind), esc(d.Description)))
	}

	b.add("\n## Leaving this line\n",
		"Within a line, a definition only gains optional parameters; anything that would break an Application comes in "+
			"a new line. When an upgrade or a parameter change leaves this line out, its definitions stay installed, "+
			"marked deprecated, while Applications use them. Move each Application to another line by changing its "+
			"`type` and properties: see [Move to a new API line]("+lineMoveDocs+").\n")
	var others []string
	for _, o := range all {
		if o.Crate == l.Crate && o.APIVersion != l.APIVersion {
			others = append(others, fmt.Sprintf("[`%s`](./%s-%s.md)", o.Name(), o.Crate, o.APIVersion))
		}
	}
	if len(others) > 0 {
		b.add("Other lines of the crate: " + strings.Join(others, ", ") + ".\n")
	}
	return b.String()
}

func lines2(s ...string) lines { return lines(s) }

func (c *Conditions) scenarioOrNil(name string) *Scenario {
	if c == nil || name == "" {
		return nil
	}
	return c.scenario(name)
}

func lowerFirst(s string) string {
	if s == "" {
		return s
	}
	return strings.ToLower(s[:1]) + s[1:]
}

// lineEnabled is a crate line's enabled in its _version.cue, as written: KubeVela keeps the expression to itself.
func lineEnabled(dir, crate, line string) string {
	crates, _ := filepath.Glob(filepath.Join(dir, pkgaddon.CratesDirName, "*", "_crate.cue"))
	for _, cf := range crates {
		if field(cf, "crate") != crate {
			continue
		}
		return field(filepath.Join(filepath.Dir(cf), line, "_version.cue"), "enabled")
	}
	return ""
}

// field is a CUE file's top-level field as written, unquoted when it is a string, or "".
func field(path, name string) string {
	src, err := os.ReadFile(path) // #nosec G304
	if err != nil {
		return ""
	}
	f, err := parser.ParseFile(path, src)
	if err != nil {
		return ""
	}
	for _, d := range f.Decls {
		fd, ok := d.(*ast.Field)
		if !ok || labelName(fd.Label) != name {
			continue
		}
		if lit, ok := fd.Value.(*ast.BasicLit); ok && strings.HasPrefix(lit.Value, `"`) {
			return strings.Trim(lit.Value, `"`)
		}
		out, err := format.Node(fd.Value)
		if err != nil {
			return ""
		}
		return string(out)
	}
	return ""
}
