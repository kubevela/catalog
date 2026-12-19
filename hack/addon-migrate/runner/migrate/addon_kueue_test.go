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
	"testing"
	"time"

	"github.com/kubevela/pkg/util/singleton"
	"github.com/stretchr/testify/require"
	appsv1 "k8s.io/api/apps/v1"
	corev1 "k8s.io/api/core/v1"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/apis/meta/v1/unstructured"
	"sigs.k8s.io/controller-runtime/pkg/client"
)

var kueueCRDs = []interface{}{"clusterqueues.kueue.x-k8s.io", "workloads.kueue.x-k8s.io"}

// runKueue runs one of the kueue addon's checks as its Job runs it, against a cluster holding objs.
func runKueue(t *testing.T, phase Phase, ctx map[string]interface{}, objs ...client.Object) (string, error) {
	t.Helper()
	cli := kueueClusterScoped{fakeClient(append([]client.Object{migrations(OwnName("kueue"), "kueue", Format, addonEntries(t, "kueue"))}, objs...)...)}
	singleton.KubeClient.Set(cli)
	out := &bytes.Buffer{}
	c := map[string]interface{}{"namespace": "kueue-system", "installWith": "vela", "release": "kueue", "minor": "21", "crds": kueueCRDs, "multiKueue": false}
	for k, v := range ctx {
		c[k] = v
	}
	err := Run(context.Background(), cli, Options{
		Namespace: "vela-system", Addon: "kueue", Phase: phase, Context: c,
		Timeout: 5 * time.Second, Out: out,
	})
	return out.String(), err
}

// kueueClusterScoped reads cluster-scoped kinds as the API server does, ignoring the namespace kube.#Read always sends.
type kueueClusterScoped struct{ client.Client }

func (c kueueClusterScoped) Get(ctx context.Context, key client.ObjectKey, obj client.Object, opts ...client.GetOption) error {
	switch obj.GetObjectKind().GroupVersionKind().Kind {
	case "CustomResourceDefinition", "APIService":
		key.Namespace = ""
	}
	return c.Client.Get(ctx, key, obj, opts...)
}

var kueueRelease = map[string]string{"meta.helm.sh/release-name": "kueue"}

func kueueController(namespace, name, image string, labels, annotations map[string]string) *appsv1.Deployment {
	l := map[string]string{"control-plane": "controller-manager"}
	for k, v := range labels {
		l[k] = v
	}
	return &appsv1.Deployment{
		ObjectMeta: metav1.ObjectMeta{Name: name, Namespace: namespace, Labels: l, Annotations: annotations},
		Spec: appsv1.DeploymentSpec{Template: corev1.PodTemplateSpec{Spec: corev1.PodSpec{
			Containers: []corev1.Container{{Name: "manager", Image: image}},
		}}},
	}
}

const kueueImage = "registry.k8s.io/kueue/kueue:v0.21.2"

// TestKueueExistingInstall runs the existing-install guard, ahead of every install.
func TestKueueExistingInstall(t *testing.T) {
	t.Run("a cluster with no Kueue installs", func(t *testing.T) {
		out, err := runKueue(t, PhaseGuard, nil)
		require.NoError(t, err)
		require.Contains(t, out, "existing-install")
	})

	t.Run("the addon's own controller is no obstacle, under any release", func(t *testing.T) {
		ours := map[string]string{"app.oam.dev/name": "addon-kueue"}
		_, err := runKueue(t, PhaseGuard, nil, kueueController("kueue-system", "kueue-controller-manager", kueueImage, ours, kueueRelease))
		require.NoError(t, err)
		_, err = runKueue(t, PhaseGuard, nil, kueueController("kueue-system", "kueue-controller-manager", kueueImage, ours, nil))
		require.NoError(t, err)
	})

	t.Run("a plain helm install of the kueue release in the addon's namespace is taken over", func(t *testing.T) {
		_, err := runKueue(t, PhaseGuard, nil, kueueController("kueue-system", "kueue-controller-manager", kueueImage, nil, kueueRelease))
		require.NoError(t, err)
	})

	t.Run("the release named by releaseName is taken over", func(t *testing.T) {
		_, err := runKueue(t, PhaseGuard, map[string]interface{}{"release": "batch"},
			kueueController("kueue-system", "kueue-controller-manager", kueueImage, nil, map[string]string{"meta.helm.sh/release-name": "batch"}))
		require.NoError(t, err)
	})

	t.Run("refuses a controller from Kueue's manifests, naming it and the ways out", func(t *testing.T) {
		_, err := runKueue(t, PhaseGuard, nil, kueueController("kueue-system", "kueue-controller-manager", kueueImage, nil, nil))
		require.EqualError(t, err, "existing-install refused: this cluster already runs a Kueue controller that the kueue addon can't take over: "+
			"Deployment kueue-system/kueue-controller-manager (no Helm release). Nothing was changed. "+
			"Enable the addon with chartInstall=false to use it with the crate's definitions, or remove it first")
	})

	t.Run("refuses another release's controller, saying which", func(t *testing.T) {
		_, err := runKueue(t, PhaseGuard, nil, kueueController("kueue-system", "kueue-controller-manager", kueueImage, nil, map[string]string{"meta.helm.sh/release-name": "queues"}))
		require.ErrorContains(t, err, "Deployment kueue-system/kueue-controller-manager (Helm release queues).")
	})

	t.Run("refuses the kueue release in another namespace", func(t *testing.T) {
		_, err := runKueue(t, PhaseGuard, nil, kueueController("batch", "kueue-controller-manager", kueueImage, nil, kueueRelease))
		require.ErrorContains(t, err, "Deployment batch/kueue-controller-manager (Helm release kueue).")
	})

	t.Run("knows a renamed controller by its image", func(t *testing.T) {
		_, err := runKueue(t, PhaseGuard, nil, kueueController("batch", "queue-manager", "mirror.example.com/kueue/kueue@sha256:abc", nil, nil))
		require.ErrorContains(t, err, "Deployment batch/queue-manager (no Helm release).")
	})

	t.Run("looks only at Kueue's controller", func(t *testing.T) {
		_, err := runKueue(t, PhaseGuard, nil, kueueController("other", "other-controller-manager", "example.com/operator:v1", nil, nil))
		require.NoError(t, err)
	})

	t.Run("a controller whose image merely mentions kueue is not Kueue", func(t *testing.T) {
		_, err := runKueue(t, PhaseGuard, nil, kueueController("monitoring", "queue-exporter-controller-manager", "example.com/kueue-exporter:v1", nil, nil))
		require.NoError(t, err)
	})
}

