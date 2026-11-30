/*
Copyright 2026 The KubeVela Authors.

Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at

    http://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS,
WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
See the License for the specific language governing permissions and
limitations under the License.
*/

package migrate

import (
	"encoding/json"
	"fmt"
	"regexp"
	"sort"
	"strconv"
	"strings"

	"cuelang.org/go/cue"
	"cuelang.org/go/cue/cuecontext"
)

// Version is a release's major, minor and patch.
type Version struct {
	Major, Minor, Patch int
}

func (v Version) String() string { return fmt.Sprintf("%d.%d.%d", v.Major, v.Minor, v.Patch) }

var versionRE = regexp.MustCompile(`^v?(\d+)\.(\d+)(?:\.(\d+))?(?:[-+].*)?$`)

// ParseVersion reads 1.2.3, v1.2.3 or 1.2 (patch 0); a pre-release or build suffix is ignored.
func ParseVersion(s string) (Version, error) {
	m := versionRE.FindStringSubmatch(s)
	if m == nil {
		return Version{}, fmt.Errorf("%q is not a version (major.minor or major.minor.patch)", s)
	}
	var parts [3]int
	for i, p := range m[1:4] {
		if p == "" {
			continue
		}
		n, err := strconv.Atoi(p)
		if err != nil {
			return Version{}, fmt.Errorf("%q is not a version: %w", s, err)
		}
		parts[i] = n
	}
	return Version{parts[0], parts[1], parts[2]}, nil
}

// Matches reports whether v meets every part the constraint names.
func (c Constraint) Matches(v Version) (bool, error) {
	if len(c) == 0 {
		return true, nil
	}
	cctx := cuecontext.New()
	parts := map[string]int{"major": v.Major, "minor": v.Minor, "patch": v.Patch}
	for _, k := range sortedKeys(c) {
		expr := cctx.CompileString(c[k])
		if err := expr.Err(); err != nil {
			return false, fmt.Errorf("%s: %q: %w", k, c[k], err)
		}
		if err := expr.Unify(cctx.Encode(parts[k])).Validate(cue.Concrete(true)); err != nil {
			return false, nil
		}
	}
	return true, nil
}

// EntryParams are one entry's parameters: whether it is enabled, and the properties its template gets.
type EntryParams struct {
	Enabled    *bool                  `json:"enabled,omitempty"`
	Properties map[string]interface{} `json:"-"`
}

// Params are the addon's migration parameters. Migrations run only when Enabled; guards always run.
type Params struct {
	Enabled bool                   `json:"enabled"`
	Attach  []string               `json:"attach,omitempty"`
	Entries map[string]EntryParams `json:"-"`
}

// UnmarshalJSON reads the addon's migration parameter object: enabled and attach, and an object per entry holding its
// own enabled and the properties its template gets.
func (p *Params) UnmarshalJSON(b []byte) error {
	raw := map[string]json.RawMessage{}
	if err := json.Unmarshal(b, &raw); err != nil {
		return err
	}
	*p = Params{Entries: map[string]EntryParams{}}
	for k, v := range raw {
		switch k {
		case "enabled":
			if err := json.Unmarshal(v, &p.Enabled); err != nil {
				return fmt.Errorf("migration parameter enabled: %w", err)
			}
		case "attach":
			if err := json.Unmarshal(v, &p.Attach); err != nil {
				return fmt.Errorf("migration parameter attach: %w", err)
			}
		default:
			props := map[string]interface{}{}
			if err := json.Unmarshal(v, &props); err != nil {
				return fmt.Errorf("migration parameter %s: want an object of its parameters", k)
			}
			ep := EntryParams{Properties: props}
			if e, ok := props["enabled"]; ok {
				b, ok := e.(bool)
				if !ok {
					return fmt.Errorf("migration parameter %s.enabled: want true or false", k)
				}
				ep.Enabled = &b
				delete(props, "enabled")
			}
			p.Entries[k] = ep
		}
	}
	return nil
}

// Selection is the move a plan is for.
type Selection struct {
	Phase Phase
	// From is the version that runs, or nil when none does yet.
	From   *Version
	To     Version
	Params Params
	// Ran are the migrations already recorded as run.
	Ran map[string]bool
}

