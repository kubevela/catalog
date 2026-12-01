package main

import (
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"

	"cuelang.org/go/cue/ast"
	"cuelang.org/go/cue/parser"
	pkgaddon "github.com/oam-dev/kubevela/pkg/addon"
)

// Scenario is one of metadata.cue's scenarios: a named condition over the addon's parameters and the cluster.
type Scenario struct {
	Name string
	// Label names a listed scenario; for a hidden one it is its qualifier, what it adds to the scenario it folds into.
	Label       string
	Description string
	// When is the condition as written, such as parameter.installWith == "flux".
	When   string
	Hidden bool
	// Example is the example's parameters as key=value, the way vela addon enable takes them.
	Example []string
}

// Entry ties something the addon installs or needs to the scenario it holds in; Scenario "" is always. Version is a
// dependency's version range.
type Entry struct {
	Name     string
	Version  string
	Scenario string
}

// Requirement is a version floor or feature gates that hold only in a scenario, from metadata.cue's system.conditional.
type Requirement struct {
	Vela, Kubernetes string
	FeatureGates     []string
	Scenario         string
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

// readConditions reads metadata.cue with KubeVela's own parser, so a page shows what vela addon enable plans from, or
// returns nil without one. Conditions name the addon's parameters, so they are shown as written, not evaluated.
func readConditions(dir, name string) (*Conditions, error) {
	src, err := os.ReadFile(filepath.Join(dir, "metadata.cue")) // #nosec G304
	if os.IsNotExist(err) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	params, err := os.ReadFile(filepath.Join(dir, "parameter.cue")) // #nosec G304
	if err != nil && !os.IsNotExist(err) {
		return nil, err
	}
	kc, err := pkgaddon.ParseConditions(name, string(src), string(params))
	if err != nil {
		return nil, err
	}
	order, err := scenarioOrder(src)
	if err != nil {
		return nil, err
	}
	c := &Conditions{}
	for _, n := range order {
		s, ok := kc.Scenarios[n]
		if !ok {
			continue
		}
		var example []string
		if s.Example != nil {
			example = assignments("", s.Example.Parameter)
		}
		label := s.Label
		if s.Hidden {
			label = s.Qualifier
		}
		c.Scenarios = append(c.Scenarios, Scenario{
			Name: n, Label: label, Description: s.Description, When: s.When, Hidden: s.Hidden, Example: example,
		})
	}
	for _, d := range kc.Dependencies {
		for _, sc := range scenariosOf(d.Scenarios) {
			c.Dependencies = append(c.Dependencies, Entry{Name: d.Name, Version: d.Version, Scenario: sc})
		}
	}
	for _, d := range kc.Definitions {
		for _, sc := range scenariosOf(d.Scenarios) {
			c.Definitions = append(c.Definitions, Entry{Name: d.Name, Scenario: sc})
		}
	}
	crates := make([]string, 0, len(kc.Crates))
	for n := range kc.Crates {
		crates = append(crates, n)
	}
	sort.Strings(crates)
	for _, n := range crates {
		for _, l := range kc.Crates[n].Lines {
			for _, sc := range scenariosOf(l.Scenarios) {
				c.Lines = append(c.Lines, Entry{Name: n + "/" + l.APIVersion, Scenario: sc})
			}
		}
	}
	for _, r := range kc.Requirements {
		for _, sc := range scenariosOf(r.Scenarios) {
			c.Requirements = append(c.Requirements, Requirement{
				Vela: r.Vela, Kubernetes: r.Kubernetes, FeatureGates: r.FeatureGates, Scenario: sc,
			})
		}
	}
	c.Upgrades = upgrades(kc.Upgrades)
	return c, nil
}

// upgrades is metadata.cue's upgrades as the Upgrading section shows them, or nil without them.
func upgrades(u *pkgaddon.UpgradeRules) *Upgrades {
	if u == nil {
		return nil
	}
	up := &Upgrades{Defaults: map[string]string{}}
	if len(u.Version) > 0 {
		up.Version = "parameter." + strings.Join(u.Version, ".")
	}
	if u.Chart != nil {
		up.Chart = "the `" + u.Chart.Name + "` chart in " + u.Chart.Repo
	}
	for k, v := range u.Defaults {
		up.Defaults[string(k)] = v
	}
	for _, r := range u.Allow {
		up.Allow = append(up.Allow, UpgradeRule{From: r.From, To: r.To, Reason: r.Reason})
	}
	for _, r := range u.Deny {
		up.Deny = append(up.Deny, UpgradeRule{From: r.From, To: r.To, Reason: r.Reason})
	}
	for _, b := range u.Breaking {
		up.Breaking = append(up.Breaking, UpgradeRule{Name: b.Name, From: b.From, To: b.To, Reason: b.Message})
	}
	return up
}

// scenariosOf is the scenarios an entry holds in, or always ("") for an entry naming none.
func scenariosOf(names []string) []string {
	if len(names) == 0 {
		return []string{""}
	}
	return names
}

// scenarioOrder is metadata.cue's scenario names in the order it declares them, which is the order the page shows.
func scenarioOrder(src []byte) ([]string, error) {
	f, err := parser.ParseFile("metadata.cue", src)
	if err != nil {
		return nil, err
	}
	for _, d := range f.Decls {
		if fd, ok := d.(*ast.Field); ok && labelName(fd.Label) == "scenarios" {
			if st, ok := fd.Value.(*ast.StructLit); ok {
				var out []string
				for _, e := range st.Elts {
					if sf, ok := e.(*ast.Field); ok {
						out = append(out, labelName(sf.Label))
					}
				}
				return out, nil
			}
		}
	}
	return nil, nil
}

// labelName is a field label's name, quoted or not.
func labelName(l ast.Label) string {
	name, _, _ := ast.LabelName(l)
	return name
}

// assignments flattens an example's parameters into key=value pairs in key order, nested keys joined with dots.
func assignments(prefix string, v any) []string {
	if m, ok := v.(map[string]any); ok {
		keys := make([]string, 0, len(m))
		for k := range m {
			keys = append(keys, k)
		}
		sort.Strings(keys)
		var out []string
		for _, k := range keys {
			out = append(out, assignments(prefix+k+".", m[k])...)
		}
		return out
	}
	return []string{fmt.Sprintf("%s=%v", strings.TrimSuffix(prefix, "."), v)}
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
		if e.Name == d.Name || e.Name == d.Type() || (d.Crate != "" && e.Name == d.Crate+"/*/"+d.ShortName()) {
			return e.Scenario
		}
	}
	if d.Crate != "" {
		return c.lineScenario(d.Crate + "/" + d.APIVersion)
	}
	return ""
}

// lineScenario is the scenario a crate line, <crate>/<apiVersion>, is installed in; "" when it always is.
func (c *Conditions) lineScenario(line string) string {
	for _, e := range c.Lines {
		if e.Name == line {
			return e.Scenario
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
