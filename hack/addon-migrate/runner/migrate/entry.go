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

// Package migrate runs an addon's migrations: guards and migrations kept as entries in labelled ConfigMaps, picked
// for the move from the version that runs to the target, and executed in process as one workflow.
package migrate

import (
	"context"
	"encoding/json"
	"fmt"
	"sort"
	"strings"

	"cuelang.org/go/cue/cuecontext"
	corev1 "k8s.io/api/core/v1"
	kerrors "k8s.io/apimachinery/pkg/api/errors"
	"sigs.k8s.io/controller-runtime/pkg/client"
	"sigs.k8s.io/yaml"
)

const (
	// LabelFor names the addon a migrations ConfigMap is for.
	LabelFor = "addons.oam.dev/migrations-for"
	// AnnotationFormat is the format a migrations ConfigMap's entries are written in.
	AnnotationFormat = "addons.oam.dev/migrations-format"
	// Format is the entry format this runner reads.
	Format = "v1"
)

// Kind is what an entry does.
type Kind string

const (
	// KindDetect reports the version that runs, as its template's `version` field.
	KindDetect Kind = "detect"
	// KindGuard refuses a move it can't allow; it always runs, whatever the parameters.
	KindGuard Kind = "guard"
	// KindMigration changes something; it runs only when migrations, and it, are enabled.
	KindMigration Kind = "migration"
)

// Phase is when an entry runs, relative to the addon's deploy.
type Phase string

const (
	// PhasePre runs before the deploy.
	PhasePre Phase = "pre"
	// PhasePost runs after it.
	PhasePost Phase = "post"
	// PhaseGuard runs guards alone, on every install and upgrade, ahead of the others: a check of the cluster rather
	// than of the move, so it reads no record and takes no from or to.
	PhaseGuard Phase = "guard"
	// PhaseVerify runs guards alone, on every install and upgrade, after the deploy: a check of what the install made,
	// such as a node a controller only marks once it runs. Like the guard phase it reads no record and takes no from
	// or to.
	PhaseVerify Phase = "verify"
)

// checks is whether the phase runs guards alone, as a check of the cluster rather than of the move.
func (p Phase) checks() bool { return p == PhaseGuard || p == PhaseVerify }

// Entry is one detect, guard or migration: the key it is stored under, and its fields.
type Entry struct {
	Name string `json:"-"`
	// Source is the ConfigMap it came from.
	Source string `json:"-"`
	// Addon is set for an entry from the addon's own ConfigMap, rather than an attached one.
	Addon bool `json:"-"`

	Kind        Kind       `json:"kind"`
	Phase       Phase      `json:"phase,omitempty"`
	Description string     `json:"description"`
	From        Constraint `json:"from,omitempty"`
	To          Constraint `json:"to,omitempty"`
	// After places a migration just after the entry it names, when that entry is in the same plan.
	After string `json:"after,omitempty"`
	// Replaces leaves the named migration out while this one is enabled and either applies or has already run, in
	// either phase, and records it as run when this one runs.
	Replaces string `json:"replaces,omitempty"`
	// Template is the step template the entry runs: a workflow step body, run with an empty parameter.
	Template string `json:"template"`
}

// OwnName is the name of the ConfigMap holding an addon's own migrations.
func OwnName(addon string) string { return addon + "-migrations" }

// Load reads the addon's own migrations ConfigMap and each attached one, in that order, entries in name order within
// each. Every ConfigMap must be labelled for the addon and written in a format this runner reads.
func Load(ctx context.Context, cli client.Reader, namespace, addon string, attach []string) ([]Entry, error) {
	var all []Entry
	seen := map[string]string{}
	for i, name := range append([]string{OwnName(addon)}, attach...) {
		own := i == 0
		what := fmt.Sprintf("attached ConfigMap %s/%s", namespace, name)
		if own {
			what = fmt.Sprintf("the %s addon's migrations, ConfigMap %s/%s", addon, namespace, name)
		}
		cm := &corev1.ConfigMap{}
		if err := cli.Get(ctx, client.ObjectKey{Namespace: namespace, Name: name}, cm); err != nil {
			if kerrors.IsNotFound(err) {
				return nil, fmt.Errorf("%s: not found", what)
			}
			return nil, fmt.Errorf("%s: %w", what, err)
		}
		switch got, ok := cm.Labels[LabelFor]; {
		case !ok:
			return nil, fmt.Errorf("%s is not labelled %s: %s", what, LabelFor, addon)
		case got != addon:
			return nil, fmt.Errorf("%s is for addon %q, not %q", what, got, addon)
		}
		if f := cm.Annotations[AnnotationFormat]; f != Format {
			return nil, fmt.Errorf("%s is in migrations format %q; this runner reads %s", what, f, Format)
		}
		where := fmt.Sprintf("ConfigMap %s/%s", namespace, name)
		keys := make([]string, 0, len(cm.Data))
		for k := range cm.Data {
			keys = append(keys, k)
		}
		sort.Strings(keys)
		for _, k := range keys {
			if prev, ok := seen[k]; ok {
				return nil, fmt.Errorf("%s: entry %s is already in %s", what, k, prev)
			}
			seen[k] = where
			e, err := parseEntry(k, cm.Data[k])
			if err != nil {
				return nil, fmt.Errorf("%s: entry %s: %w", where, k, err)
			}
			e.Source, e.Addon = name, own
			all = append(all, e)
		}
	}
	return all, nil
}