func kueueCRD(name string, conditions []interface{}, stored ...interface{}) *unstructured.Unstructured {
	u := &unstructured.Unstructured{}
	u.SetAPIVersion("apiextensions.k8s.io/v1")
	u.SetKind("CustomResourceDefinition")
	u.SetName(name)
	if conditions != nil {
		_ = unstructured.SetNestedSlice(u.Object, conditions, "status", "conditions")
	}
	if len(stored) > 0 {
		_ = unstructured.SetNestedSlice(u.Object, stored, "status", "storedVersions")
	}
	return u
}

var kueueEstablished = []interface{}{map[string]interface{}{"type": "Established", "status": "True"}}

// TestKueueStoredVersions runs the stored-versions guard, ahead of every install.
func TestKueueStoredVersions(t *testing.T) {
	t.Run("a cluster without Kueue's CRDs installs", func(t *testing.T) {
		_, err := runKueue(t, PhaseGuard, nil)
		require.NoError(t, err)
	})

	t.Run("CRDs storing v1beta2 alone pass", func(t *testing.T) {
		_, err := runKueue(t, PhaseGuard, nil, kueueCRD("clusterqueues.kueue.x-k8s.io", nil, "v1beta2"), kueueCRD("workloads.kueue.x-k8s.io", nil, "v1beta2"))
		require.NoError(t, err)
	})

	t.Run("refuses 0.21 over CRDs still storing v1beta1, naming them and the migration", func(t *testing.T) {
		_, err := runKueue(t, PhaseGuard, nil, kueueCRD("clusterqueues.kueue.x-k8s.io", nil, "v1beta2"), kueueCRD("workloads.kueue.x-k8s.io", nil, "v1beta1", "v1beta2"))
		require.EqualError(t, err, "stored-versions refused: Kueue's CRDs on this cluster still list v1beta1 as stored (workloads.kueue.x-k8s.io), which Kueue 0.21 refuses. "+
			"Nothing was changed. Run Kueue's hack/migrate-to-v1beta2.sh and drop v1beta1 from each CRD's status.storedVersions, or enable with version=0.20.11 first")
	})

	t.Run("0.20 keeps v1beta1 in its CRDs, so passes", func(t *testing.T) {
		_, err := runKueue(t, PhaseGuard, map[string]interface{}{"minor": "20"}, kueueCRD("workloads.kueue.x-k8s.io", nil, "v1beta1", "v1beta2"))
		require.NoError(t, err)
	})
}

func kueueReadyController(available bool) *appsv1.Deployment {
	d := kueueController("kueue-system", "kueue-controller-manager", kueueImage, nil, nil)
	s := corev1.ConditionFalse
	if available {
		s = corev1.ConditionTrue
	}
	d.Status.Conditions = []appsv1.DeploymentCondition{{Type: appsv1.DeploymentAvailable, Status: s}}
	return d
}

func kueueAPIService(available bool) *unstructured.Unstructured {
	u := &unstructured.Unstructured{}
	u.SetAPIVersion("apiregistration.k8s.io/v1")
	u.SetKind("APIService")
	u.SetName("v1beta2.visibility.kueue.x-k8s.io")
	s := "False"
	if available {
		s = "True"
	}
	_ = unstructured.SetNestedSlice(u.Object, []interface{}{map[string]interface{}{"type": "Available", "status": s}}, "status", "conditions")
	return u
}

