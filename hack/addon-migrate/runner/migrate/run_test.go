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
	"bytes"
	"context"
	"sort"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/kubevela/pkg/util/singleton"
	"github.com/stretchr/testify/require"
	corev1 "k8s.io/api/core/v1"
	kerrors "k8s.io/apimachinery/pkg/api/errors"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"sigs.k8s.io/controller-runtime/pkg/client"
	"sigs.k8s.io/controller-runtime/pkg/client/interceptor"
	"sigs.k8s.io/yaml"

	wfContext "github.com/kubevela/workflow/pkg/context"
)

// A migration that marks it ran by setting its own name in ConfigMap vela-system/touched.
func touch(kind, phase string, extra string) string {
	return "kind: " + kind + "\nphase: " + phase + "\ndescription: touches\n" + extra + `template: |
  import "vela/kube"
  parameter: {}
  mark: kube.#Patch & {$params: {
  	value: {apiVersion: "v1", kind: "ConfigMap", metadata: {name: "touched", namespace: "vela-system"}}
  	patch: data: "\(context.stepName)": "\(context.from)>\(context.to)"
  }}
`
}

const refuseOn2 = `kind: guard
description: refuses 2.x
template: |
  import "vela/builtin"
  parameter: {}
  if context.to == "2.0.8" {
  	stop: builtin.#Fail & {$params: message: "\(context.addon) \(context.from) can't go to \(context.to)"}
  }
`

const detect1_20 = `kind: detect
description: the version the Deployment runs
template: |
  parameter: {}
  version: "v1.20.15"
`

const broken = `kind: migration
description: patches a ConfigMap that isn't there
template: |
  import "vela/kube"
  parameter: {}
  p: kube.#Patch & {$params: {
  	value: {apiVersion: "v1", kind: "ConfigMap", metadata: {name: "nope", namespace: "vela-system"}}
  	patch: data: x: "y"
  }}
`

// A migration that names the release in the record, as a takeover does.
const takeover = `kind: migration
description: takes over the old release
template: |
  import "vela/kube"
  parameter: {}
  p: kube.#Patch & {$params: {
  	value: {apiVersion: "v1", kind: "ConfigMap", metadata: {name: "crossplane-migrate", namespace: "vela-system"}}
  	patch: data: release: "vela-system-crossplane"
  }}
`

func setup(t *testing.T, data map[string]string, record map[string]string) client.Client {
	t.Helper()
	cli := fakeClient(
		migrations("crossplane-migrations", "crossplane", Format, data),
		&corev1.ConfigMap{ObjectMeta: metav1.ObjectMeta{Name: "crossplane-migrate", Namespace: "vela-system"}, Data: record},
		&corev1.ConfigMap{ObjectMeta: metav1.ObjectMeta{Name: "touched", Namespace: "vela-system"}},
	)
	// Each test sets the singleton itself: reading it first would build a client from the kubeconfig.
	singleton.KubeClient.Set(cli)
	return cli
}

func options(phase Phase, target string) Options {
	return Options{Namespace: "vela-system", Addon: "crossplane", Phase: phase, Target: target, Params: Params{Enabled: true}, Timeout: 20 * time.Second, Out: &bytes.Buffer{}}
}

func cm(t *testing.T, cli client.Client, name string) map[string]string {
	t.Helper()
	got := &corev1.ConfigMap{}
	require.NoError(t, cli.Get(context.Background(), client.ObjectKey{Namespace: "vela-system", Name: name}, got))
	return got.Data
}

func record(t *testing.T, cli client.Client) Record {
	t.Helper()
	r, err := ReadRecord(context.Background(), cli, "vela-system", "crossplane-migrate")
	require.NoError(t, err)
	return r
}

