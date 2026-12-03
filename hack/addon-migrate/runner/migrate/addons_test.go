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
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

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

// addonEntries reads addons/<addon>/migrations as hack/addon-migrate/sync.sh writes it into the ConfigMap's data.
func addonEntries(t *testing.T, addon string) map[string]string {
	t.Helper()
	dir := filepath.Join("..", "..", "..", "..", "addons", addon, "migrations")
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
