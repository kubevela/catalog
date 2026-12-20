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
	"fmt"
	"os"
	"path/filepath"
	"testing"

	"cuelang.org/go/cue"
	"cuelang.org/go/cue/cuecontext"
	"github.com/google/cel-go/cel"
	"github.com/stretchr/testify/require"
	"k8s.io/apimachinery/pkg/util/version"
	celconfig "k8s.io/apiserver/pkg/apis/cel"
	"k8s.io/apiserver/pkg/cel/environment"
	"k8s.io/apiserver/pkg/cel/library"
)

var kueueAddonDir = filepath.Join(catalogRoot, "experimental", "addons", "kueue")

// kueueCUE evaluates expr in the scope of the kueue addon's file at path, with scope's fields beside it.
func kueueCUE(t *testing.T, path, scope, expr string) []map[string]interface{} {
	t.Helper()
	src, err := os.ReadFile(filepath.Join(kueueAddonDir, path))
	require.NoError(t, err)
	ctx := cuecontext.New()
	file := ctx.CompileBytes(src, cue.Scope(ctx.CompileString(scope)))
	require.NoError(t, file.Err())
	v := ctx.CompileString(expr, cue.Scope(file))
	require.NoError(t, v.Err())
	var out []map[string]interface{}
	require.NoError(t, v.Decode(&out))
	return out
}

// kueueVAP is a ValidatingAdmissionPolicy and its binding, as far as these tests read them.
type kueueVAP struct {
	ops         []string
	conditions  []string
	validations [][2]string
	// notIn are the namespaces the binding leaves out, by kubernetes.io/metadata.name.
	notIn []string
}

func kueuePolicy(t *testing.T, objs []map[string]interface{}, name string) kueueVAP {
	t.Helper()
	p := kueueVAP{}
	found := false
	for _, o := range objs {
		md := o["metadata"].(map[string]interface{})
		if md["name"] != name {
			continue
		}
		spec := o["spec"].(map[string]interface{})
		switch o["kind"] {
		case "ValidatingAdmissionPolicy":
			found = true
			require.Equal(t, "Fail", spec["failurePolicy"], "policy %s must fail closed", name)
			for _, r := range spec["matchConstraints"].(map[string]interface{})["resourceRules"].([]interface{}) {
				for _, op := range r.(map[string]interface{})["operations"].([]interface{}) {
					p.ops = append(p.ops, op.(string))
				}
			}
			if cs, ok := spec["matchConditions"].([]interface{}); ok {
				for _, c := range cs {
					p.conditions = append(p.conditions, c.(map[string]interface{})["expression"].(string))
				}
			}
			for _, v := range spec["validations"].([]interface{}) {
				m := v.(map[string]interface{})
				msg, _ := m["messageExpression"].(string)
				if msg == "" {
					msg = "'" + m["message"].(string) + "'"
				}
				p.validations = append(p.validations, [2]string{m["expression"].(string), msg})
			}
		case "ValidatingAdmissionPolicyBinding":
			require.Equal(t, []interface{}{"Deny"}, spec["validationActions"])
			if mr, ok := spec["matchResources"].(map[string]interface{}); ok {
				if ns, ok := mr["namespaceSelector"].(map[string]interface{}); ok {
					if es, ok := ns["matchExpressions"].([]interface{}); ok {
						for _, e := range es {
							m := e.(map[string]interface{})
							require.Equal(t, "kubernetes.io/metadata.name", m["key"])
							require.Equal(t, "NotIn", m["operator"])
							for _, v := range m["values"].([]interface{}) {
								p.notIn = append(p.notIn, v.(string))
							}
						}
					}
				}
			}
		}
	}
	require.True(t, found, "no ValidatingAdmissionPolicy %s", name)
	return p
}

var kueueCELEnv = func() *cel.Env {
	set, err := environment.MustBaseEnvSet(version.MajorMinor(1, 33)).Extend(environment.VersionedOptions{
		IntroducedVersion: version.MajorMinor(1, 0),
		EnvOptions: []cel.EnvOption{
			cel.Variable("object", cel.DynType),
			cel.Variable("oldObject", cel.DynType),
			cel.Variable("params", cel.DynType),
		},
	})
	if err != nil {
		panic(err)
	}
	env, err := set.Env(environment.StoredExpressions)
	if err != nil {
		panic(err)
	}
	return env
}()

// kueueMaxCost is the highest runtime cost any expression has reached, against the API server's limit per expression.
var kueueMaxCost uint64

func kueueEval(expr string, act map[string]interface{}) (interface{}, error) {
	ast, iss := kueueCELEnv.Compile(expr)
	if iss.Err() != nil {
		return nil, fmt.Errorf("compile %q: %w", expr, iss.Err())
	}
	prg, err := kueueCELEnv.Program(ast, cel.CostLimit(celconfig.PerCallLimit), cel.CostTracking(&library.CostEstimator{}))
	if err != nil {
		return nil, err
	}
	out, det, err := prg.Eval(act)
	if det != nil && det.ActualCost() != nil && *det.ActualCost() > kueueMaxCost {
		kueueMaxCost = *det.ActualCost()
	}
	if err != nil {
		return nil, fmt.Errorf("eval %q: %w", expr, err)
	}
	return out.Value(), nil
}