func TestRun(t *testing.T) {
	ctx := context.Background()

	t.Run("runs the plan in order, records each migration and the pending version", func(t *testing.T) {
		r := require.New(t)
		cli := setup(t, map[string]string{"a-move": touch("migration", "pre", ""), "b-move": touch("migration", "pre", "")},
			map[string]string{"chartVersion": "1.20.15", "release": "crossplane"})
		r.NoError(Run(ctx, cli, options(PhasePre, "2.0.8")))
		r.Equal(map[string]string{"a-move": "1.20.15>2.0.8", "b-move": "1.20.15>2.0.8"}, cm(t, cli, "touched"))
		rec := record(t, cli)
		r.Equal("1.20.15", rec.ChartVersion)
		r.Equal("2.0.8", rec.Pending)
		r.Equal("1.20.15", rec.PendingFrom)
		r.Equal([]string{"a-move", "b-move"}, keys(rec.Migrations))
		r.Equal("crossplane", cm(t, cli, "crossplane-migrate")["release"], "keys the runner doesn't own are kept")
	})

	t.Run("steps act through the client Run is given", func(t *testing.T) {
		r := require.New(t)
		cli := setup(t, map[string]string{"move": touch("migration", "pre", "")}, map[string]string{"chartVersion": "1.20.15"})
		singleton.KubeClient.Set(fakeClient())
		o := options(PhasePre, "2.0.8")
		o.Timeout = 3 * time.Second
		r.NoError(Run(ctx, cli, o))
		r.Equal(map[string]string{"move": "1.20.15>2.0.8"}, cm(t, cli, "touched"))
	})

	t.Run("a phase other than pre, post, guard or verify is refused before anything runs", func(t *testing.T) {
		r := require.New(t)
		cli := setup(t, map[string]string{"move": touch("migration", "pre", "")}, map[string]string{"chartVersion": "1.20.15"})
		r.EqualError(Run(ctx, cli, options("later", "2.0.8")), `phase "later": want pre, post, guard or verify`)
		r.Empty(cm(t, cli, "touched"))
		r.Empty(record(t, cli).Pending)
	})

	t.Run("with no Out, nothing is written", func(t *testing.T) {
		r := require.New(t)
		cli := setup(t, map[string]string{"move": touch("migration", "pre", "")}, map[string]string{"chartVersion": "1.20.15"})
		o := options(PhasePre, "2.0.8")
		o.Out = nil
		r.NoError(Run(ctx, cli, o))
		r.Equal(map[string]string{"move": "1.20.15>2.0.8"}, cm(t, cli, "touched"))
	})

	t.Run("with no Timeout, a step still gets its retries", func(t *testing.T) {
		r := require.New(t)
		late := strings.Replace(broken, "nope", "late", 1)
		cli, _ := appearsAfterFirstRead(setup(t, map[string]string{"late": late}, map[string]string{"chartVersion": "1.20.15"}), "late")
		o := options(PhasePre, "2.0.8")
		o.Timeout = 0
		r.NoError(Run(ctx, cli, o))
		r.Equal(map[string]string{"x": "y"}, cm(t, cli, "late"))
	})

	t.Run("the workflow context storage is as it was after the run", func(t *testing.T) {
		r := require.New(t)
		cli := setup(t, map[string]string{"detect": detect1_20, "move": touch("migration", "pre", "")}, nil)
		orig := wfContext.EnableInMemoryContext
		t.Cleanup(func() { wfContext.EnableInMemoryContext = orig })
		wfContext.EnableInMemoryContext = false
		r.NoError(Run(ctx, cli, options(PhasePre, "2.0.8")))
		r.False(wfContext.EnableInMemoryContext)
	})

	t.Run("a Run that returns while another is under way leaves the context in memory for it", func(t *testing.T) {
		r := require.New(t)
		orig := wfContext.EnableInMemoryContext
		t.Cleanup(func() { wfContext.EnableInMemoryContext = orig })
		wfContext.EnableInMemoryContext = false
		start := func() (release chan struct{}, done chan error) {
			entered, release, done := make(chan struct{}), make(chan struct{}), make(chan error, 1)
			cli := heldOnRecordRead(setup(t, map[string]string{}, nil), entered, release)
			go func() { done <- Run(ctx, cli, options(PhasePre, "2.0.8")) }()
			<-entered
			return release, done
		}
		releaseA, doneA := start()
		releaseB, doneB := start()
		close(releaseA)
		r.NoError(<-doneA)
		r.True(wfContext.EnableInMemoryContext, "the other Run is still under way")
		close(releaseB)
		r.NoError(<-doneB)
		r.False(wfContext.EnableInMemoryContext)
	})

	t.Run("each default the record lacks is written after the migrations, so one a migration wrote stays", func(t *testing.T) {
		r := require.New(t)
		cli := setup(t, map[string]string{"takeover": takeover}, map[string]string{"chartVersion": "1.20.15"})
		o := options(PhasePre, "2.0.8")
		o.Defaults = map[string]string{"release": "crossplane", "owner": "addon-crossplane"}
		r.NoError(Run(ctx, cli, o))
		data := cm(t, cli, "crossplane-migrate")
		r.Equal("vela-system-crossplane", data["release"])
		r.Equal("addon-crossplane", data["owner"])
	})

	t.Run("a default is written on a first install, with nothing planned", func(t *testing.T) {
		r := require.New(t)
		cli := setup(t, map[string]string{}, nil)
		o := options(PhasePre, "2.0.8")
		o.Defaults = map[string]string{"release": "crossplane"}
		r.NoError(Run(ctx, cli, o))
		r.Equal("crossplane", cm(t, cli, "crossplane-migrate")["release"])
	})

	t.Run("a refusal writes no defaults", func(t *testing.T) {
		r := require.New(t)
		cli := setup(t, map[string]string{"guard": refuseOn2}, map[string]string{"chartVersion": "1.20.15"})
		o := options(PhasePre, "2.0.8")
		o.Defaults = map[string]string{"release": "crossplane"}
		r.Error(Run(ctx, cli, o))
		r.NotContains(cm(t, cli, "crossplane-migrate"), "release")
	})

	t.Run("a default can't overwrite a key the runner owns", func(t *testing.T) {
		r := require.New(t)
		cli := setup(t, map[string]string{}, nil)
		o := options(PhasePre, "2.0.8")
		o.Defaults = map[string]string{"chartVersion": "9.9.9"}
		r.EqualError(Run(ctx, cli, o), "default chartVersion: the runner owns that record key")
	})

	t.Run("a range is resolved against the chart repository, and the version it resolves to is the target", func(t *testing.T) {
		r := require.New(t)
		cli := setup(t, map[string]string{"move": touch("migration", "pre", "")}, map[string]string{"chartVersion": "1.20.15"})
		o := options(PhasePre, "^2")
		o.Repo, o.Chart = repo(t), "crossplane"
		r.NoError(Run(ctx, cli, o))
		r.Equal(map[string]string{"move": "1.20.15>2.10.1"}, cm(t, cli, "touched"))
		r.Equal("2.10.1", record(t, cli).Pending)
		r.Contains(o.Out.(*bytes.Buffer).String(), "crossplane: ^2 resolves to 2.10.1")
	})

	t.Run("the post phase of a range takes the version pre resolved", func(t *testing.T) {
		r := require.New(t)
		cli := setup(t, map[string]string{}, map[string]string{"chartVersion": "1.20.15", "pending": "2.5.0", "pendingFrom": "1.20.15"})
		o := options(PhasePost, "^2")
		o.Repo, o.Chart = repo(t), "crossplane"
		r.NoError(Run(ctx, cli, o))
		r.Equal("2.5.0", record(t, cli).ChartVersion)
	})

	t.Run("a range with no repository to resolve it from is refused", func(t *testing.T) {
		cli := setup(t, map[string]string{}, nil)
		require.EqualError(t, Run(ctx, cli, options(PhasePre, "^2")), "version ^2 is a range: -repo and -chart name the chart to resolve it from")
	})

	t.Run("a parameter for an entry the addon doesn't have is refused before anything runs", func(t *testing.T) {
		r := require.New(t)
		cli := setup(t, map[string]string{"move": touch("migration", "pre", "")}, nil)
		o := options(PhasePre, "2.0.8")
		o.Params.Entries = map[string]bool{"mvoe": false}
		r.EqualError(Run(ctx, cli, o), "migration parameter mvoe: crossplane has no entry by that name; it has move")
		r.Empty(cm(t, cli, "touched"))
	})

	t.Run("a guard's refusal fails the run with its message, and nothing after it runs or is recorded", func(t *testing.T) {
		r := require.New(t)
		cli := setup(t, map[string]string{"guard": refuseOn2, "move": touch("migration", "pre", "")},
			map[string]string{"chartVersion": "1.20.15"})
		err := Run(ctx, cli, options(PhasePre, "2.0.8"))
		r.EqualError(err, "guard refused: crossplane 1.20.15 can't go to 2.0.8")
		r.Empty(cm(t, cli, "touched"))
		rec := record(t, cli)
		r.Empty(rec.Pending)
		r.Empty(rec.Migrations)
	})

	t.Run("the post phase starts from what pre recorded, then records the chart version", func(t *testing.T) {
		r := require.New(t)
		cli := setup(t, map[string]string{"cleanup": touch("migration", "post", "")},
			map[string]string{"chartVersion": "1.20.15", "pending": "2.0.8", "pendingFrom": "1.20.15"})
		r.NoError(Run(ctx, cli, options(PhasePost, "2.0.8")))
		r.Equal(map[string]string{"cleanup": "1.20.15>2.0.8"}, cm(t, cli, "touched"))
		rec := record(t, cli)
		r.Equal("2.0.8", rec.ChartVersion)
		r.Empty(rec.Pending)
		r.Empty(rec.PendingFrom)
	})

	t.Run("a post phase for a version other than the one pre ran for is refused, and the record kept", func(t *testing.T) {
		r := require.New(t)
		cli := setup(t, map[string]string{"cleanup": touch("migration", "post", "")},
			map[string]string{"chartVersion": "1.20.15", "pending": "2.0.8", "pendingFrom": "1.20.15"})
		r.EqualError(Run(ctx, cli, options(PhasePost, "2.0.9")), "the pre phase ran for 2.0.8, not 2.0.9: run pre for 2.0.9 first")
		r.Empty(cm(t, cli, "touched"))
		rec := record(t, cli)
		r.Equal("1.20.15", rec.ChartVersion)
		r.Equal("2.0.8", rec.Pending)
		r.Equal("1.20.15", rec.PendingFrom)
	})

	t.Run("a post phase that pre hasn't run for is refused, and the record kept", func(t *testing.T) {
		r := require.New(t)
		for _, data := range []map[string]string{nil, {"chartVersion": "1.20.15"}} {
			cli := setup(t, map[string]string{"cleanup": touch("migration", "post", "")}, data)
			r.EqualError(Run(ctx, cli, options(PhasePost, "2.0.8")), "the pre phase hasn't run for 2.0.8: run pre for 2.0.8 first")
			r.Empty(cm(t, cli, "touched"))
			rec := record(t, cli)
			r.Equal(data["chartVersion"], rec.ChartVersion)
			r.Empty(rec.Migrations)
		}
	})

	t.Run("a post phase run again once its upgrade is complete changes nothing", func(t *testing.T) {
		r := require.New(t)
		cli := setup(t, map[string]string{"cleanup": touch("migration", "post", "")}, map[string]string{"chartVersion": "1.20.15"})
		r.NoError(Run(ctx, cli, options(PhasePre, "2.0.8")))
		r.NoError(Run(ctx, cli, options(PhasePost, "2.0.8")))
		r.NoError(Run(ctx, cli, options(PhasePost, "2.0.8")))
		r.Equal(map[string]string{"cleanup": "1.20.15>2.0.8"}, cm(t, cli, "touched"))
		r.Equal("2.0.8", record(t, cli).ChartVersion)
	})

	t.Run("a record written by another run while this one ran is kept, and this run fails", func(t *testing.T) {
		for name, at := range map[string]string{"during the steps": "touched", "just before the write": "crossplane-migrate"} {
			t.Run(name, func(t *testing.T) {
				r := require.New(t)
				cli := writtenBeforePatch(setup(t, map[string]string{"move": touch("migration", "pre", "")}, map[string]string{"chartVersion": "1.20.15"}), at)
				err := Run(ctx, cli, options(PhasePre, "2.0.8"))
				r.ErrorContains(err, "the record, ConfigMap vela-system/crossplane-migrate")
				rec := record(t, cli)
				r.Equal([]string{"other"}, keys(rec.Migrations))
				r.Equal("2.0.9", rec.Pending)
			})
		}
	})

	t.Run("a detect entry supplies the running version", func(t *testing.T) {
		r := require.New(t)
		cli := setup(t, map[string]string{"detect": detect1_20, "from-1": touch("migration", "pre", "from: {major: 1}\n")}, nil)
		r.NoError(Run(ctx, cli, options(PhasePre, "2.0.8")))
		r.Equal(map[string]string{"from-1": "v1.20.15>2.0.8"}, cm(t, cli, "touched"))
	})

	t.Run("a migration already recorded is skipped", func(t *testing.T) {
		r := require.New(t)
		ran, err := yaml.Marshal(map[string]Ran{"a-move": {At: "2026-11-29T10:00:00Z", From: "1.19.0", To: "1.20.15"}})
		r.NoError(err)
		cli := setup(t, map[string]string{"a-move": touch("migration", "pre", ""), "b-move": touch("migration", "pre", "")},
			map[string]string{"chartVersion": "1.20.15", "migrations": string(ran)})
		r.NoError(Run(ctx, cli, options(PhasePre, "2.0.8")))
		r.Equal(map[string]string{"b-move": "1.20.15>2.0.8"}, cm(t, cli, "touched"))
		r.Equal("1.19.0", record(t, cli).Migrations["a-move"].From, "the earlier run is kept as it was")
	})

	t.Run("replaces records the replaced migration as run too", func(t *testing.T) {
		r := require.New(t)
		cli := setup(t, map[string]string{"ours": touch("migration", "pre", "")}, map[string]string{"chartVersion": "1.20.15"})
		r.NoError(cli.Create(ctx, migrations("team-a", "crossplane", Format, map[string]string{"theirs": touch("migration", "pre", "replaces: ours\n")})))
		o := options(PhasePre, "2.0.8")
		o.Params.Attach = []string{"team-a"}
		r.NoError(Run(ctx, cli, o))
		r.Equal(map[string]string{"theirs": "1.20.15>2.0.8"}, cm(t, cli, "touched"))
		r.Equal([]string{"ours", "theirs"}, keys(record(t, cli).Migrations))
	})

	t.Run("every step sees which entries are planned", func(t *testing.T) {
		r := require.New(t)
		needsMove := `kind: guard
description: refuses unless move runs
template: |
  import (
  	"list"
  	"vela/builtin"
  )
  parameter: {}
  if !list.Contains(context.planned, "move") {
  	stop: builtin.#Fail & {$params: message: "move is off"}
  }
`
		entries := map[string]string{"guard": needsMove, "move": touch("migration", "pre", "")}
		r.NoError(Run(ctx, setup(t, entries, nil), options(PhasePre, "2.0.8")))
		o := options(PhasePre, "2.0.8")
		o.Params.Enabled = false
		r.EqualError(Run(ctx, setup(t, entries, nil), o), "guard refused: move is off")
	})

	t.Run("a step that errors is retried after the backoff, and carries on once it can", func(t *testing.T) {
		r := require.New(t)
		late := strings.Replace(broken, "nope", "late", 1)
		cli, misses := appearsAfterFirstRead(setup(t, map[string]string{"late": late}, map[string]string{"chartVersion": "1.20.15"}), "late")
		o := options(PhasePre, "2.0.8")
		o.Timeout = 10 * time.Second
		r.NoError(Run(ctx, cli, o))
		r.Equal(map[string]string{"x": "y"}, cm(t, cli, "late"))
		r.Equal(int32(1), misses.Load(), "the first attempt found nothing")
	})

	t.Run("a step that errors is retried until the timeout, then fails the run", func(t *testing.T) {
		r := require.New(t)
		cli := setup(t, map[string]string{"broken": broken}, map[string]string{"chartVersion": "1.20.15"})
		o := options(PhasePre, "2.0.8")
		o.Timeout = 3 * time.Second
		err := Run(ctx, cli, o)
		r.ErrorContains(err, "gave up after 3s")
		r.ErrorContains(err, "broken")
		r.Empty(record(t, cli).Pending)
	})
}

