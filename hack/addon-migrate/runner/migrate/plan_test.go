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
	"testing"

	"github.com/stretchr/testify/require"
)

func TestParseVersion(t *testing.T) {
	for in, want := range map[string]Version{
		"v1.21.3":     {1, 21, 3},
		"2.0.8":       {2, 0, 8},
		"1.20":        {1, 20, 0},
		"v2.1.0-rc.1": {2, 1, 0},
		"1.2.3+build": {1, 2, 3},
	} {
		got, err := ParseVersion(in)
		require.NoError(t, err, in)
		require.Equal(t, want, got, in)
	}
	for _, in := range []string{"", "1", "v1.x.0", "latest", "99999999999999999999.0.0"} {
		_, err := ParseVersion(in)
		require.Error(t, err, in)
	}
}

func TestConstraintMatches(t *testing.T) {
	v := Version{1, 20, 15}
	for name, tc := range map[string]struct {
		c    Constraint
		want bool
	}{
		"empty matches anything":   {Constraint{}, true},
		"an exact major":           {Constraint{"major": "1"}, true},
		"another major":            {Constraint{"major": "2"}, false},
		"a range on minor":         {Constraint{"major": "1", "minor": ">=20"}, true},
		"a range it misses":        {Constraint{"minor": "<20"}, false},
		"a disjunction":            {Constraint{"minor": "19 | 20"}, true},
		"a combined range":         {Constraint{"patch": ">=10 & <20"}, true},
		"a combined range it miss": {Constraint{"patch": ">=0 & <10"}, false},
	} {
		got, err := tc.c.Matches(v)
		require.NoError(t, err, name)
		require.Equal(t, tc.want, got, name)
	}
	_, err := Constraint{"minor": ">=twenty"}.Matches(v)
	require.ErrorContains(t, err, `minor: ">=twenty"`)
}

func entry(name string, kind Kind, addon bool, mod ...func(*Entry)) Entry {
	e := Entry{Name: name, Kind: kind, Phase: PhasePre, Addon: addon, Description: name, Template: "t"}
	for _, m := range mod {
		m(&e)
	}
	return e
}

func on() Params { return Params{Enabled: true} }

