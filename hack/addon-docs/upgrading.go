package main

import (
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"

	"sigs.k8s.io/yaml"
)

// Migration is one of an addon's migrations/<name>.yaml: a step an upgrade runs, as hack/addon-migrate's runner reads it.
type Migration struct {
	Name        string         `json:"-"`
	Kind        string         `json:"kind"` // detect, guard or migration
	Phase       string         `json:"phase,omitempty"`
	Description string         `json:"description"`
	From        map[string]any `json:"from,omitempty"`
	To          map[string]any `json:"to,omitempty"`
	After       string         `json:"after,omitempty"`
	Replaces    string         `json:"replaces,omitempty"`
}

// readMigrations reads migrations/*.yaml, or nothing without the folder.
func readMigrations(dir string) ([]Migration, error) {
	files, _ := filepath.Glob(filepath.Join(dir, "migrations", "*.yaml"))
	sort.Strings(files)
	var out []Migration
	for _, f := range files {
		b, err := os.ReadFile(f) // #nosec G304
		if err != nil {
			return nil, err
		}
		var m Migration
		if err := yaml.Unmarshal(b, &m); err != nil {
			return nil, fmt.Errorf("migrations/%s: %w", filepath.Base(f), err)
		}
		m.Name = strings.TrimSuffix(filepath.Base(f), ".yaml")
		switch m.Kind {
		case "detect", "guard", "migration":
		default:
			return nil, fmt.Errorf("migrations/%s.yaml: kind is %q; want detect, guard or migration", m.Name, m.Kind)
		}
		if m.Description == "" {
			return nil, fmt.Errorf("migrations/%s.yaml: description is required", m.Name)
		}
		out = append(out, m)
	}
	return out, nil
}

// hasUpgradingPage says whether the addon gets an Upgrading page: it has migrations, or a docs/upgrading.md.
func (a *Addon) hasUpgradingPage() bool {
	_, prose := a.Docs["upgrading.md"]
	return prose || len(a.Migrations) > 0
}

// upgradingPage is the addon's docs/upgrading.md, then the steps an upgrade runs, in the order the runner plans them.
func upgradingPage(a *Addon, p Page) string {
	fm, body := splitFrontMatter(a.Docs["upgrading.md"])
	fm = setFrontMatter(fm, "title", "Upgrading")
	if !strings.Contains(fm, "sidebar_position:") {
		fm = setFrontMatter(fm, "sidebar_position", "25")
	}
	if p.offSidebar() && !strings.Contains(fm, "displayed_sidebar:") {
		fm = setFrontMatter(fm, "displayed_sidebar", "addons")
	}
	var b lines
	b.add("---\n" + fm + "---\n")
	if body != "" {
		b.add(fmt.Sprintf("<!-- From docs/upgrading.md in kubevela/catalog at %s. Edit it there. -->\n", p.Release.Tag))
		b.add(strings.TrimRight(body, "\n") + "\n")
	}
	if len(a.Migrations) > 0 {
		b.add(migrationSteps(a.Migrations)...)
	}
	return b.String()
}

// migrationSteps lists the checks, then the migrations before the chart and after it, as the runner orders them.
func migrationSteps(ms []Migration) []string {
	var checks, pre, post []Migration
	for _, m := range ms {
		switch {
		case m.Kind != "migration":
			checks = append(checks, m)
		case m.Phase == "post":
			post = append(post, m)
		default:
			pre = append(pre, m)
		}
	}
	sort.SliceStable(checks, func(i, j int) bool { return checks[i].Kind == "detect" && checks[j].Kind != "detect" })
	b := lines{"## What an upgrade runs\n",
		"A step that names a `from` version runs only on an upgrade from it. Checks run first and only read the " +
			"cluster. Migrations change it, so they run only with `migration.enabled=true`; " +
			"`migration.<name>.enabled=false` leaves one out."}
	group := func(title string, ms []Migration) {
		if len(ms) == 0 {
			return
		}
		b.add("\n### " + title + "\n")
		for _, m := range ms {
			item := "- `" + m.Name + "`"
			if from := versions(m.From); from != "" {
				item += ", from " + from
			}
			if to := versions(m.To); to != "" {
				item += " to " + to
			}
			item += ": " + esc(strings.TrimRight(m.Description, ".")) + "."
			if m.Replaces != "" {
				item += " Runs in place of `" + m.Replaces + "`."
			}
			b.add(item)
		}
	}
	group("Checks", checks)
	group("Before the chart", placed(pre))
	group("After the chart", placed(post))
	return b
}

// placed is a phase's migrations by name, with each whose after names another in the phase moved just behind it.
func placed(ms []Migration) []Migration {
	sort.SliceStable(ms, func(i, j int) bool { return ms[i].Name < ms[j].Name })
	in := map[string]bool{}
	for _, m := range ms {
		in[m.Name] = true
	}
	followers := map[string][]Migration{}
	var roots []Migration
	for _, m := range ms {
		if m.After != "" && in[m.After] && m.After != m.Name {
			followers[m.After] = append(followers[m.After], m)
		} else {
			roots = append(roots, m)
		}
	}
	var out []Migration
	seen := map[string]bool{}
	var walk func(m Migration)
	walk = func(m Migration) {
		if seen[m.Name] {
			return
		}
		seen[m.Name] = true
		out = append(out, m)
		for _, f := range followers[m.Name] {
			walk(f)
		}
	}
	for _, m := range roots {
		walk(m)
	}
	for _, m := range ms { // a cycle of afters: keep them, in name order
		walk(m)
	}
	return out
}

// versions reads a from or to constraint: {major: 3} is 3.x, {major: 1, minor: 20} is 1.20.x, and a part written as
// an expression is named, 0.x (minor `>=1`).
func versions(c map[string]any) string {
	if len(c) == 0 {
		return ""
	}
	var exact []string
	var exprs []string
	for _, part := range []string{"major", "minor", "patch"} {
		v, ok := c[part]
		if !ok {
			continue
		}
		if n, isNum := v.(float64); isNum && len(exprs) == 0 && len(exact) == indexOf(part) {
			exact = append(exact, fmt.Sprintf("%d", int(n)))
			continue
		}
		exprs = append(exprs, fmt.Sprintf("%s `%v`", part, v))
	}
	s := ""
	if len(exact) > 0 {
		s = strings.Join(exact, ".")
		if len(exact) < 3 {
			s += ".x"
		}
	}
	if len(exprs) > 0 {
		if s == "" {
			return strings.Join(exprs, ", ")
		}
		s += " (" + strings.Join(exprs, ", ") + ")"
	}
	return s
}

func indexOf(part string) int {
	return map[string]int{"major": 0, "minor": 1, "patch": 2}[part]
}