// appearsAfterFirstRead wraps cli so the first read of ConfigMap vela-system/<name> finds nothing and then creates
// it: the step reading it fails once, and its retry finds it. misses counts the reads that found nothing.
func appearsAfterFirstRead(cli client.Client, name string) (client.Client, *atomic.Int32) {
	misses := &atomic.Int32{}
	return interceptor.NewClient(cli.(client.WithWatch), interceptor.Funcs{
		Get: func(ctx context.Context, c client.WithWatch, key client.ObjectKey, obj client.Object, opts ...client.GetOption) error {
			err := c.Get(ctx, key, obj, opts...)
			if key.Name == name && kerrors.IsNotFound(err) && misses.Add(1) == 1 {
				if cerr := c.Create(ctx, &corev1.ConfigMap{ObjectMeta: metav1.ObjectMeta{Name: name, Namespace: key.Namespace}}); cerr != nil {
					return cerr
				}
			}
			return err
		},
	}), misses
}

// writtenBeforePatch wraps cli so the first patch of ConfigMap vela-system/<name> is preceded by another run's write
// to the record: a migration of its own and a pending 2.0.9.
func writtenBeforePatch(cli client.Client, name string) client.Client {
	var once sync.Once
	return interceptor.NewClient(cli.(client.WithWatch), interceptor.Funcs{
		Patch: func(ctx context.Context, c client.WithWatch, obj client.Object, patch client.Patch, opts ...client.PatchOption) error {
			var err error
			if obj.GetName() == name {
				once.Do(func() {
					rec := &corev1.ConfigMap{}
					if err = c.Get(ctx, client.ObjectKey{Namespace: "vela-system", Name: "crossplane-migrate"}, rec); err != nil {
						return
					}
					rec.Data["pending"], rec.Data["migrations"] = "2.0.9", "other: {at: x, to: 2.0.9}\n"
					err = c.Update(ctx, rec)
				})
			}
			if err != nil {
				return err
			}
			return c.Patch(ctx, obj, patch, opts...)
		},
	})
}