func TestPlan(t *testing.T) {
	from := &Version{1, 20, 15}
	to := Version{2, 0, 8}

	t.Run("addon guards, user guards, addon migrations, then user migrations", func(t *testing.T) {
		r := require.New(t)
		got, err := Plan([]Entry{
			entry("user-move", KindMigration, false),
			entry("addon-move", KindMigration, true),
			entry("user-guard", KindGuard, false),
			entry("addon-guard", KindGuard, true),
		}, Selection{Phase: PhasePre, From: from, To: to, Params: on()})
		r.NoError(err)
		r.Equal([]string{"addon-guard", "user-guard", "addon-move", "user-move"}, names(got))
	})

	t.Run("by name within each group, whatever order they come in", func(t *testing.T) {
		r := require.New(t)
		got, err := Plan([]Entry{
			entry("z-move", KindMigration, true),
			entry("a-move", KindMigration, true),
			entry("z-guard", KindGuard, false),
			entry("a-guard", KindGuard, false),
		}, Selection{Phase: PhasePre, From: from, To: to, Params: on()})
		r.NoError(err)
		r.Equal([]string{"a-guard", "z-guard", "a-move", "z-move"}, names(got))
	})

	t.Run("only the phase asked for", func(t *testing.T) {
		got, err := Plan([]Entry{
			entry("pre", KindMigration, true),
			entry("post", KindMigration, true, func(e *Entry) { e.Phase = PhasePost }),
		}, Selection{Phase: PhasePost, From: from, To: to, Params: on()})
		require.NoError(t, err)
		require.Equal(t, []string{"post"}, names(got))
	})

	t.Run("from matches the running version and to the target", func(t *testing.T) {
		got, err := Plan([]Entry{
			entry("1-to-2", KindMigration, true, func(e *Entry) { e.From = Constraint{"major": "1"}; e.To = Constraint{"major": "2"} }),
			entry("2-to-3", KindMigration, true, func(e *Entry) { e.From = Constraint{"major": "2"}; e.To = Constraint{"major": "3"} }),
			entry("any", KindGuard, true),
		}, Selection{Phase: PhasePre, From: from, To: to, Params: on()})
		require.NoError(t, err)
		require.Equal(t, []string{"any", "1-to-2"}, names(got))
	})

	t.Run("with no running version, an entry constrained on from is left out", func(t *testing.T) {
		got, err := Plan([]Entry{
			entry("needs-from", KindGuard, true, func(e *Entry) { e.From = Constraint{"major": "1"} }),
			entry("first-install", KindMigration, true, func(e *Entry) { e.To = Constraint{"major": "2"} }),
		}, Selection{Phase: PhasePre, To: to, Params: on()})
		require.NoError(t, err)
		require.Equal(t, []string{"first-install"}, names(got))
	})

	t.Run("guards run with migrations switched off; migrations don't", func(t *testing.T) {
		got, err := Plan([]Entry{
			entry("guard", KindGuard, true),
			entry("move", KindMigration, true),
		}, Selection{Phase: PhasePre, From: from, To: to})
		require.NoError(t, err)
		require.Equal(t, []string{"guard"}, names(got))
	})

	t.Run("a migration switched off on its own", func(t *testing.T) {
		off := false
		p := on()
		p.Entries = map[string]EntryParams{"move": {Enabled: &off}}
		got, err := Plan([]Entry{entry("move", KindMigration, true), entry("other", KindMigration, true)},
			Selection{Phase: PhasePre, From: from, To: to, Params: p})
		require.NoError(t, err)
		require.Equal(t, []string{"other"}, names(got))
	})

	t.Run("a migration already recorded doesn't run again", func(t *testing.T) {
		got, err := Plan([]Entry{entry("done", KindMigration, true), entry("new", KindMigration, true)},
			Selection{Phase: PhasePre, From: from, To: to, Params: on(), Ran: map[string]bool{"done": true}})
		require.NoError(t, err)
		require.Equal(t, []string{"new"}, names(got))
	})

	t.Run("replaces leaves the one it names out", func(t *testing.T) {
		got, err := Plan([]Entry{
			entry("ours", KindMigration, true),
			entry("theirs", KindMigration, false, func(e *Entry) { e.Replaces = "ours" }),
		}, Selection{Phase: PhasePre, From: from, To: to, Params: on()})
		require.NoError(t, err)
		require.Equal(t, []string{"theirs"}, names(got))
	})

	t.Run("a replacement that doesn't apply leaves the one it names in", func(t *testing.T) {
		off := false
		p := on()
		p.Entries = map[string]EntryParams{"switched-off": {Enabled: &off}}
		got, err := Plan([]Entry{
			entry("a", KindMigration, true),
			entry("b", KindMigration, true),
			entry("other-version", KindMigration, false, func(e *Entry) { e.Replaces, e.To = "a", Constraint{"major": "9"} }),
			entry("switched-off", KindMigration, false, func(e *Entry) { e.Replaces = "b" }),
		}, Selection{Phase: PhasePre, From: from, To: to, Params: p})
		require.NoError(t, err)
		require.Equal(t, []string{"a", "b"}, names(got))
	})

	t.Run("a replacement in the other phase, or already run, still leaves the one it names out", func(t *testing.T) {
		got, err := Plan([]Entry{
			entry("a", KindMigration, true),
			entry("b", KindMigration, true),
			entry("later", KindMigration, false, func(e *Entry) { e.Replaces, e.Phase = "a", PhasePost }),
			entry("done", KindMigration, false, func(e *Entry) { e.Replaces = "b" }),
		}, Selection{Phase: PhasePre, From: from, To: to, Params: on(), Ran: map[string]bool{"done": true}})
		require.NoError(t, err)
		require.Empty(t, names(got))
	})

	t.Run("after moves an entry to just after the one it names", func(t *testing.T) {
		got, err := Plan([]Entry{
			entry("a", KindMigration, true),
			entry("b", KindMigration, true),
			entry("c", KindMigration, true),
			entry("mine", KindMigration, false, func(e *Entry) { e.After = "a" }),
		}, Selection{Phase: PhasePre, From: from, To: to, Params: on()})
		require.NoError(t, err)
		require.Equal(t, []string{"a", "mine", "b", "c"}, names(got))
	})

	t.Run("after follows a chain", func(t *testing.T) {
		got, err := Plan([]Entry{
			entry("a", KindMigration, true, func(e *Entry) { e.After = "b" }),
			entry("b", KindMigration, true, func(e *Entry) { e.After = "c" }),
			entry("c", KindMigration, true),
			entry("d", KindMigration, true),
		}, Selection{Phase: PhasePre, From: from, To: to, Params: on()})
		require.NoError(t, err)
		require.Equal(t, []string{"c", "b", "a", "d"}, names(got))
	})

	t.Run("two after the same entry follow it in name order", func(t *testing.T) {
		got, err := Plan([]Entry{
			entry("a", KindMigration, true),
			entry("b", KindMigration, true),
			entry("x", KindMigration, false, func(e *Entry) { e.After = "a" }),
			entry("y", KindMigration, false, func(e *Entry) { e.After = "a" }),
		}, Selection{Phase: PhasePre, From: from, To: to, Params: on()})
		require.NoError(t, err)
		require.Equal(t, []string{"a", "x", "y", "b"}, names(got))
	})

	t.Run("afters that loop are refused", func(t *testing.T) {
		_, err := Plan([]Entry{
			entry("a", KindMigration, true, func(e *Entry) { e.After = "b" }),
			entry("b", KindMigration, true, func(e *Entry) { e.After = "a" }),
			entry("c", KindMigration, true),
		}, Selection{Phase: PhasePre, From: from, To: to, Params: on()})
		require.EqualError(t, err, "migrations a, b: their afters loop")
	})

	t.Run("after an entry not in this plan keeps its place", func(t *testing.T) {
		got, err := Plan([]Entry{
			entry("a", KindMigration, true),
			entry("mine", KindMigration, false, func(e *Entry) { e.After = "elsewhere" }),
		}, Selection{Phase: PhasePre, From: from, To: to, Params: on()})
		require.NoError(t, err)
		require.Equal(t, []string{"a", "mine"}, names(got))
	})

	t.Run("a migration can't run ahead of the guards", func(t *testing.T) {
		_, err := Plan([]Entry{
			entry("guard", KindGuard, true),
			entry("other-guard", KindGuard, true),
			entry("mine", KindMigration, false, func(e *Entry) { e.After = "guard" }),
		}, Selection{Phase: PhasePre, From: from, To: to, Params: on()})
		require.EqualError(t, err, "migration mine: after guard would run it before guard other-guard; a migration runs after every guard")
	})

	t.Run("only a migration's after and replaces count", func(t *testing.T) {
		got, err := Plan([]Entry{
			entry("guard", KindGuard, true, func(e *Entry) { e.After = "move" }),
			entry("detect", KindDetect, true, func(e *Entry) { e.Replaces = "move" }),
			entry("move", KindMigration, true),
		}, Selection{Phase: PhasePre, From: from, To: to, Params: on()})
		require.NoError(t, err)
		require.Equal(t, []string{"guard", "move"}, names(got))
	})

	t.Run("detect entries are never planned", func(t *testing.T) {
		got, err := Plan([]Entry{entry("detect", KindDetect, true), entry("guard", KindGuard, true)},
			Selection{Phase: PhasePre, From: from, To: to, Params: on()})
		require.NoError(t, err)
		require.Equal(t, []string{"guard"}, names(got))
	})
}

func TestParamsUnmarshal(t *testing.T) {
	r := require.New(t)
	p := Params{}
	r.NoError(json.Unmarshal([]byte(`{
		"enabled": true,
		"attach": ["team-a"],
		"crossplane-1-to-2": {"enabled": false, "allowExternalStores": true},
		"takeover": {"releaseName": "cp"}
	}`), &p))
	r.True(p.Enabled)
	r.Equal([]string{"team-a"}, p.Attach)
	r.False(*p.Entries["crossplane-1-to-2"].Enabled)
	r.Equal(map[string]interface{}{"allowExternalStores": true}, p.Entries["crossplane-1-to-2"].Properties)
	r.Nil(p.Entries["takeover"].Enabled)
	r.Equal(map[string]interface{}{"releaseName": "cp"}, p.Entries["takeover"].Properties)

	r.EqualError(json.Unmarshal([]byte(`{"takeover": true}`), &Params{}), "migration parameter takeover: want an object of its parameters")
}
