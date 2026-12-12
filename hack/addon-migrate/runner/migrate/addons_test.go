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
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"cuelang.org/go/cue"
	"cuelang.org/go/cue/cuecontext"
	"github.com/kubevela/pkg/util/singleton"
	"github.com/stretchr/testify/require"
	corev1 "k8s.io/api/core/v1"
	"k8s.io/apimachinery/pkg/api/meta"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/apis/meta/v1/unstructured"
	"k8s.io/apimachinery/pkg/runtime"
	"k8s.io/apimachinery/pkg/runtime/schema"
	clientgoscheme "k8s.io/client-go/kubernetes/scheme"
	"sigs.k8s.io/controller-runtime/pkg/client"
	"sigs.k8s.io/controller-runtime/pkg/client/fake"
	"sigs.k8s.io/controller-runtime/pkg/client/interceptor"
)

// catalogRoot is the catalog checkout these tests run in.
var catalogRoot = filepath.Join("..", "..", "..", "..")

// addonMigrationsDir finds an addon's migrations under root: addons/<addon>/migrations, or
// experimental/addons/<addon>/migrations for an addon not yet verified.
func addonMigrationsDir(root, addon string) (string, error) {
	for _, d := range []string{filepath.Join(root, "addons", addon, "migrations"), filepath.Join(root, "experimental", "addons", addon, "migrations")} {
		if info, err := os.Stat(d); err == nil && info.IsDir() {
			return d, nil
		}
	}
	return "", fmt.Errorf("no migrations for addon %s in addons/ or experimental/addons/", addon)
}

// addonEntries reads an addon's migrations as hack/addon-migrate/sync.sh writes them into the ConfigMap's data.
func addonEntries(t *testing.T, addon string) map[string]string {
	t.Helper()
	dir, err := addonMigrationsDir(catalogRoot, addon)
	require.NoError(t, err)
	files, err := os.ReadDir(dir)
	require.NoError(t, err)
	names := map[string]bool{}
	for _, f := range files {
		names[strings.TrimSuffix(strings.TrimSuffix(f.Name(), ".yaml"), ".cue")] = true
	}
	data := map[string]string{}
	for n := range names {
		meta, err := os.ReadFile(filepath.Join(dir, n+".yaml"))
		require.NoError(t, err)
		tpl, err := os.ReadFile(filepath.Join(dir, n+".cue"))
		require.NoError(t, err)
		lines := strings.Split(strings.TrimRight(string(tpl), "\n"), "\n")
		for i, l := range lines {
			if l != "" {
				lines[i] = "  " + l
			}
		}
		data[n] = strings.TrimRight(string(meta), "\n") + "\ntemplate: |\n" + strings.Join(lines, "\n") + "\n"
	}
	return data
}

const fluxGroup = "helm.toolkit.fluxcd.io"

// fluxServing is a cluster whose Flux serves HelmRelease at one version only, as fluxcd 3.x serves v2beta1 and
// fluxcd 4.0 serves v2: a read at any other version fails as the API server fails it. It has a scheme of its own, as
// the fake client registers the kinds it stores in its scheme, and in client-go's a HelmRelease would be an
// Unstructured that the kube provider's strategic merge can't patch.
func fluxServing(version string, objs ...client.Object) client.Client {
	s := runtime.NewScheme()
	_ = clientgoscheme.AddToScheme(s)
	return interceptor.NewClient(fake.NewClientBuilder().WithScheme(s).WithObjects(objs...).Build(), interceptor.Funcs{
		Get: func(ctx context.Context, c client.WithWatch, key client.ObjectKey, obj client.Object, opts ...client.GetOption) error {
			if gvk := obj.GetObjectKind().GroupVersionKind(); gvk.Group == fluxGroup && gvk.Version != version {
				return &meta.NoKindMatchError{GroupKind: gvk.GroupKind(), SearchedVersions: []string{gvk.Version}}
			}
			return c.Get(ctx, key, obj, opts...)
		},
	})
}