// Plan picks the guards and migrations for the selection, in the order they run: the addon's guards, then attached
// guards, then the addon's migrations, then attached ones; within each, by name. A migration's After moves it to
// just after the entry it names, if that entry is in the plan, but never ahead of a guard. A migration's Replaces
// leaves the one it names out only when the replacement is enabled and applies to this move, or has run already.
func Plan(entries []Entry, sel Selection) ([]Entry, error) {
	replaced := map[string]bool{}
	for _, e := range entries {
		if e.Kind != KindMigration || e.Replaces == "" || !enabled(sel.Params, e.Name) {
			continue
		}
		ok, err := e.applies(sel)
		if err != nil {
			return nil, err
		}
		if ok || sel.Ran[e.Name] {
			replaced[e.Replaces] = true
		}
	}
	groups := make([][]Entry, 4)
	for _, e := range entries {
		if e.Kind == KindDetect || e.Phase != sel.Phase {
			continue
		}
		if e.Kind == KindMigration && (!sel.Params.Enabled || replaced[e.Name] || sel.Ran[e.Name] || !enabled(sel.Params, e.Name)) {
			continue
		}
		ok, err := e.applies(sel)
		if err != nil {
			return nil, err
		}
		if !ok {
			continue
		}
		g := 0
		if e.Kind == KindMigration {
			g = 2
		}
		if !e.Addon {
			g++
		}
		groups[g] = append(groups[g], e)
	}
	var plan []Entry
	for _, g := range groups {
		sort.Slice(g, func(i, j int) bool { return g[i].Name < g[j].Name })
		plan = append(plan, g...)
	}
	return place(plan)
}

func enabled(p Params, name string) bool {
	ep, ok := p.Entries[name]
	return !ok || ep.Enabled == nil || *ep.Enabled
}

func (e Entry) applies(sel Selection) (bool, error) {
	if len(e.From) > 0 {
		if sel.From == nil {
			return false, nil
		}
		ok, err := e.From.Matches(*sel.From)
		if err != nil || !ok {
			return false, wrap(e, "from", err)
		}
	}
	ok, err := e.To.Matches(sel.To)
	return ok, wrap(e, "to", err)
}

func wrap(e Entry, field string, err error) error {
	if err == nil {
		return nil
	}
	return fmt.Errorf("%s %s: %s: %w", e.Kind, e.Name, field, err)
}

// place puts each migration whose After names an entry in the plan just after that entry, a chain of Afters
// included, and keeps every other entry where it is. Several after one entry follow it in plan order.
func place(plan []Entry) ([]Entry, error) {
	in := map[string]bool{}
	for _, e := range plan {
		in[e.Name] = true
	}
	var roots []Entry
	followers := map[string][]Entry{}
	for _, e := range plan {
		if e.Kind == KindMigration && in[e.After] {
			followers[e.After] = append(followers[e.After], e)
		} else {
			roots = append(roots, e)
		}
	}
	out := make([]Entry, 0, len(plan))
	var add func(e Entry)
	add = func(e Entry) {
		out = append(out, e)
		for _, f := range followers[e.Name] {
			add(f)
		}
	}
	for _, e := range roots {
		add(e)
	}
	if len(out) < len(plan) {
		placed := map[string]bool{}
		for _, e := range out {
			placed[e.Name] = true
		}
		var looped []Entry
		for _, e := range plan {
			if !placed[e.Name] {
				looped = append(looped, e)
			}
		}
		return nil, fmt.Errorf("migrations %s: their afters loop", describe(looped))
	}
	for i, e := range out {
		if e.Kind != KindMigration {
			continue
		}
		for _, g := range out[i+1:] {
			if g.Kind == KindGuard {
				return nil, fmt.Errorf("migration %s: after %s would run it before guard %s; a migration runs after every guard", e.Name, e.After, g.Name)
			}
		}
	}
	return out, nil
}

// describe joins entry names for a message.
func describe(es []Entry) string { return strings.Join(names(es), ", ") }