func kueueWebhook(ready bool) *corev1.Endpoints {
	e := &corev1.Endpoints{ObjectMeta: metav1.ObjectMeta{Name: "kueue-webhook-service", Namespace: "kueue-system"}}
	if ready {
		e.Subsets = []corev1.EndpointSubset{{Addresses: []corev1.EndpointAddress{{IP: "10.42.0.9"}}}}
	} else {
		e.Subsets = []corev1.EndpointSubset{{NotReadyAddresses: []corev1.EndpointAddress{{IP: "10.42.0.9"}}}}
	}
	return e
}

func kueueReadyCluster(controller, crds, visibility, webhook bool) []client.Object {
	objs := []client.Object{kueueReadyController(controller), kueueAPIService(visibility), kueueWebhook(webhook)}
	for _, n := range kueueCRDs {
		var c []interface{}
		if crds {
			c = kueueEstablished
		}
		objs = append(objs, kueueCRD(n.(string), c, "v1beta2"))
	}
	return objs
}

// TestKueueReady runs the kueue-ready verify, after every deploy.
func TestKueueReady(t *testing.T) {
	t.Run("passes once the controller, the CRDs, the visibility API and the webhook are ready", func(t *testing.T) {
		_, err := runKueue(t, PhaseVerify, nil, kueueReadyCluster(true, true, true, true)...)
		require.NoError(t, err)
	})

	t.Run("waits for a controller not yet there", func(t *testing.T) {
		_, err := runKueue(t, PhaseVerify, nil)
		require.ErrorContains(t, err, "Kueue isn't ready: the controller Deployment kueue-system/kueue-controller-manager isn't there yet")
	})

	t.Run("waits for the controller to be available", func(t *testing.T) {
		_, err := runKueue(t, PhaseVerify, nil, kueueReadyCluster(false, true, true, true)...)
		require.ErrorContains(t, err, "Kueue isn't ready: the controller isn't available yet: kubectl -n kueue-system describe deployment kueue-controller-manager; waiting for it")
	})

	t.Run("waits for the CRDs", func(t *testing.T) {
		_, err := runKueue(t, PhaseVerify, nil, kueueReadyCluster(true, false, true, true)...)
		require.ErrorContains(t, err, "Kueue isn't ready: CRD clusterqueues.kueue.x-k8s.io isn't established yet")
	})

	t.Run("waits for the visibility API", func(t *testing.T) {
		_, err := runKueue(t, PhaseVerify, nil, kueueReadyCluster(true, true, false, true)...)
		require.ErrorContains(t, err, "Kueue isn't ready: the visibility API v1beta2.visibility.kueue.x-k8s.io isn't available yet")
	})

	t.Run("waits for a ready webhook endpoint", func(t *testing.T) {
		_, err := runKueue(t, PhaseVerify, nil, kueueReadyCluster(true, true, true, false)...)
		require.ErrorContains(t, err, "Kueue isn't ready: the webhook Service kueue-system/kueue-webhook-service has no ready endpoint yet")
	})
}

func kueueClusterProfileCRD(served ...string) *unstructured.Unstructured {
	u := kueueCRD("clusterprofiles.multicluster.x-k8s.io", kueueEstablished)
	var vs []interface{}
	for _, v := range []string{"v1alpha1", "v1alpha2"} {
		on := false
		for _, s := range served {
			on = on || s == v
		}
		vs = append(vs, map[string]interface{}{"name": v, "served": on, "storage": v == "v1alpha1"})
	}
	_ = unstructured.SetNestedSlice(u.Object, vs, "spec", "versions")
	return u
}

// TestKueueClusterProfiles runs the cluster-profiles guard, ahead of every install.
func TestKueueClusterProfiles(t *testing.T) {
	mk := map[string]interface{}{"multiKueue": true}
	const why = "cluster-profiles refused: multiKueue needs the ClusterProfile CRD clusterprofiles.multicluster.x-k8s.io serving v1alpha2 " +
		"(cluster-inventory-api v0.2.0 or later) before Kueue starts, as Kueue looks for it only then, and "
	const out = ". Nothing was changed. Install it from your cluster inventory, or kubectl apply cluster-inventory-api's " +
		"config/crd/bases/multicluster.x-k8s.io_clusterprofiles.yaml, then enable again"

	t.Run("without MultiKueue the CRD isn't needed", func(t *testing.T) {
		_, err := runKueue(t, PhaseGuard, nil)
		require.NoError(t, err)
	})

	t.Run("refuses MultiKueue with no ClusterProfile CRD", func(t *testing.T) {
		_, err := runKueue(t, PhaseGuard, mk)
		require.EqualError(t, err, why+"it isn't installed"+out)
	})

	t.Run("refuses a CRD older than v0.2.0, which doesn't serve v1alpha2", func(t *testing.T) {
		_, err := runKueue(t, PhaseGuard, mk, kueueClusterProfileCRD("v1alpha1"))
		require.EqualError(t, err, why+"it serves v1alpha1 only"+out)
	})

	t.Run("passes once the CRD serves v1alpha2", func(t *testing.T) {
		_, err := runKueue(t, PhaseGuard, mk, kueueClusterProfileCRD("v1alpha1", "v1alpha2"))
		require.NoError(t, err)
	})
}