// admit runs the policy as the API server does: an operation it doesn't match, a namespace its binding leaves out,
// or a match condition that doesn't hold passes; otherwise each validation in turn, refusing with the first that
// fails. An expression that errors is the test's failure, not a refusal.
func (p kueueVAP) admit(op, namespace string, object, params map[string]interface{}) (bool, string, error) {
	matched := false
	for _, o := range p.ops {
		matched = matched || o == op
	}
	for _, n := range p.notIn {
		if n == namespace {
			matched = false
		}
	}
	if !matched {
		return true, "", nil
	}
	act := map[string]interface{}{"object": object, "oldObject": nil, "params": params}
	if object == nil {
		act["object"] = nil
	}
	if params == nil {
		act["params"] = nil
	}
	for _, c := range p.conditions {
		out, err := kueueEval(c, act)
		if err != nil {
			return false, "", fmt.Errorf("match condition: %w", err)
		}
		if out != true {
			return true, "", nil
		}
	}
	for _, v := range p.validations {
		out, err := kueueEval(v[0], act)
		if err != nil {
			return false, "", err
		}
		if out == true {
			continue
		}
		msg, err := kueueEval(v[1], act)
		if err != nil {
			return false, "", fmt.Errorf("message: %w", err)
		}
		return false, msg.(string), nil
	}
	return true, "", nil
}

func kueueObject(kind, namespace string, labels map[string]interface{}, spec map[string]interface{}) map[string]interface{} {
	md := map[string]interface{}{"name": "train", "namespace": namespace}
	if labels != nil {
		md["labels"] = labels
	}
	o := map[string]interface{}{"kind": kind, "metadata": md}
	if spec != nil {
		o["spec"] = spec
	}
	return o
}

// TestKueuePriorityClassPolicy runs the policy priority-class renders with namespaces against what teams submit.
func TestKueuePriorityClassPolicy(t *testing.T) {
	objs := kueueCUE(t, "crates/kueue/v1alpha1/definitions/priority-class.cue", `context: name: "urgent"`,
		`[for _, o in (template & {parameter: {value: 1000, namespaces: ["team-a", "team-b"]}}).outputs {o}]`)
	p := kueuePolicy(t, objs, "kueue-priority-class-urgent")
	urgent := map[string]interface{}{"kueue.x-k8s.io/priority-class": "urgent", "kueue.x-k8s.io/queue-name": "training"}
	const refused = "priority class urgent is for team-a, team-b, not this namespace"

	for _, kind := range []string{"Job", "Pod", "Deployment", "RayJob", "TrainJob", "LeaderWorkerSet"} {
		t.Run("refuses a "+kind+" naming the class in another namespace", func(t *testing.T) {
			ok, msg, err := p.admit("CREATE", "team-c", kueueObject(kind, "team-c", urgent, map[string]interface{}{}), nil)
			require.NoError(t, err)
			require.False(t, ok)
			require.Equal(t, refused, msg)
		})
	}

	t.Run("refuses a CronJob whose job template names the class", func(t *testing.T) {
		spec := map[string]interface{}{"jobTemplate": map[string]interface{}{"metadata": map[string]interface{}{"labels": urgent}}}
		ok, msg, err := p.admit("CREATE", "team-c", kueueObject("CronJob", "team-c", nil, spec), nil)
		require.NoError(t, err)
		require.False(t, ok)
		require.Equal(t, refused, msg)
	})

	t.Run("refuses a label added on update", func(t *testing.T) {
		ok, _, err := p.admit("UPDATE", "team-c", kueueObject("Job", "team-c", urgent, nil), nil)
		require.NoError(t, err)
		require.False(t, ok)
	})

	t.Run("admits the class in the namespaces named", func(t *testing.T) {
		for _, ns := range []string{"team-a", "team-b"} {
			ok, _, err := p.admit("CREATE", ns, kueueObject("Job", ns, urgent, nil), nil)
			require.NoError(t, err)
			require.True(t, ok, ns)
		}
	})

	t.Run("admits another class, no class, and no labels at all", func(t *testing.T) {
		for _, labels := range []map[string]interface{}{
			{"kueue.x-k8s.io/priority-class": "batch"},
			{"kueue.x-k8s.io/queue-name": "training"},
			nil,
		} {
			ok, _, err := p.admit("CREATE", "team-c", kueueObject("Job", "team-c", labels, nil), nil)
			require.NoError(t, err)
			require.True(t, ok)
		}
		ok, _, err := p.admit("CREATE", "team-c", kueueObject("CronJob", "team-c", nil, map[string]interface{}{"jobTemplate": map[string]interface{}{}}), nil)
		require.NoError(t, err)
		require.True(t, ok)
	})

	t.Run("leaves deletes alone", func(t *testing.T) {
		ok, _, err := p.admit("DELETE", "team-c", kueueObject("Job", "team-c", urgent, nil), nil)
		require.NoError(t, err)
		require.True(t, ok)
	})

	t.Run("stays under the API server's cost limit", func(t *testing.T) {
		require.Less(t, kueueMaxCost, uint64(celconfig.PerCallLimit))
	})
}