// helmRelease is an earlier addon's HelmRelease, as Flux serves it at version.
func helmRelease(version, namespace, name, targetNamespace, chartVersion string) *unstructured.Unstructured {
	hr := &unstructured.Unstructured{Object: map[string]interface{}{
		"spec": map[string]interface{}{"chart": map[string]interface{}{"spec": map[string]interface{}{"version": chartVersion}}},
	}}
	if targetNamespace != "" {
		_ = unstructured.SetNestedField(hr.Object, targetNamespace, "spec", "targetNamespace")
	}
	hr.SetGroupVersionKind(schema.GroupVersionKind{Group: fluxGroup, Version: version, Kind: "HelmRelease"})
	hr.SetNamespace(namespace)
	hr.SetName(name)
	return hr
}

func suspended(t *testing.T, cli client.Client, version, namespace, name string) bool {
	t.Helper()
	hr := helmRelease(version, namespace, name, "", "")
	require.NoError(t, cli.Get(context.Background(), client.ObjectKeyFromObject(hr), hr))
	s, _, _ := unstructured.NestedBool(hr.Object, "spec", "suspend")
	return s
}

// addonUpgrade is an addon's upgrade from the version its HelmRelease installed, run as the addon's pre Job runs it.
type addonUpgrade struct {
	addon, namespace, hrNamespace, hrName, targetNamespace, chartVersion, target, release string
}

func (tk addonUpgrade) run(t *testing.T, fluxVersion string, enabled bool) (client.Client, string, error) {
	t.Helper()
	cli := fluxServing(fluxVersion,
		migrations(OwnName(tk.addon), tk.addon, Format, addonEntries(t, tk.addon)),
		&corev1.ConfigMap{ObjectMeta: metav1.ObjectMeta{Name: RecordName(tk.addon), Namespace: "vela-system"}},
		helmRelease(fluxVersion, tk.hrNamespace, tk.hrName, tk.targetNamespace, tk.chartVersion),
	)
	singleton.KubeClient.Set(cli)
	out := &bytes.Buffer{}
	err := Run(context.Background(), cli, Options{
		Namespace: "vela-system", Addon: tk.addon, Phase: PhasePre, Target: tk.target, Params: Params{Enabled: enabled},
		Context: map[string]interface{}{
			"namespace":   tk.namespace,
			"installWith": "vela",
			"record":      map[string]interface{}{"name": RecordName(tk.addon), "namespace": "vela-system"},
		},
		Timeout: 20 * time.Second, Out: out,
	})
	return cli, out.String(), err
}

func TestAddonTakeovers(t *testing.T) {
	addons := []addonUpgrade{
		{addon: "cert-manager", namespace: "cert-manager", hrNamespace: "cert-manager", hrName: "cert-manager",
			targetNamespace: "cert-manager", chartVersion: "v1.9.1", target: "1.19.2", release: "cert-manager-cert-manager"},
		// The 0.0.1 addon set no targetNamespace, so Flux named the release after the HelmRelease.
		{addon: "crossplane", namespace: "vela-system", hrNamespace: "vela-system", hrName: "crossplane",
			chartVersion: "1.20.0", target: "2.0.8", release: "crossplane"},
	}
	// fluxcd 3.x served HelmRelease as v2beta1 only; fluxcd 4.0 serves v2 only.
	for _, flux := range []string{"v2beta1", "v2"} {
		for _, tk := range addons {
			t.Run(tk.addon+" takes over the release a HelmRelease "+flux+" holds", func(t *testing.T) {
				r := require.New(t)
				cli, out, err := tk.run(t, flux, true)
				r.NoError(err)
				r.Contains(out, tk.chartVersion+" to "+tk.target, "the detect reads the version the HelmRelease installed")
				r.True(suspended(t, cli, flux, tk.hrNamespace, tk.hrName), "the HelmRelease is suspended")
				r.Equal(tk.release, cm(t, cli, RecordName(tk.addon))["release"], "the record names the release the chart upgrades")
			})

			t.Run(tk.addon+" refuses while a HelmRelease "+flux+" holds the release and nothing takes it over", func(t *testing.T) {
				r := require.New(t)
				cli, _, err := tk.run(t, flux, false)
				r.ErrorContains(err, "still manages this release")
				r.False(suspended(t, cli, flux, tk.hrNamespace, tk.hrName))
			})
		}
	}
}

