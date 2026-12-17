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
	"context"
	"testing"

	"github.com/stretchr/testify/require"
	corev1 "k8s.io/api/core/v1"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"sigs.k8s.io/controller-runtime/pkg/client"
	"sigs.k8s.io/controller-runtime/pkg/client/fake"
)

func migrations(name, addon, format string, data map[string]string) *corev1.ConfigMap {
	cm := &corev1.ConfigMap{
		ObjectMeta: metav1.ObjectMeta{Name: name, Namespace: "vela-system", Labels: map[string]string{}, Annotations: map[string]string{}},
		Data:       data,
	}
	if addon != "" {
		cm.Labels[LabelFor] = addon
	}
	if format != "" {
		cm.Annotations[AnnotationFormat] = format
	}
	return cm
}

const guardYAML = `kind: guard
description: Refuses a downgrade
template: |
  parameter: {}
`

const migrationYAML = `kind: migration
phase: post
description: Deletes the old HelmRelease
from: {major: 1, minor: ">=20"}
to: {major: 2}
after: other
replaces: theirs
template: |
  parameter: {}
`

func fakeClient(objs ...client.Object) client.Client {
	return fake.NewClientBuilder().WithObjects(objs...).Build()
}

func TestLoad(t *testing.T) {
	ctx := context.Background()
	own := migrations("crossplane-migrations", "crossplane", Format, map[string]string{"b-guard": guardYAML, "a-move": migrationYAML})

	t.Run("reads the addon's own and each attached ConfigMap, entries in name order", func(t *testing.T) {
		r := require.New(t)
		team := migrations("team-a", "crossplane", Format, map[string]string{"team-move": migrationYAML})
		entries, err := Load(ctx, fakeClient(own, team), "vela-system", "crossplane", []string{"team-a"})
		r.NoError(err)
		r.Len(entries, 3)
		r.Equal([]string{"a-move", "b-guard", "team-move"}, []string{entries[0].Name, entries[1].Name, entries[2].Name})
		r.True(entries[0].Addon)
		r.False(entries[2].Addon)
		r.Equal("team-a", entries[2].Source)

		m := entries[0]
		r.Equal(KindMigration, m.Kind)
		r.Equal(PhasePost, m.Phase)
		r.Equal("Deletes the old HelmRelease", m.Description)
		r.Equal(Constraint{"major": "1", "minor": ">=20"}, m.From)
		r.Equal(Constraint{"major": "2"}, m.To)
		r.Equal("other", m.After)
		r.Equal("theirs", m.Replaces)
		r.Contains(m.Template, "parameter: {}")
	})

	t.Run("a guard defaults to the pre phase", func(t *testing.T) {
		r := require.New(t)
		entries, err := Load(ctx, fakeClient(own), "vela-system", "crossplane", nil)
		r.NoError(err)
		r.Equal(PhasePre, entries[1].Phase)
	})

	for name, tc := range map[string]struct {
		objs   []client.Object
		attach []string
		err    string
	}{
		"the addon's ConfigMap is missing": {
			err: `the crossplane addon's migrations, ConfigMap vela-system/crossplane-migrations: not found`,
		},
		"an attached ConfigMap is missing": {
			objs: []client.Object{own}, attach: []string{"team-a"},
			err: `attached ConfigMap vela-system/team-a: not found`,
		},
		"an attached ConfigMap is for another addon": {
			objs:   []client.Object{own, migrations("team-a", "cert-manager", Format, nil)},
			attach: []string{"team-a"},
			err:    `attached ConfigMap vela-system/team-a is for addon "cert-manager", not "crossplane"`,
		},
		"an attached ConfigMap has no addon label": {
			objs:   []client.Object{own, migrations("team-a", "", Format, nil)},
			attach: []string{"team-a"},
			err:    `attached ConfigMap vela-system/team-a is not labelled ` + LabelFor + `: crossplane`,
		},
		"a format this runner doesn't know": {
			objs:   []client.Object{own, migrations("team-a", "crossplane", "v2", nil)},
			attach: []string{"team-a"},
			err:    `attached ConfigMap vela-system/team-a is in migrations format "v2"; this runner reads v1`,
		},
		"two entries share a name": {
			objs:   []client.Object{own, migrations("team-a", "crossplane", Format, map[string]string{"a-move": guardYAML})},
			attach: []string{"team-a"},
			err:    `attached ConfigMap vela-system/team-a: entry a-move is already in ConfigMap vela-system/crossplane-migrations`,
		},
		"an unknown kind": {
			objs: []client.Object{migrations("crossplane-migrations", "crossplane", Format, map[string]string{"x": "kind: step\ndescription: d\ntemplate: t\n"})},
			err:  `ConfigMap vela-system/crossplane-migrations: entry x: kind is "step"; want detect, guard or migration`,
		},
		"a guard in the post phase": {
			objs: []client.Object{migrations("crossplane-migrations", "crossplane", Format, map[string]string{"x": "kind: guard\nphase: post\ndescription: d\ntemplate: t\n"})},
			err:  `ConfigMap vela-system/crossplane-migrations: entry x: a guard runs in the pre phase only`,
		},
		"a migration in the guard phase": {
			objs: []client.Object{migrations("crossplane-migrations", "crossplane", Format, map[string]string{"x": "kind: migration\nphase: guard\ndescription: d\ntemplate: t\n"})},
			err:  `ConfigMap vela-system/crossplane-migrations: entry x: the guard phase runs guards alone, not a migration`,
		},
		"a guard in the guard phase with from": {
			objs: []client.Object{migrations("crossplane-migrations", "crossplane", Format, map[string]string{"x": "kind: guard\nphase: guard\nfrom: {major: 1}\ndescription: d\ntemplate: t\n"})},
			err:  `ConfigMap vela-system/crossplane-migrations: entry x: a guard in the guard phase runs on every install, so it takes no from or to`,
		},
		"a migration in the verify phase": {
			objs: []client.Object{migrations("crossplane-migrations", "crossplane", Format, map[string]string{"x": "kind: migration\nphase: verify\ndescription: d\ntemplate: t\n"})},
			err:  `ConfigMap vela-system/crossplane-migrations: entry x: the verify phase runs guards alone, not a migration`,
		},
		"a guard in the verify phase with to": {
			objs: []client.Object{migrations("crossplane-migrations", "crossplane", Format, map[string]string{"x": "kind: guard\nphase: verify\nto: {major: 2}\ndescription: d\ntemplate: t\n"})},
			err:  `ConfigMap vela-system/crossplane-migrations: entry x: a guard in the verify phase runs on every install, so it takes no from or to`,
		},
		"an unknown phase": {
			objs: []client.Object{migrations("crossplane-migrations", "crossplane", Format, map[string]string{"x": "kind: guard\nphase: after\ndescription: d\ntemplate: t\n"})},
			err:  `ConfigMap vela-system/crossplane-migrations: entry x: phase is "after"; want pre, post, guard or verify`,
		},
		"a guard with after": {
			objs: []client.Object{migrations("crossplane-migrations", "crossplane", Format, map[string]string{"x": "kind: guard\nafter: move\ndescription: d\ntemplate: t\n"})},
			err:  `ConfigMap vela-system/crossplane-migrations: entry x: after is for a migration, not a guard`,
		},
		"a detect with replaces": {
			objs: []client.Object{migrations("crossplane-migrations", "crossplane", Format, map[string]string{"x": "kind: detect\nreplaces: move\ndescription: d\ntemplate: t\n"})},
			err:  `ConfigMap vela-system/crossplane-migrations: entry x: replaces is for a migration, not a detect`,
		},
		"no description": {
			objs: []client.Object{migrations("crossplane-migrations", "crossplane", Format, map[string]string{"x": "kind: guard\ntemplate: t\n"})},
			err:  `ConfigMap vela-system/crossplane-migrations: entry x: description is required`,
		},
		"no template": {
			objs: []client.Object{migrations("crossplane-migrations", "crossplane", Format, map[string]string{"x": "kind: guard\ndescription: d\n"})},
			err:  `ConfigMap vela-system/crossplane-migrations: entry x: template is required`,
		},
		"a version part that isn't major, minor or patch": {
			objs: []client.Object{migrations("crossplane-migrations", "crossplane", Format, map[string]string{"x": "kind: guard\ndescription: d\nfrom: {build: 1}\ntemplate: t\n"})},
			err:  `ConfigMap vela-system/crossplane-migrations: entry x: from: build is not major, minor or patch`,
		},
		"an empty version part": {
			objs: []client.Object{migrations("crossplane-migrations", "crossplane", Format, map[string]string{"x": "kind: guard\ndescription: d\nto: {minor: }\ntemplate: t\n"})},
			err:  `ConfigMap vela-system/crossplane-migrations: entry x: to: minor is empty`,
		},
		"a version part that isn't CUE": {
			objs: []client.Object{migrations("crossplane-migrations", "crossplane", Format, map[string]string{"x": "kind: guard\ndescription: d\nto: {minor: \">=twenty\"}\ntemplate: t\n"})},
			err:  `ConfigMap vela-system/crossplane-migrations: entry x: to: minor: ">=twenty": reference "twenty" not found`,
		},
		"a version part that can't be a number": {
			objs: []client.Object{migrations("crossplane-migrations", "crossplane", Format, map[string]string{"x": "kind: guard\ndescription: d\nfrom: {major: '\"1\"'}\ntemplate: t\n"})},
			err:  `ConfigMap vela-system/crossplane-migrations: entry x: from: major: "\"1\"" can never match a number`,
		},
	} {
		t.Run(name, func(t *testing.T) {
			_, err := Load(ctx, fakeClient(tc.objs...), "vela-system", "crossplane", tc.attach)
			require.EqualError(t, err, tc.err)
		})
	}
}
