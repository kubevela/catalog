package main

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"

	"cuelang.org/go/cue"
	"cuelang.org/go/cue/ast"
	"cuelang.org/go/cue/cuecontext"
	"cuelang.org/go/cue/format"
	"cuelang.org/go/cue/parser"
)

// Scenario is one of metadata.cue's scenarios: a named condition over the addon's parameters and the cluster.
type Scenario struct {
	Name        string
	Label       string
	Description string
	// When is the condition as written, such as parameter.installWith == "flux".
	When   string
	Hidden bool
	// Example is the example's parameters as key=value, the way vela addon enable takes them.
	Example []string
}

// Entry ties something the addon installs or needs to the scenario it holds in; Scenario "" is always.
type Entry struct {
	Name     string
	Scenario string
}

// Requirement is a version floor or an API that holds only in a scenario, from metadata.cue's system.conditional.
type Requirement struct {
	Vela, Kubernetes, API string
	Scenario              string
}

// Upgrades is metadata.cue's upgrades: which version changes an upgrade may make.
type Upgrades struct {
	// Version is the compared parameter as written, such as parameter.version; "" compares the addon's version.
	Version  string
	Chart    string // the chart the published versions are listed from, as the page names it
	Defaults map[string]string
	Allow    []UpgradeRule
	Deny     []UpgradeRule
	Breaking []UpgradeRule
}

// UpgradeRule is an allow or deny entry, or a breaking boundary (with Name).
type UpgradeRule struct {
	Name, From, To, Reason string
}

// Conditions is an addon's metadata.cue as the pages show it.
type Conditions struct {
	Scenarios    []Scenario // in the order metadata.cue declares them
	Dependencies []Entry
	Definitions  []Entry
	// Lines are each crate's API lines, as <crate>/<apiVersion>, and the scenario each is installed in.
	Lines        []Entry
	Requirements []Requirement
	Upgrades     *Upgrades
}

// moveNames reads each kind of version change an upgrade can make, in the order the Upgrading section lists them.
var moveNames = []struct{ kind, text string }{
	{"downgrade", "a downgrade"},
	{"patchDowngrade", "a patch downgrade"},
	{"skipMinor", "an upgrade that skips a minor version"},
	{"major", "a major version upgrade"},
	{"minor", "one minor version up"},
	{"patch", "a patch upgrade"},
}

// readConditions reads metadata.cue, or returns nil without one. Its conditions name the addon's parameters and the
// cluster, so they are kept as written, not evaluated.
func readConditions(dir string) (*Conditions, error) {
	src, err := os.ReadFile(filepath.Join(dir, "metadata.cue")) // #nosec G304
	if os.IsNotExist(err) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	if _, err := parser.ParseFile("metadata.cue", src); err != nil {
		return nil, err
	}
	// A condition reading system.apis sees a bool where metadata.cue declares the API, so evaluating it fails here;
	// every field the pages read is concrete without it.
	v := cuecontext.New().CompileString("parameter: _\n" + string(src))
	c := &Conditions{}
	str := func(v cue.Value, path string) string {
		s, _ := v.LookupPath(cue.ParsePath(path)).String()
		return s
	}

	it, _ := v.LookupPath(cue.ParsePath("scenarios")).Fields()
	for it != nil && it.Next() {
		s := it.Value()
		hidden, _ := s.LookupPath(cue.ParsePath("hidden")).Bool()
		c.Scenarios = append(c.Scenarios, Scenario{
			Name:        it.Selector().Unquoted(),
			Label:       str(s, "label"),
			Description: str(s, "description"),
			When:        source(s.LookupPath(cue.ParsePath("when"))),
			Hidden:      hidden,
			Example:     assignments("", s.LookupPath(cue.ParsePath("example.parameter"))),
		})
	}
	entries := func(path string) []Entry {
		var out []Entry
		list, _ := v.LookupPath(cue.ParsePath(path)).List()
		for list.Next() {
			out = append(out, Entry{Name: str(list.Value(), "name"), Scenario: str(list.Value(), "scenario")})
		}
		return out
	}
	c.Dependencies = entries("dependencies")
	c.Definitions = entries("definitions")
	crates, _ := v.LookupPath(cue.ParsePath("crates")).Fields()
	for crates != nil && crates.Next() {
		lines, _ := crates.Value().LookupPath(cue.ParsePath("lines")).List()
		for lines.Next() {
			c.Lines = append(c.Lines, Entry{
				Name:     crates.Selector().Unquoted() + "/" + str(lines.Value(), "apiVersion"),
				Scenario: str(lines.Value(), "scenario"),
			})
		}
	}
	reqs, _ := v.LookupPath(cue.ParsePath("system.conditional")).List()
	for reqs.Next() {
		r := reqs.Value()
		c.Requirements = append(c.Requirements, Requirement{
			Vela: str(r, "vela"), Kubernetes: str(r, "kubernetes"), API: str(r, "api"), Scenario: str(r, "scenario"),
		})
	}

	if u := v.LookupPath(cue.ParsePath("upgrades")); u.Exists() {
		up := &Upgrades{Version: source(u.LookupPath(cue.ParsePath("version"))), Defaults: map[string]string{}}
		if repo := str(u, "chart.repo"); repo != "" {
			up.Chart = "the `" + str(u, "chart.name") + "` chart in " + repo
		}
		d, _ := u.LookupPath(cue.ParsePath("defaults")).Fields()
		for d != nil && d.Next() {
			up.Defaults[d.Selector().Unquoted()], _ = d.Value().String()
		}
		rules := func(path, reason string) []UpgradeRule {
			var out []UpgradeRule
			list, _ := u.LookupPath(cue.ParsePath(path)).List()
			for list.Next() {
				r := list.Value()
				out = append(out, UpgradeRule{Name: str(r, "name"), From: str(r, "from"), To: str(r, "to"), Reason: str(r, reason)})
			}
			return out
		}
		up.Allow, up.Deny, up.Breaking = rules("allow", "reason"), rules("deny", "reason"), rules("breaking", "message")
		c.Upgrades = up
	}
	return c, nil
}