// heldOnRecordRead holds the first read of the record, saying so on entered, until release is closed.
func heldOnRecordRead(cli client.Client, entered, release chan struct{}) client.Client {
	var once sync.Once
	return interceptor.NewClient(cli.(client.WithWatch), interceptor.Funcs{
		Get: func(ctx context.Context, c client.WithWatch, key client.ObjectKey, obj client.Object, opts ...client.GetOption) error {
			if key.Name == "crossplane-migrate" {
				once.Do(func() {
					close(entered)
					<-release
				})
			}
			return c.Get(ctx, key, obj, opts...)
		},
	})
}

func keys[V any](m map[string]V) []string {
	out := make([]string, 0, len(m))
	for k := range m {
		out = append(out, k)
	}
	sort.Strings(out)
	return out
}

// A guard of the guard phase refusing while ConfigMap vela-system/taken exists.
const refuseTaken = `kind: guard
phase: guard
description: refuses while something takes the place
template: |
  import (
  	"vela/builtin"
  	"vela/kube"
  )
  parameter: {}
  r: kube.#Read & {$params: value: {apiVersion: "v1", kind: "ConfigMap", metadata: {name: "taken", namespace: "vela-system"}}}
  if r.$returns != _|_ if r.$returns.err == _|_ {
  	stop: builtin.#Fail & {$params: message: "\(context.addon): taken, in \(context.namespace)"}
  }
`