// TestAddonMigrationSwitches reads the migration parameter hack/addon-migrate/sync.sh wrote into each addon's
// parameter.cue: each migration is a switch, on unless set false, and the runner reads it as the addon's Jobs pass it.
func TestAddonMigrationSwitches(t *testing.T) {
	root := filepath.Join("..", "..", "..", "..")
	var dirs []string
	for _, pattern := range []string{"addons/*/migrations", "experimental/addons/*/migrations", "hack/addon-test/testdata/*/migrations"} {
		m, err := filepath.Glob(filepath.Join(root, pattern))
		require.NoError(t, err)
		dirs = append(dirs, m...)
	}
	require.NotEmpty(t, dirs)
	for _, dir := range dirs {
		addon := filepath.Dir(dir)
		t.Run(addon, func(t *testing.T) {
			r := require.New(t)
			names := migrationNames(t, dir)
			param := cuecontext.New().CompileString("parameter: {\n" + migrationBlock(t, addon) + "\n}")
			r.NoError(param.Err())
			for _, n := range names {
				path := cue.MakePath(cue.Str("parameter"), cue.Str("migration"), cue.Str(n))
				on, _ := param.LookupPath(path).Default()
				b, err := on.Bool()
				r.NoError(err, "migration.%s is a switch", n)
				r.True(b, "migration.%s is on by default", n)

				off := param.FillPath(path, false)
				r.NoError(off.Validate(), "migration.%s=false", n)
				j, err := off.LookupPath(cue.ParsePath("parameter.migration")).MarshalJSON()
				r.NoError(err)
				p := Params{}
				r.NoError(json.Unmarshal(j, &p))
				r.False(enabled(p, n), "migration.%s=false switches it off", n)
			}
		})
	}
}

// migrationNames are the entries of kind migration in an addon's migrations/.
func migrationNames(t *testing.T, dir string) []string {
	t.Helper()
	files, err := filepath.Glob(filepath.Join(dir, "*.yaml"))
	require.NoError(t, err)
	var names []string
	for _, f := range files {
		b, err := os.ReadFile(f)
		require.NoError(t, err)
		for _, l := range strings.Split(string(b), "\n") {
			if strings.TrimSpace(l) == "kind: migration" {
				names = append(names, strings.TrimSuffix(filepath.Base(f), ".yaml"))
			}
		}
	}
	return names
}

// migrationBlock is what sync.sh generated between the markers in an addon's parameter.cue.
func migrationBlock(t *testing.T, addon string) string {
	t.Helper()
	b, err := os.ReadFile(filepath.Join(addon, "parameter.cue"))
	require.NoError(t, err)
	s := string(b)
	begin := strings.Index(s, "// --- migrations: generated by hack/addon-migrate/sync.sh")
	end := strings.Index(s, "// --- end migrations ---")
	require.True(t, begin >= 0 && end > begin, "%s/parameter.cue has the migrations markers", addon)
	return s[begin:end]
}

func TestAddonMigrationsDir(t *testing.T) {
	root := t.TempDir()
	for _, d := range []string{"addons/verified/migrations", "experimental/addons/trial/migrations", "experimental/addons/verified/migrations"} {
		require.NoError(t, os.MkdirAll(filepath.Join(root, d), 0o755))
	}
	dir, err := addonMigrationsDir(root, "verified")
	require.NoError(t, err)
	require.Equal(t, filepath.Join(root, "addons", "verified", "migrations"), dir, "a verified addon's own, before an experimental one of its name")
	dir, err = addonMigrationsDir(root, "trial")
	require.NoError(t, err)
	require.Equal(t, filepath.Join(root, "experimental", "addons", "trial", "migrations"), dir)
	_, err = addonMigrationsDir(root, "missing")
	require.ErrorContains(t, err, "no migrations for addon missing in addons/ or experimental/addons/")
}