// TestKueueCredentialsPolicy runs the multikueue-credentials policy against MultiKueueClusters.
func TestKueueCredentialsPolicy(t *testing.T) {
	p := kueuePolicy(t, kueueCUE(t, "resources/policies.cue", "", "#Credentials.objects"), "kueue-multikueue-credentials")
	cluster := func(source map[string]interface{}) map[string]interface{} {
		return map[string]interface{}{"kind": "MultiKueueCluster", "metadata": map[string]interface{}{"name": "worker-1"}, "spec": map[string]interface{}{"clusterSource": source}}
	}
	const why = ", which keeps a long-lived worker credential on the manager: set clusterSource.clusterProfileRef to a ClusterProfile instead, or enable the kueue addon with multiKueueCredentials=any"

	t.Run("refuses a kubeconfig from a Secret", func(t *testing.T) {
		ok, msg, err := p.admit("CREATE", "", cluster(map[string]interface{}{"kubeConfig": map[string]interface{}{"location": "worker-1", "locationType": "Secret"}}), nil)
		require.NoError(t, err)
		require.False(t, ok)
		require.Equal(t, "MultiKueueCluster worker-1 reads a kubeconfig (locationType Secret)"+why, msg)
	})

	t.Run("refuses a kubeconfig from a path", func(t *testing.T) {
		ok, msg, err := p.admit("UPDATE", "", cluster(map[string]interface{}{"kubeConfig": map[string]interface{}{"location": "/etc/multikueue/kubeconfigs/w", "locationType": "Path"}}), nil)
		require.NoError(t, err)
		require.False(t, ok)
		require.Equal(t, "MultiKueueCluster worker-1 reads a kubeconfig (locationType Path)"+why, msg)
	})

	t.Run("refuses a kubeconfig whose type is left to the default, Secret", func(t *testing.T) {
		ok, msg, err := p.admit("CREATE", "", cluster(map[string]interface{}{"kubeConfig": map[string]interface{}{"location": "worker-1"}}), nil)
		require.NoError(t, err)
		require.False(t, ok)
		require.Contains(t, msg, "(locationType Secret)")
	})

	t.Run("admits a ClusterProfile", func(t *testing.T) {
		ok, _, err := p.admit("CREATE", "", cluster(map[string]interface{}{"clusterProfileRef": map[string]interface{}{"name": "worker-1"}}), nil)
		require.NoError(t, err)
		require.True(t, ok)
	})

	t.Run("leaves deletes alone", func(t *testing.T) {
		ok, _, err := p.admit("DELETE", "", nil, nil)
		require.NoError(t, err)
		require.True(t, ok)
	})
}

// TestKueueInUsePolicy runs the in-use guard against the disable deleting its marker.
func TestKueueInUsePolicy(t *testing.T) {
	objs := kueueCUE(t, "resources/policies.cue", "", `(#InUse & {namespace: "kueue-system"}).objects`)
	marker := map[string]interface{}{"kind": "ConfigMap", "metadata": map[string]interface{}{"name": "kueue-in-use", "namespace": "kueue-system"}}
	for kind, plural := range map[string]string{"ClusterQueue": "clusterqueues", "ResourceFlavor": "resourceflavors", "AdmissionCheck": "admissionchecks", "Topology": "topologies"} {
		p := kueuePolicy(t, objs, "kueue-in-use-"+plural)
		t.Run("refuses the delete while a "+kind+" exists, naming it", func(t *testing.T) {
			ok, msg, err := p.admit("DELETE", "kueue-system", nil, map[string]interface{}{"kind": kind, "metadata": map[string]interface{}{"name": "ml"}})
			require.NoError(t, err)
			require.False(t, ok)
			require.Equal(t, kind+" ml exists: the kueue addon is still needed: only its controller removes the finalizers on Kueue objects, and the Jobs it suspended stay suspended without it. "+
				"Delete the queues, flavours and admission checks first (their Applications, or kubectl delete), then disable again", msg)
		})
		t.Run(kind+": leaves creates and updates of the marker alone", func(t *testing.T) {
			ok, _, err := p.admit("UPDATE", "kueue-system", marker, map[string]interface{}{"kind": kind, "metadata": map[string]interface{}{"name": "ml"}})
			require.NoError(t, err)
			require.True(t, ok)
		})
	}
}