// source is a field's expression as written.
func source(v cue.Value) string {
	n := v.Source()
	if f, ok := n.(*ast.Field); ok {
		n = f.Value
	}
	if n == nil {
		return ""
	}
	b, err := format.Node(n)
	if err != nil {
		return ""
	}
	return strings.TrimSpace(string(b))
}

// assignments flattens a concrete struct into key=value pairs, nested keys joined with dots.
func assignments(prefix string, v cue.Value) []string {
	if !v.Exists() {
		return nil
	}
	if it, err := v.Fields(); err == nil && v.IncompleteKind() == cue.StructKind {
		var out []string
		for it.Next() {
			out = append(out, assignments(prefix+it.Selector().Unquoted()+".", it.Value())...)
		}
		return out
	}
	key := strings.TrimSuffix(prefix, ".")
	if s, err := v.String(); err == nil {
		return []string{key + "=" + s}
	}
	return []string{fmt.Sprintf("%s=%v", key, v)}
}

// scenario is the named scenario, or nil.
func (c *Conditions) scenario(name string) *Scenario {
	for i := range c.Scenarios {
		if c.Scenarios[i].Name == name {
			return &c.Scenarios[i]
		}
	}
	return nil
}

// parent is the visible scenario a hidden one is folded into: one whose condition is one of the hidden scenario's &&
// terms, the nearest declared before it first, or nil, folding it into what the addon always installs.
func (c *Conditions) parent(s Scenario) *Scenario {
	terms := map[string]bool{}
	for _, t := range strings.Split(s.When, "&&") {
		terms[strings.TrimSpace(t)] = true
	}
	at := 0
	for i := range c.Scenarios {
		if c.Scenarios[i].Name == s.Name {
			at = i
		}
	}
	order := make([]int, 0, len(c.Scenarios))
	for i := at - 1; i >= 0; i-- {
		order = append(order, i)
	}
	for i := at + 1; i < len(c.Scenarios); i++ {
		order = append(order, i)
	}
	for _, i := range order {
		if v := c.Scenarios[i]; !v.Hidden && v.When != "" && terms[strings.TrimSpace(v.When)] {
			return &c.Scenarios[i]
		}
	}
	return nil
}

// definitionScenario is the scenario a definition is installed in: its own entry in definitions, else its crate
// line's; "" when it always is.
func (c *Conditions) definitionScenario(d Definition) string {
	for _, e := range c.Definitions {
		if e.Name == d.Name || e.Name == d.Type() {
			return e.Scenario
		}
	}
	if d.Crate != "" {
		for _, e := range c.Lines {
			if e.Name == d.Crate+"/"+d.APIVersion {
				return e.Scenario
			}
		}
	}
	return ""
}

// denied is each kind of move the upgrade rules refuse by default, in reading order.
func (u *Upgrades) denied() []string {
	var out []string
	for _, m := range moveNames {
		if u.Defaults[m.kind] == "deny" {
			out = append(out, m.text)
		}
	}
	return out
}