func TestGuardPhase(t *testing.T) {
	data := map[string]string{"taken": refuseTaken, "refuse-2": refuseOn2, "move": touch("migration", "pre", "")}
	guardOptions := func() Options {
		o := options(PhaseGuard, "")
		o.Context = map[string]interface{}{"namespace": "o11y-system"}
		return o
	}

	t.Run("runs its guards alone, with no record and no target, and writes nothing", func(t *testing.T) {
		r := require.New(t)
		cli := fakeClient(migrations("crossplane-migrations", "crossplane", Format, data),
			&corev1.ConfigMap{ObjectMeta: metav1.ObjectMeta{Name: "touched", Namespace: "vela-system"}})
		singleton.KubeClient.Set(cli)
		o := guardOptions()
		r.NoError(Run(context.Background(), cli, o))
		r.Equal("crossplane guard: taken\n", o.Out.(*bytes.Buffer).String())
		r.Empty(cm(t, cli, "touched"))
		err := cli.Get(context.Background(), client.ObjectKey{Namespace: "vela-system", Name: "crossplane-migrate"}, &corev1.ConfigMap{})
		r.True(kerrors.IsNotFound(err), "the guard phase wrote a record: %v", err)
	})

	t.Run("a guard's refusal fails it, with the guard's message", func(t *testing.T) {
		cli := fakeClient(migrations("crossplane-migrations", "crossplane", Format, data),
			&corev1.ConfigMap{ObjectMeta: metav1.ObjectMeta{Name: "taken", Namespace: "vela-system"}})
		singleton.KubeClient.Set(cli)
		require.EqualError(t, Run(context.Background(), cli, guardOptions()), "taken refused: crossplane: taken, in o11y-system")
	})

	t.Run("the pre phase leaves the guard phase's guards out", func(t *testing.T) {
		r := require.New(t)
		cli := setup(t, data, nil)
		r.NoError(cli.Create(context.Background(), &corev1.ConfigMap{ObjectMeta: metav1.ObjectMeta{Name: "taken", Namespace: "vela-system"}}))
		o := options(PhasePre, "1.20.15")
		r.NoError(Run(context.Background(), cli, o))
		r.Equal("crossplane pre: none to 1.20.15: refuse-2, move\n", o.Out.(*bytes.Buffer).String())
	})
}