func parseEntry(name, data string) (Entry, error) {
	e := Entry{}
	if err := yaml.UnmarshalStrict([]byte(data), &e); err != nil {
		return e, err
	}
	e.Name = name
	switch e.Kind {
	case KindDetect, KindGuard, KindMigration:
	default:
		return e, fmt.Errorf("kind is %q; want detect, guard or migration", e.Kind)
	}
	switch e.Phase {
	case "":
		e.Phase = PhasePre
	case PhasePre:
	case PhasePost:
		if e.Kind != KindMigration {
			return e, fmt.Errorf("a %s runs in the pre phase only", e.Kind)
		}
	case PhaseGuard, PhaseVerify:
		if e.Kind != KindGuard {
			return e, fmt.Errorf("the %s phase runs guards alone, not a %s", e.Phase, e.Kind)
		}
		if len(e.From) > 0 || len(e.To) > 0 {
			return e, fmt.Errorf("a guard in the %s phase runs on every install, so it takes no from or to", e.Phase)
		}
	default:
		return e, fmt.Errorf("phase is %q; want pre, post, guard or verify", e.Phase)
	}
	if e.Kind != KindMigration {
		if e.After != "" {
			return e, fmt.Errorf("after is for a migration, not a %s", e.Kind)
		}
		if e.Replaces != "" {
			return e, fmt.Errorf("replaces is for a migration, not a %s", e.Kind)
		}
	}
	if e.Description == "" {
		return e, fmt.Errorf("description is required")
	}
	if e.Template == "" {
		return e, fmt.Errorf("template is required")
	}
	for field, c := range map[string]Constraint{"from": e.From, "to": e.To} {
		if err := c.check(); err != nil {
			return e, fmt.Errorf("%s: %w", field, err)
		}
	}
	return e, nil
}

// Constraint is a CUE constraint for each version part it names: {major: "1", minor: ">=20"}.
type Constraint map[string]string

// UnmarshalJSON takes each part as a number or a CUE expression.
func (c *Constraint) UnmarshalJSON(b []byte) error {
	raw := map[string]json.RawMessage{}
	if err := json.Unmarshal(b, &raw); err != nil {
		return err
	}
	*c = Constraint{}
	for k, v := range raw {
		var s string
		if err := json.Unmarshal(v, &s); err == nil {
			(*c)[k] = s
			continue
		}
		var n json.Number
		if err := json.Unmarshal(v, &n); err != nil {
			return fmt.Errorf("%s: want a number or a CUE expression", k)
		}
		(*c)[k] = n.String()
	}
	return nil
}

// check refuses a part other than major, minor or patch, and an expression that is empty, isn't CUE or can't be a
// whole number, so a mistake fails when the entry loads rather than never matching.
func (c Constraint) check() error {
	cctx := cuecontext.New()
	for _, k := range sortedKeys(c) {
		switch k {
		case "major", "minor", "patch":
		default:
			return fmt.Errorf("%s is not major, minor or patch", k)
		}
		if strings.TrimSpace(c[k]) == "" {
			return fmt.Errorf("%s is empty", k)
		}
		expr := cctx.CompileString(c[k])
		if err := expr.Err(); err != nil {
			return fmt.Errorf("%s: %q: %w", k, c[k], err)
		}
		if expr.Unify(cctx.CompileString("int")).Validate() != nil {
			return fmt.Errorf("%s: %q can never match a number", k, c[k])
		}
	}
	return nil
}

func sortedKeys[V any](m map[string]V) []string {
	out := make([]string, 0, len(m))
	for k := range m {
		out = append(out, k)
	}
	sort.Strings(out)
	return out
}