// A guard of the verify phase refusing until ConfigMap vela-system/ready exists, as a check of what the deploy made.
const refuseUntilReady = `kind: guard
phase: verify
description: refuses until the deploy has made what it needs
template: |
  import (
  	"vela/builtin"
  	"vela/kube"
  )
  parameter: {}
  r: kube.#Read & {$params: value: {apiVersion: "v1", kind: "ConfigMap", metadata: {name: "ready", namespace: "vela-system"}}}
  if r.$returns != _|_ if r.$returns.err != _|_ {
  	stop: builtin.#Fail & {$params: message: "\(context.addon): not ready, in \(context.namespace)"}
  }
`

func TestVerifyPhase(t *testing.T) {
	data := map[string]string{"taken": refuseTaken, "ready": refuseUntilReady, "move": touch("migration", "pre", "")}
	verifyOptions := func() Options {
		o := options(PhaseVerify, "")
		o.Context = map[string]interface{}{"namespace": "kubevirt"}
		return o
	}

	t.Run("runs its guards alone, after the deploy, with no record and no target, and writes nothing", func(t *testing.T) {
		r := require.New(t)
		cli := fakeClient(migrations("crossplane-migrations", "crossplane", Format, data),
			&corev1.ConfigMap{ObjectMeta: metav1.ObjectMeta{Name: "ready", Namespace: "vela-system"}},
			&corev1.ConfigMap{ObjectMeta: metav1.ObjectMeta{Name: "touched", Namespace: "vela-system"}})
		singleton.KubeClient.Set(cli)
		o := verifyOptions()
		r.NoError(Run(context.Background(), cli, o))
		r.Equal("crossplane verify: ready\n", o.Out.(*bytes.Buffer).String())
		r.Empty(cm(t, cli, "touched"))
		err := cli.Get(context.Background(), client.ObjectKey{Namespace: "vela-system", Name: "crossplane-migrate"}, &corev1.ConfigMap{})
		r.True(kerrors.IsNotFound(err), "the verify phase wrote a record: %v", err)
	})

	t.Run("a verify guard's refusal fails it, with the guard's message", func(t *testing.T) {
		cli := fakeClient(migrations("crossplane-migrations", "crossplane", Format, data))
		singleton.KubeClient.Set(cli)
		require.EqualError(t, Run(context.Background(), cli, verifyOptions()), "ready refused: crossplane: not ready, in kubevirt")
	})

	t.Run("the guard phase leaves the verify phase's guards out, and the verify phase the guard phase's", func(t *testing.T) {
		r := require.New(t)
		cli := fakeClient(migrations("crossplane-migrations", "crossplane", Format, data),
			&corev1.ConfigMap{ObjectMeta: metav1.ObjectMeta{Name: "taken", Namespace: "vela-system"}},
			&corev1.ConfigMap{ObjectMeta: metav1.ObjectMeta{Name: "ready", Namespace: "vela-system"}})
		singleton.KubeClient.Set(cli)
		o := options(PhaseGuard, "")
		o.Context = map[string]interface{}{"namespace": "kubevirt"}
		r.EqualError(Run(context.Background(), cli, o), "taken refused: crossplane: taken, in kubevirt")
		r.Equal("crossplane guard: taken\n", o.Out.(*bytes.Buffer).String())
		v := verifyOptions()
		r.NoError(Run(context.Background(), cli, v))
		r.Equal("crossplane verify: ready\n", v.Out.(*bytes.Buffer).String())
	})

	t.Run("the pre phase leaves the verify phase's guards out", func(t *testing.T) {
		r := require.New(t)
		cli := setup(t, data, nil)
		o := options(PhasePre, "1.20.15")
		r.NoError(Run(context.Background(), cli, o))
		r.Equal("crossplane pre: none to 1.20.15: move\n", o.Out.(*bytes.Buffer).String())
	})
}
