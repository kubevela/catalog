// The shared install's check step, synced in as definitions/two-charts-install-check.cue. This file sorts first:
// vela def test's render cases leak the kinds they output into client-go's global scheme.
import (
	"strings"
	"vela/kube"
	"vela/test"
)

_check: {
	definition: "../definitions/two-charts-install-check"
	crds: *["crds/argo-application.yaml", "crds/flux-helmrelease.yaml", "crds/flux-helmchart.yaml"] | [...string]
	context: appName: "addon-two-charts"
	parameter: {
		namespace: "demo"
		charts: *[{name: "demo-crds", source: "demo-crds", release: "demo-crds"}, {name: "demo", source: "demo", release: "demo"}] | [...{...}]
	}
}
_owners: _check & {parameter: {check: "owners", installWith: *"vela" | _}}

// An Argo CD Application of someone else's, installing the chart into the addon's namespace on this cluster.
#App: {
	_name:      string
	_namespace: *"argocd" | string
	_chart:     *"demo" | string
	_server:    *"https://kubernetes.default.svc" | string
	_target:    *"demo" | string
	_labels: {...}
	_source: {...}
	out: {
		apiVersion: "argoproj.io/v1alpha1"
		kind:       "Application"
		metadata: {
			name:      _name
			namespace: _namespace
			if len(_labels) > 0 {labels: _labels}
		}
		spec: {
			project: "default"
			source: {repoURL: "https://charts.example.com", chart: _chart, targetRevision: "1.0.0", ...} & _source
			destination: {server: _server, namespace: _target}
		}
		...
	}
}

// A HelmRelease of someone else's.
#Release: {
	_name:      string
	_namespace: *"demo" | string
	_spec: {...}
	_status: {...}
	_labels: {...}
	out: {
		apiVersion: "helm.toolkit.fluxcd.io/v2"
		kind:       "HelmRelease"
		metadata: {
			name:      _name
			namespace: _namespace
			if len(_labels) > 0 {labels: _labels}
		}
		spec: {
			interval: "1m"
			chart: spec: {chart: "demo", sourceRef: {kind: "HelmRepository", name: "example"}}
			...
		} & _spec
		if len(_status) > 0 {status: _status}
	}
}

"owners passes where nothing else manages the releases": test.#WorkflowStepExec & _owners & {
	expect: phase: "succeeded"
}

"owners refuses another Argo CD Application installing the chart, saying how to let it go without deleting the tool": test.#WorkflowStepExec & _owners & {
	parameter: installWith: "flux"
	resources: [(#App & {_name: "my-demo"}).out]
	expect: {
		phase:   "failed"
		message: =~#"^release demo in demo is already managed by Argo CD Application argocd/my-demo, and two installers would fight over it\. "#
		message: =~#"kubectl -n argocd patch applications\.argoproj\.io my-demo --type=json -p '\[\{"op":"remove","path":"/metadata/finalizers"\}\]'"#
		message: =~#"then delete it \(kubectl -n argocd delete applications\.argoproj\.io my-demo\)"#
		message: =~#"Let it go first, which leaves it running: once Argo CD has no sync running on it, remove its finalizer"#
		message: =~"In that order: deleted with its finalizer, Argo CD deletes everything it installed; deleted mid-sync, the chart's hooks it was running keep Argo CD's hook finalizer and block the addon's install\\.$"
	}
}

"owners refuses an Argo CD Application naming the release, and on vela says to mark its objects for Helm first": test.#WorkflowStepExec & _owners & {
	resources: [(#App & {_name: "crds", _chart: "other", _source: helm: releaseName: "demo-crds"}).out]
	expect: {
		phase:   "failed"
		message: =~"release demo-crds in demo is already managed by Argo CD Application argocd/crds"
		message: =~"With installWith=vela, first label and annotate what it applied for Helm"
	}
}

"owners refuses an Argo CD Application named for the release, as Argo CD names a release it isn't told": test.#WorkflowStepExec & _owners & {
	resources: [(#App & {_name: "demo", _chart: "other"}).out]
	expect: message: =~"Argo CD Application argocd/demo"
}

"owners passes the addon's own Argo CD Applications": test.#WorkflowStepExec & _owners & {
	parameter: installWith: "argo"
	resources: [(#App & {_name: "demo", _labels: "app.oam.dev/name": "addon-two-charts"}).out]
	expect: phase: "succeeded"
}

"owners passes an Argo CD Application installing into another namespace or another cluster": test.#WorkflowStepExec & _owners & {
	resources: [(#App & {_name: "elsewhere", _target: "other"}).out, (#App & {_name: "remote", _server: "https://spoke.example.com"}).out]
	expect: phase: "succeeded"
}

"owners refuses another HelmRelease of the release, saying to suspend it before deleting it and its source": test.#WorkflowStepExec & _owners & {
	resources: [(#Release & {_name: "demo"}).out]
	expect: {
		phase:   "failed"
		message: =~#"^release demo in demo is already managed by Flux HelmRelease demo/demo, and two installers would fight over it\. "#
		message: =~#"suspend it \(kubectl -n demo patch helmreleases\.helm\.toolkit\.fluxcd\.io demo --type=merge -p '\{"spec":\{"suspend":true\}\}'\)"#
		message: =~#"then delete it and its source \(kubectl -n demo delete helmreleases\.helm\.toolkit\.fluxcd\.io demo; kubectl -n demo delete helmrepositories\.source\.toolkit\.fluxcd\.io example\)"#
		message: =~"In that order: deleted while it isn't suspended, Flux uninstalls the release\\.$"
		message: !~"installWith=vela"
	}
}

"owners reads a HelmRelease's release as Flux names it: releaseName, else <targetNamespace>-<name>, kept in the target namespace": test.#WorkflowStepExec & _owners & {
	resources: [
		(#Release & {_name: "named", _namespace: "flux-system", _spec: {releaseName: "demo", targetNamespace: "demo"}}).out,
	]
	expect: message: =~"Flux HelmRelease flux-system/named"
}

"owners passes a HelmRelease of another release, another storage namespace, another cluster, or the addon's own": test.#WorkflowStepExec & _owners & {
	resources: [
		// Flux names this one demo-demo.
		(#Release & {_name: "demo", _namespace: "flux-system", _spec: targetNamespace: "demo"}).out,
		(#Release & {_name: "stored", _namespace: "flux-system", _spec: {releaseName: "demo", targetNamespace: "demo", storageNamespace: "flux-system"}}).out,
		(#Release & {_name: "remote", _spec: {releaseName: "demo", kubeConfig: secretRef: name: "spoke"}}).out,
		(#Release & {_name: "demo", _namespace: "vela-system", _labels: "app.oam.dev/name": "addon-two-charts", _spec: {releaseName: "demo", targetNamespace: "demo"}}).out,
	]
	expect: phase: "succeeded"
}

"owners passes a cluster with neither Argo CD nor Flux": test.#WorkflowStepExec & _owners & {
	crds: []
	expect: phase: "succeeded"
}

_ready: _check & {parameter: check: "ready"}
_flux: _ready & {parameter: installWith: "flux"}
_argo: _ready & {parameter: installWith: "argo"}

// The addon's HelmRelease for a chart, at a state Flux reports. The API server makes each generation 1.
#Mine: #Release & {
	_namespace: "vela-system"
	_labels: "app.oam.dev/name": "addon-two-charts"
}
_ready2: {type: "Ready", status: "True", reason: "InstallSucceeded", message: "Helm install succeeded"}

"ready succeeds once every chart's HelmRelease is Ready for its current generation": test.#WorkflowStepExec & _flux & {
	resources: [
		(#Mine & {_name: "demo-crds", _status: {observedGeneration: 1, conditions: [_ready2]}}).out,
		(#Mine & {_name: "demo", _status: {observedGeneration: 1, conditions: [_ready2]}}).out,
	]
	expect: phase: "succeeded"
}

"ready waits while a HelmRelease installs, saying which and why": test.#WorkflowStepExec & _flux & {
	resources: [
		(#Mine & {_name: "demo-crds", _status: {observedGeneration: 1, conditions: [_ready2]}}).out,
		(#Mine & {_name: "demo", _status: conditions: [{type: "Ready", status: "Unknown", reason: "Progressing", message: "Fulfilling prerequisites"}]}).out,
	]
	expect: {
		phase:   "running"
		message: "HelmRelease vela-system/demo: Fulfilling prerequisites"
	}
}

"ready waits on a Ready from an earlier generation": test.#WorkflowStepExec & _flux & {
	resources: [
		(#Mine & {_name: "demo-crds", _status: {observedGeneration: 0, conditions: [_ready2]}}).out,
		(#Mine & {_name: "demo", _status: {observedGeneration: 1, conditions: [_ready2]}}).out,
	]
	expect: {
		phase:   "running"
		message: =~"^HelmRelease vela-system/demo-crds: "
	}
}

"ready waits on a HelmRelease Flux hasn't made yet": test.#WorkflowStepExec & _flux & {
	resources: [(#Mine & {_name: "demo-crds", _status: {observedGeneration: 1, conditions: [_ready2]}}).out]
	expect: {
		phase:   "running"
		message: =~"^HelmRelease vela-system/demo: .*not found"
	}
}

"ready fails on a release Flux failed to install, with Flux's reason": test.#WorkflowStepExec & _flux & {
	resources: [
		(#Mine & {_name: "demo-crds", _status: {observedGeneration: 1, conditions: [_ready2]}}).out,
		(#Mine & {_name: "demo", _status: {observedGeneration: 1, conditions: [{type: "Ready", status: "False", reason: "InstallFailed", message: "Helm install failed for release demo/demo with chart demo@1.0.0: context deadline exceeded"}]}}).out,
	]
	expect: {
		phase:   "failed"
		message: "HelmRelease vela-system/demo: Helm install failed for release demo/demo with chart demo@1.0.0: context deadline exceeded"
	}
}

"ready fails on a HelmRelease Flux has stopped retrying": test.#WorkflowStepExec & _flux & {
	resources: [
		(#Mine & {_name: "demo-crds", _status: {observedGeneration: 1, conditions: [
			{type: "Ready", status: "False", reason: "InvalidChartReference", message: "chart reference is invalid"},
			{type: "Stalled", status: "True", reason: "InvalidChartReference", message: "invalid chart reference"},
		]}}).out,
	]
	expect: {
		phase:   "failed"
		message: "HelmRelease vela-system/demo-crds stalled: invalid chart reference"
	}
}

"ready fails on a chart version Flux can't find, which only the HelmChart says": test.#WorkflowStepExec & _flux & {
	resources: [
		(#Mine & {_name: "demo-crds", _status: {observedGeneration: 1, conditions: [_ready2]}}).out,
		(#Mine & {_name: "demo", _spec: chart: spec: version: "9.9.9", _status: {
			observedGeneration: -1
			helmChart:          "vela-system/vela-system-demo"
			conditions: [{type: "Ready", status: "False", reason: "SourceNotReady", message: "HelmChart 'vela-system/vela-system-demo' is not ready"}]
		}}).out,
		{
			apiVersion: "source.toolkit.fluxcd.io/v1"
			kind:       "HelmChart"
			metadata: {name: "vela-system-demo", namespace: "vela-system"}
			spec: {chart: "demo", version: "9.9.9", sourceRef: {kind: "HelmRepository", name: "demo"}}
			status: {observedGeneration: 1, conditions: [{type: "Stalled", status: "True", reason: "InvalidChartReference", message: "no 'demo' chart with version matching '9.9.9' found"}]}
		},
	]
	expect: {
		phase:   "failed"
		message: "HelmRelease vela-system/demo: its HelmChart vela-system/vela-system-demo stalled: no 'demo' chart with version matching '9.9.9' found"
	}
}

"ready waits on a HelmChart still stalled on the version the HelmRelease had before": test.#WorkflowStepExec & _flux & {
	resources: [
		(#Mine & {_name: "demo-crds", _status: {observedGeneration: 1, conditions: [_ready2]}}).out,
		(#Mine & {_name: "demo", _spec: chart: spec: version: "1.0.0", _status: {
			observedGeneration: -1
			helmChart:          "vela-system/vela-system-demo"
			conditions: [{type: "Ready", status: "False", reason: "SourceNotReady", message: "HelmChart 'vela-system/vela-system-demo' is not ready"}]
		}}).out,
		{
			apiVersion: "source.toolkit.fluxcd.io/v1"
			kind:       "HelmChart"
			metadata: {name: "vela-system-demo", namespace: "vela-system"}
			spec: {chart: "demo", version: "9.9.9", sourceRef: {kind: "HelmRepository", name: "demo"}}
			status: {observedGeneration: 1, conditions: [{type: "Stalled", status: "True", reason: "InvalidChartReference", message: "no 'demo' chart with version matching '9.9.9' found"}]}
		},
	]
	expect: {
		phase:   "running"
		message: "HelmRelease vela-system/demo: HelmChart 'vela-system/vela-system-demo' is not ready"
	}
}

"ready waits while the HelmChart is fetched": test.#WorkflowStepExec & _flux & {
	resources: [
		(#Mine & {_name: "demo-crds", _status: {observedGeneration: 1, conditions: [_ready2]}}).out,
		(#Mine & {_name: "demo", _status: {
			observedGeneration: -1
			helmChart:          "vela-system/vela-system-demo"
			conditions: [{type: "Ready", status: "False", reason: "SourceNotReady", message: "HelmChart 'vela-system/vela-system-demo' is not ready"}]
		}}).out,
		{
			apiVersion: "source.toolkit.fluxcd.io/v1"
			kind:       "HelmChart"
			metadata: {name: "vela-system-demo", namespace: "vela-system"}
			spec: {chart: "demo", version: "1.0.0", sourceRef: {kind: "HelmRepository", name: "demo"}}
			status: {observedGeneration: 1, conditions: [{type: "Reconciling", status: "True", reason: "Progressing", message: "pulling chart"}]}
		},
	]
	expect: {
		phase:   "running"
		message: "HelmRelease vela-system/demo: HelmChart 'vela-system/vela-system-demo' is not ready"
	}
}

"ready reads each chart on every cluster the topology places the addon on": test.#WorkflowStepExec & _flux & {
	parameter: policies: ["deploy-demo"]
	mocks: "vela/multicluster": "#GetPlacementsFromTopologyPolicies": {
		$params: policies: ["deploy-demo"]
		$returns: placements: [{cluster: "local", namespace: "demo"}, {cluster: "local", namespace: "other"}]
	}
	resources: [
		(#Mine & {_name: "demo-crds", _status: {observedGeneration: 1, conditions: [_ready2]}}).out,
		(#Mine & {_name: "demo", _status: {observedGeneration: 1, conditions: [_ready2]}}).out,
	]
	expect: {
		phase: "succeeded"
		calls: "vela/kube": {
			"#Read": [{$params: cluster: ""}, {$params: cluster: ""}] @exact()
		}
	}
}

// The addon's Argo CD Application for a chart, at a state Argo CD reports.
#MyApp: #App & {
	_labels: "app.oam.dev/name": "addon-two-charts"
	_status: {...}
	// The source Argo CD last compared, and last synced: the spec's, unless a case says otherwise.
	_compared: *out.spec.source | {...}
	_synced: *_compared | {...}
	out: status: _status & {sync: comparedTo: {source: _compared, destination: out.spec.destination}}
	if _status.operationState != _|_ {
		out: status: operationState: syncResult: source: _synced
	}
}
_before: {repoURL: "https://charts.example.com", chart: "demo", targetRevision: "0.9.0"}

"ready succeeds once every chart's Application is Healthy and Synced": test.#WorkflowStepExec & _argo & {
	resources: [
		(#MyApp & {_name: "demo-crds", _status: {health: status: "Healthy", sync: status: "Synced"}}).out,
		(#MyApp & {_name: "demo", _status: {health: status: "Healthy", sync: status: "Synced"}}).out,
	]
	expect: phase: "succeeded"
}

"ready waits while an Application syncs, saying how it stands": test.#WorkflowStepExec & _argo & {
	resources: [
		(#MyApp & {_name: "demo-crds", _status: {health: status: "Healthy", sync: status: "Synced"}}).out,
		(#MyApp & {_name: "demo", _status: {health: {status: "Progressing", message: "Waiting for rollout to finish"}, sync: status: "Synced", operationState: {phase: "Running", message: "waiting for completion of hook"}}}).out,
	]
	expect: {
		phase:   "running"
		message: "Application argocd/demo is Progressing and Synced: Waiting for rollout to finish"
	}
}

"ready fails on an Application whose sync failed, with Argo CD's message": test.#WorkflowStepExec & _argo & {
	resources: [
		(#MyApp & {_name: "demo-crds", _status: {health: status: "Missing", sync: status: "OutOfSync", operationState: {phase: "Failed", message: "one or more objects failed to apply"}}}).out,
	]
	expect: {
		phase:   "failed"
		message: "Application argocd/demo-crds sync failed: one or more objects failed to apply"
	}
}

"ready fails on an Application Argo CD can't render, such as a chart version it can't find": test.#WorkflowStepExec & _argo & {
	resources: [
		(#MyApp & {_name: "demo-crds", _status: {health: status: "Healthy", sync: status: "Synced"}}).out,
		(#MyApp & {_name: "demo", _status: {sync: status: "Unknown", conditions: [{type: "ComparisonError", message: "Failed to load target state: chart demo version 9.9.9 not found"}]}}).out,
	]
	expect: {
		phase:   "failed"
		message: "Application argocd/demo: ComparisonError: Failed to load target state: chart demo version 9.9.9 not found"
	}
}

"ready waits on Healthy and Synced for the source the Application had before": test.#WorkflowStepExec & _argo & {
	resources: [
		(#MyApp & {_name: "demo-crds", _status: {health: status: "Healthy", sync: status: "Synced"}}).out,
		(#MyApp & {_name: "demo", _compared: _before, _status: {health: status: "Healthy", sync: status: "Synced"}}).out,
	]
	expect: {
		phase:   "running"
		message: "Application argocd/demo: Argo CD hasn't compared its current source yet"
	}
}

"ready waits on a ComparisonError from the source the Application had before, such as the version that failed it": test.#WorkflowStepExec & _argo & {
	resources: [
		(#MyApp & {_name: "demo-crds", _status: {health: status: "Healthy", sync: status: "Synced"}}).out,
		(#MyApp & {_name: "demo", _compared: _before, _status: {sync: status: "Unknown", conditions: [{type: "ComparisonError", message: "Failed to load target state: chart demo version 0.9.0 not found"}]}}).out,
	]
	expect: {
		phase:   "running"
		message: "Application argocd/demo: Argo CD hasn't compared its current source yet"
	}
}

"ready waits on a failed sync of the source the Application had before": test.#WorkflowStepExec & _argo & {
	resources: [
		(#MyApp & {_name: "demo-crds", _synced: _before, _status: {health: status: "Healthy", sync: status: "OutOfSync", operationState: {phase: "Failed", message: "one or more objects failed to apply"}}}).out,
	]
	expect: {
		phase:   "running"
		message: "Application argocd/demo-crds is Healthy and OutOfSync"
	}
}

// Argo CD's repo-server, starting beside the addon (argocd enabled as its dependency in the same run), refuses
// connections for a while; Argo CD reports that as a ComparisonError that clears once it answers.
_unavailable: "Failed to load target state: failed to generate manifest for source 1 of 1: rpc error: code = Unavailable desc = connection error: desc = \"transport: Error while dialing: dial tcp 10.43.180.92:8081: connect: connection refused\""

"ready waits while Argo CD's repo-server isn't answering, rather than failing": test.#WorkflowStepExec & _argo & {
	resources: [
		(#MyApp & {_name: "demo-crds", _status: {health: status: "Healthy", sync: status: "Synced"}}).out,
		(#MyApp & {_name: "demo", _status: {health: status: "Healthy", sync: status: "Unknown", conditions: [{type: "ComparisonError", message: _unavailable}]}}).out,
	]
	expect: {
		phase:   "running"
		message: "Application argocd/demo: Argo CD's repo-server isn't answering yet: \(_unavailable)"
	}
}

"ready still fails on a ComparisonError Argo CD's repo-server gave, such as a version it can't find": test.#WorkflowStepExec & _argo & {
	resources: [
		(#MyApp & {_name: "demo", _status: {sync: status: "Unknown", conditions: [{type: "ComparisonError", message: "Failed to load target state: failed to generate manifest for source 1 of 1: rpc error: code = Unknown desc = error fetching chart: chart \"demo\" version \"9.9.9\" not found"}]}}).out,
	]
	expect: phase: "failed"
}

// A CRD on the cluster, as Argo CD, Helm or anyone else left it. Each case names its own, as the cluster keeps CRDs.
#CRD: {
	_plural: string
	_annotations: {[string]: string}
	_labels: {[string]: string}
	out: {
		apiVersion: "apiextensions.k8s.io/v1"
		kind:       "CustomResourceDefinition"
		metadata: {
			name: "\(_plural).demo.example"
			if len(_annotations) > 0 {annotations: _annotations}
			if len(_labels) > 0 {labels: _labels}
		}
		spec: {
			group: "demo.example"
			names: {plural: _plural, kind: "Demo\(_plural)", listKind: "Demo\(_plural)List"}
			scope: "Namespaced"
			versions: [{name: "v1", served: true, storage: true, schema: openAPIV3Schema: {type: "object", "x-kubernetes-preserve-unknown-fields": true}}]
		}
	}
}

// Argo CD's mark on what an Application applied: <application>:<group>/<kind>:<namespace>/<name>.
#ArgoTracked: {
	#CRD
	_plural: string
	_app:    *"demo" | string
	_annotations: "argocd.argoproj.io/tracking-id": "\(_app):apiextensions.k8s.io/CustomResourceDefinition:/\(_plural).demo.example"
}

// Each case below names charts of its own, as the CRDs one case leaves stay for the next.
"owners on vela has Helm's marks put on the CRDs the addon's own Argo CD Application left, so Helm takes them into the release": test.#WorkflowStepExec & _owners & {
	parameter: charts: [{name: "stamp-crds", source: "stamp-crds", release: "stamp-crds"}, {name: "stamp", source: "stamp", release: "stamp"}]
	resources: [(#ArgoTracked & {_plural: "widgets", _app: "stamp"}).out, (#ArgoTracked & {_plural: "gadgets", _app: "stamp-crds"}).out]
	expect: {
		phase:   "running"
		message: "stamping the CRDs Argo CD left for Helm to take into the releases: gadgets.demo.example (stamp-crds), widgets.demo.example (stamp)"
		calls: "vela/kube": {
			"#Apply": [{
				$params: value: {kind: "ServiceAccount", metadata: {name: "two-charts-adopt-crds", namespace: "vela-system"}}
			}, {
				// Only the CRDs it stamps, by name, and only to read and mark them: no wildcard anywhere.
				$params: value: {
					apiVersion: "rbac.authorization.k8s.io/v1"
					kind:       "ClusterRole"
					metadata: {name: "two-charts-adopt-crds"} @exact()
					rules: [{
						@exact()
						apiGroups: ["apiextensions.k8s.io"] & [...(string & !="*")]
						resources: ["customresourcedefinitions"] & [...(string & !="*" & !~"/")]
						resourceNames: ["gadgets.demo.example", "widgets.demo.example"] & [_, ...(string & !="*")]
						verbs: ["get", "patch"] & [...("get" | "patch")]
					}] @exact()
				} @exact()
			}, {
				$params: value: {
					apiVersion: "rbac.authorization.k8s.io/v1"
					kind:       "ClusterRoleBinding"
					metadata: {name: "two-charts-adopt-crds"} @exact()
					roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "ClusterRole", name: "two-charts-adopt-crds"} @exact()
					subjects: [{@exact(), kind: "ServiceAccount", name: "two-charts-adopt-crds", namespace: "vela-system"}] @exact()
				} @exact()
			}, {
				// What to stamp goes in as data, so the Job stays the same while the stamping moves on.
				$params: value: {kind: "ConfigMap", metadata: {name: =~"^two-charts-adopt-crds-[0-9a-f]{10}$", namespace: "vela-system"}, data: {
					pairs:      "gadgets.demo.example=stamp-crds widgets.demo.example=stamp"
					candidates: ""
					...
				}}
			}, {
				$params: value: {kind: "Job", metadata: {name: =~"^two-charts-adopt-crds-[0-9a-f]{10}$", namespace: "vela-system"}, spec: template: spec: {
					serviceAccountName: "two-charts-adopt-crds"
					containers: [{env: [{name: "NAMESPACE", value: "demo"}, {name: "HOME", value: "/tmp"}] @exact()}]
				}}
			}] @exact()
		}
	}
}

"owners reads Argo CD's label tracking too, and a CRD labelled for the release": test.#WorkflowStepExec & _owners & {
	parameter: charts: [{name: "label", source: "label", release: "label-release"}]
	resources: [(#CRD & {_plural: "sprockets", _labels: "app.kubernetes.io/instance": "label"}).out, (#CRD & {_plural: "bolts", _labels: "app.kubernetes.io/instance": "label-release"}).out]
	expect: message: "stamping the CRDs Argo CD left for Helm to take into the releases: bolts.demo.example (label-release), sprockets.demo.example (label-release)"
}

"owners leaves CRDs Helm already owns, and another Application's": test.#WorkflowStepExec & _owners & {
	parameter: charts: [{name: "leave", source: "leave", release: "leave"}]
	resources: [
		(#CRD & {_plural: "cogs", _annotations: {"argocd.argoproj.io/tracking-id": "leave:apiextensions.k8s.io/CustomResourceDefinition:/cogs.demo.example", "meta.helm.sh/release-name": "leave"}}).out,
		(#ArgoTracked & {_plural: "levers", _app: "someone-else"}).out,
	]
	mocks: "vela/kube": "#Read": [_stampGone]
	expect: {
		phase: "succeeded"
		calls: {
			// With nothing to stamp, only that no stamp Job's access is left.
			"vela/kube": {"#List": _, "#Read": [{$params: {value: {apiVersion: "rbac.authorization.k8s.io/v1", kind: "ClusterRole", metadata: {name: "two-charts-adopt-crds"} @exact()} @exact()}}] @exact()} @exact()
		}
	}
}

// The stamp Job's ClusterRole as the cluster has it: there, or gone.
_stampThere: {$params: value: kind: "ClusterRole", $returns: value: {kind: "ClusterRole", metadata: name: "two-charts-adopt-crds"}}
_stampGone: {$params: value: kind: "ClusterRole", $returns: err: "clusterroles.rbac.authorization.k8s.io \"two-charts-adopt-crds\" not found"}

// What the stamp Job's access is, to take away. kube.#Delete fills in a namespace, which a cluster-scoped object ignores.
_stampRevoke: [
	{$params: value: {apiVersion: "rbac.authorization.k8s.io/v1", kind: "ClusterRoleBinding", metadata: name: "two-charts-adopt-crds"} @exact()},
	{$params: value: {apiVersion: "rbac.authorization.k8s.io/v1", kind: "ClusterRole", metadata: name: "two-charts-adopt-crds"} @exact()},
	{$params: value: {apiVersion: "v1", kind: "ServiceAccount", metadata: {name: "two-charts-adopt-crds", namespace: "vela-system"} @exact()} @exact()},
]

"once the stamp Job has stamped every CRD, its access goes, and owners waits for it to have gone": test.#WorkflowStepExec & _owners & {
	parameter: charts: [{name: "stamped", source: "stamped", release: "stamped"}]
	mocks: "vela/kube": "#Read": [_stampThere]
	expect: {
		phase:   "running"
		message: "removing the stamp Job's access to the CRDs"
		calls: "vela/kube": {
			"#Apply"?: _|_
			"#Delete": _stampRevoke @exact()
		}
	}
}

"a stamp Job that failed loses its access too": test.#WorkflowStepExec & _owners & {
	parameter: charts: [{name: "broke", source: "broke", release: "broke"}]
	resources: [(#ArgoTracked & {_plural: "struts", _app: "broke"}).out]
	mocks: "vela/kube": "#Read": [
		{$params: value: kind: "Job", $returns: value: {kind: "Job", status: conditions: [{type: "Failed", status: "True", reason: "BackoffLimitExceeded"}]}},
		_stampThere,
	]
	expect: {
		phase: "running"
		calls: "vela/kube": {
			"#Apply"?: _|_
			"#Delete": _stampRevoke @exact()
		}
	}
}

"once a failed stamp Job's access has gone, owners fails with its reason": test.#WorkflowStepExec & _owners & {
	parameter: charts: [{name: "broke", source: "broke", release: "broke"}]
	resources: [(#ArgoTracked & {_plural: "ribs", _app: "broke"}).out]
	mocks: "vela/kube": "#Read": [
		{$params: value: kind: "Job", $returns: value: {kind: "Job", status: conditions: [{type: "Failed", status: "True", reason: "BackoffLimitExceeded", message: "Job has reached the specified backoff limit"}]}},
		_stampGone,
	]
	expect: {
		phase:   "failed"
		message: =~"^stamping the CRDs Argo CD left for Helm failed, in Job vela-system/two-charts-adopt-crds-[0-9a-f]{10}: Job has reached the specified backoff limit$"
		calls: "vela/kube": "#Delete"?: _|_
	}
}

"owners on flux reads no stamp Job's access, as it stamps nothing": test.#WorkflowStepExec & _owners & {
	parameter: installWith: "flux"
	expect: calls: "vela/kube": "#Read"?: _|_
}

"owners on flux stamps nothing, as Flux takes over what Argo CD applied": test.#WorkflowStepExec & _owners & {
	parameter: installWith: "flux"
	resources: [(#ArgoTracked & {_plural: "pulleys"}).out]
	expect: {
		phase: "succeeded"
		calls: {
			"vela/kube": {"#List": _} @exact()
		}
	}
}

"owners stamps nothing while it refuses another owner": test.#WorkflowStepExec & _owners & {
	resources: [(#ArgoTracked & {_plural: "springs"}).out, (#App & {_name: "my-demo"}).out]
	expect: {
		phase: "failed"
		calls: {
			"vela/kube": {"#List": _} @exact()
		}
	}
}

// Argo CD drops its tracking annotation from the CRDs it keeps, and a chart need not label them, so all that is left
// is Argo CD's name in their managed fields. These cases come last: such a CRD is a candidate for every case after it.
#ArgoManaged: {
	#CRD
	_plural:  string
	_manager: *"argocd-controller" | string
	out: metadata: managedFields: [{manager: _manager, operation: "Apply", apiVersion: "apiextensions.k8s.io/v1", fieldsType: "FieldsV1", fieldsV1: "f:spec": {}}]
}

"owners on vela renders the charts to learn which CRDs Argo CD manages are theirs, passing values as a file": test.#WorkflowStepExec & _owners & {
	parameter: {
		repoURL: "https://charts.example"
		charts: [
			{name: "render-crds", source: "render-crds", release: "render-crds", version: "1.2.3", values: {}, crds: true},
			{name: "render", source: "render", release: "render", version: "1.2.3", values: {greeting: "$(touch /tmp/owned) 'quoted'"}, crds: false},
		]
	}
	resources: [
		(#ArgoManaged & {_plural: "queues"}).out,
		(#ArgoManaged & {_plural: "pallets", _annotations: "meta.helm.sh/release-name": "pallets"}).out,
		(#ArgoManaged & {_plural: "crates", _manager: "kubectl-client-side-apply"}).out,
	]
	expect: {
		phase:   "running"
		message: "stamping the CRDs Argo CD left for Helm to take into the releases: queues.demo.example (if a chart renders it)"
		calls: "vela/kube": {
			"#Apply": [{
				$params: value: {kind: "ServiceAccount", metadata: name: "two-charts-adopt-crds"}
			}, {
				$params: value: {kind: "ClusterRole", rules: [{resourceNames: ["queues.demo.example"] @exact()}]}
			}, {
				$params: value: {kind: "ClusterRoleBinding"}
			}, {
				// The charts and their values go in as data, never through the shell.
				$params: value: {kind: "ConfigMap", metadata: {name: =~"^two-charts-adopt-crds-[0-9a-f]{10}$", namespace: "vela-system"}, data: {
					pairs:           ""
					candidates:      "queues.demo.example"
					"charts.json":   "[{\"chart\":\"render-crds\",\"release\":\"render-crds\",\"repo\":\"https://charts.example\",\"version\":\"1.2.3\",\"crds\":true},{\"chart\":\"render\",\"release\":\"render\",\"repo\":\"https://charts.example\",\"version\":\"1.2.3\",\"crds\":false}]"
					"values-0.json": "{}"
					"values-1.json": "{\"greeting\":\"$(touch /tmp/owned) 'quoted'\"}"
				} @exact()
				}
			}, {
				$params: value: {kind: "Job", spec: template: spec: {
					containers: [{env: [{name: "NAMESPACE", value: "demo"}, {name: "HOME", value: "/tmp"}] @exact()}]
					volumes: [{name: "tmp"}, {name: "inputs", configMap: name: =~"^two-charts-adopt-crds-[0-9a-f]{10}$"}]
				}}
			}] @exact()
		}
	}
}

"owners renders OCI charts by their reference": test.#WorkflowStepExec & _owners & {
	parameter: {
		repoURL: "oci://registry.example/charts/"
		charts: [{name: "render", source: "render", release: "render", version: "1.2.3", values: {}, crds: true}]
	}
	resources: [(#ArgoManaged & {_plural: "bins"}).out]
	expect: calls: "vela/kube": "#Apply": [_, _, _, {
		$params: value: data: "charts.json": "[{\"chart\":\"oci://registry.example/charts/render\",\"release\":\"render\",\"repo\":\"\",\"version\":\"1.2.3\",\"crds\":true}]"
	}, _]
}

"owners renders a chart from its own repository, the others from the charts' one": test.#WorkflowStepExec & _owners & {
	parameter: {
		repoURL: "https://charts.example"
		charts: [
			{name: "render", source: "render", release: "render", version: "1.2.3", values: {}, crds: true},
			{name: "render-other", source: "render-other", release: "render-other", version: "0.1.0", values: {}, crds: true, repoURL: "https://other.example"},
			{name: "render-oci", source: "render-oci", release: "render-oci", version: "0.2.0", values: {}, crds: true, repoURL: "oci://other.example/charts"},
		]
	}
	resources: [(#ArgoManaged & {_plural: "drums"}).out]
	expect: calls: "vela/kube": "#Apply": [_, _, _, {
		$params: value: data: "charts.json": "[{\"chart\":\"render\",\"release\":\"render\",\"repo\":\"https://charts.example\",\"version\":\"1.2.3\",\"crds\":true},{\"chart\":\"render-other\",\"release\":\"render-other\",\"repo\":\"https://other.example\",\"version\":\"0.1.0\",\"crds\":true},{\"chart\":\"oci://other.example/charts/render-oci\",\"release\":\"render-oci\",\"repo\":\"\",\"version\":\"0.2.0\",\"crds\":true}]"
	}, _]
}

// The step runs again while the Job stamps, and finds fewer CRDs left each time: the Job must be the one it applied
// first, as a Job's pod template can't change and a second Job would race the first.
_progress: _owners & {
	parameter: {
		repoURL: "https://charts.example"
		charts: [{name: "progress", source: "progress", release: "progress", version: "1.2.3", values: {}, crds: true}]
	}
	expect: calls: "vela/kube": "#Apply": [_, _, _, _, {$params: value: metadata: name: "two-charts-adopt-crds-\(_progressJob)"}]
}
// The name both cases share: it changes with the charts and their values, never with the CRDs left.
_progressJob: "790fee714d"

"the stamp Job keeps its name before the stamping": test.#WorkflowStepExec & _progress & {
	resources: [(#ArgoManaged & {_plural: "nuts"}).out, (#ArgoManaged & {_plural: "washers"}).out]
}

"the stamp Job keeps its name once some CRDs are stamped": test.#WorkflowStepExec & _progress & {
	resources: [(#ArgoManaged & {_plural: "rivets"}).out, (#ArgoManaged & {_plural: "pins", _annotations: "meta.helm.sh/release-name": "progress"}).out]
}

// With crdNames, owners reads the addon's own CRDs by name and lists no CRDs: a list reads every CRD in the cluster, each
// schema in full. Every CRD the cases above left, Argo CD's included, is there to be ignored.
_named: _owners & {
	parameter: {
		repoURL: "https://charts.example"
		charts: [{name: "named", source: "named", release: "named", version: "1.2.3", values: {}, crds: true}]
		crdNames: *["axles.demo.example", "hubs.demo.example", "spokes.demo.example"] | [...string]
	}
}

"owners with crdNames reads those CRDs by name, lists none, and stamps only those of them Argo CD left": test.#WorkflowStepExec & _named & {
	// hubs is not on the cluster; frames is Argo CD's but not named.
	resources: [
		(#ArgoTracked & {_plural: "axles", _app: "named"}).out,
		(#ArgoManaged & {_plural: "spokes"}).out,
		(#ArgoTracked & {_plural: "frames", _app: "named"}).out,
	]
	expect: {
		phase:   "running"
		message: "stamping the CRDs Argo CD left for Helm to take into the releases: axles.demo.example (named), spokes.demo.example (if a chart renders it)"
		calls: "vela/kube": {
			// The owners lists alone, no CustomResourceDefinition list.
			"#List": [{$params: resource: kind: "Application"}, {$params: resource: kind: "HelmRelease"}] @exact()
			"#Read": [
				{$params: value: {apiVersion: "apiextensions.k8s.io/v1", kind: "CustomResourceDefinition", metadata: {name: "axles.demo.example"} @exact()} @exact()},
				{$params: value: {apiVersion: "apiextensions.k8s.io/v1", kind: "CustomResourceDefinition", metadata: {name: "hubs.demo.example"} @exact()} @exact()},
				{$params: value: {apiVersion: "apiextensions.k8s.io/v1", kind: "CustomResourceDefinition", metadata: {name: "spokes.demo.example"} @exact()} @exact()},
				{$params: value: kind: "Job"},
			] @exact()
			"#Apply": [_, {
				$params: value: {kind: "ClusterRole", rules: [{resourceNames: ["axles.demo.example", "spokes.demo.example"] @exact()}]}
			}, _, {
				$params: value: {kind: "ConfigMap", data: {pairs: "axles.demo.example=named", candidates: "spokes.demo.example", ...}}
			}, _] @exact()
		}
	}
}

"owners with crdNames stamps nothing until every read has answered without an error but not found": test.#WorkflowStepExec & _named & {
	parameter: crdNames: ["axles.demo.example"]
	mocks: "vela/kube": "#Read": [{
		$params: value: {kind: "CustomResourceDefinition", metadata: name: "axles.demo.example"}
		$returns: err: "customresourcedefinitions.apiextensions.k8s.io \"axles.demo.example\" is forbidden"
	}]
	expect: {
		phase: "succeeded"
		calls: "vela/kube": {"#List": _, "#Read": [{$params: value: kind: "CustomResourceDefinition"}] @exact()} @exact()
	}
}

"owners with an empty crdNames reads no CRD, only that no stamp Job's access is left": test.#WorkflowStepExec & _named & {
	parameter: crdNames: []
	mocks: "vela/kube": "#Read": [_stampGone]
	expect: {
		phase: "succeeded"
		calls: "vela/kube": {"#List": _, "#Read": [{$params: value: kind: "ClusterRole"}] @exact()} @exact()
	}
}

"owners on flux reads no CRD by name either": test.#WorkflowStepExec & _named & {
	parameter: installWith: "flux"
	expect: calls: "vela/kube": "#Read"?: _|_
}

// record makes the migrations' record where it is missing, so the pre phase's Job has it to write to.
_record: _check & {parameter: {check: "record", installWith: "vela", charts: [], record: "demo-migrate"}}

"record makes the record on every cluster the topology places the addon on": test.#WorkflowStepExec & _record & {
	parameter: policies: ["deploy-demo"]
	mocks: "vela/multicluster": "#GetPlacementsFromTopologyPolicies": {
		$params: policies: ["deploy-demo"]
		$returns: placements: [{cluster: "local", namespace: "demo"}, {cluster: "local", namespace: "other"}]
	}
	expect: {
		phase: "succeeded"
		calls: "vela/kube": {
			"#Apply": [{$params: {
				cluster: ""
				value: {apiVersion: "v1", kind: "ConfigMap", metadata: {name: "demo-migrate", namespace: "vela-system"} @exact()} @exact()
			}}] @exact()
		}
	}
}

"record leaves a record already there as it is": test.#WorkflowStepExec & _record & {
	resources: [{apiVersion: "v1", kind: "ConfigMap", metadata: {name: "demo-migrate", namespace: "vela-system"}, data: chartVersion: "0.1.0"}]
	expect: {
		phase: "succeeded"
		calls: "vela/kube": "#Apply"?: _|_
	}
}

// handover, on a switch away from Flux or Argo CD: the installer being left lets go of the releases, leaving them
// running. A Job does it, with get and patch on the addon's own HelmReleases or Applications alone, for as long as it
// runs.
// The earlier cases' Applications made the argocd namespace.
_handover: _check & {parameter: {check: "handover", from: *"flux" | _, installWith: *"vela" | _, charts: [{name: "demo-crds", source: "demo-crds", release: "demo-crds"}, {name: "demo", source: "demo", release: "demo"}]}}
_handoverJob: =~"^two-charts-handover-[0-9a-f]{10}$"

// The Job's access: a Role and its binding in the namespace the installer keeps its objects in, for an account of its own.
#Access: {
	_namespace: string
	_rule: {...}
	out: [{
		$params: {cluster: "", value: {apiVersion: "v1", kind: "ServiceAccount", metadata: {name: "two-charts-handover", namespace: "vela-system"} @exact()} @exact()}
	}, {
		$params: {cluster: "", value: {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "Role"
			metadata: {name: "two-charts-handover", namespace: _namespace} @exact()
			rules: [_rule & {
				@exact()

				// Named objects alone, with no wildcard anywhere.
				apiGroups: [...(string & !="*")]
				resources: [...(string & !="*" & !~"/")]
				resourceNames: [_, ...(string & !="*")]
				verbs: [...("get" | "patch")]
			}] @exact()
		} @exact()
		}
	}, {
		$params: {cluster: "", value: {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "RoleBinding"
			metadata: {name: "two-charts-handover", namespace: _namespace} @exact()
			roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: "two-charts-handover"} @exact()
			subjects: [{@exact(), kind: "ServiceAccount", name: "two-charts-handover", namespace: "vela-system"}] @exact()
		} @exact()
		}
	}]
}

"handover from flux suspends the HelmReleases in a Job, whose Role may get and patch the addon's own HelmReleases alone": test.#WorkflowStepExec & _handover & {
	expect: {
		phase:   "running"
		message: "handing the charts over from flux, leaving what they installed running"
		calls: "vela/kube": {
			"#Apply": [
				for a in (#Access & {_namespace: "vela-system", _rule: {apiGroups: ["helm.toolkit.fluxcd.io"], resources: ["helmreleases"], resourceNames: ["demo-crds", "demo"], verbs: ["get", "patch"]}}).out {a},
				{$params: {cluster: "", value: {kind: "Job", metadata: {name: _handoverJob, namespace: "vela-system"}, spec: template: spec: {
					serviceAccountName: "two-charts-handover"
					containers: [{
						command: ["sh", "-c", =~#"(?s)flux\)\n.*kubectl -n vela-system patch "\$hr" "\$name" --type=merge -p '\{"spec":\{"suspend":true\}\}'"#]
						env: [{name: "FROM", value: "flux"}, {name: "NAMES", value: "demo-crds demo"}, {name: "HOME", value: "/tmp"}] @exact()
					}]
					volumes: [{name: "tmp", emptyDir: {}}] @exact()
				}}}},
			] @exact()
			"#Delete"?: _|_
			"#Patch"?:  _|_
		}
	}
}

"handover from argo stops each Application syncing and drops its finalizer, in a Job whose Role may get and patch the addon's own Applications alone": test.#WorkflowStepExec & _handover & {
	parameter: from: "argo"
	expect: calls: "vela/kube": {
		"#Apply": [
			for a in (#Access & {_namespace: "argocd", _rule: {apiGroups: ["argoproj.io"], resources: ["applications"], resourceNames: ["demo-crds", "demo"], verbs: ["get", "patch"]}}).out {a},
			{$params: value: spec: template: spec: containers: [{
				command: [_, _, =~#"(?s)argo\)\n.*kubectl -n argocd patch "\$app" "\$name" --type=merge -p '\{"spec":\{"syncPolicy":\{"automated":null\}\}\}'.*= Running.*kubectl -n argocd patch "\$app" "\$name" --type=merge -p '\{"metadata":\{"finalizers":null\}\}'"#]
				env: [{name: "FROM", value: "argo"}, ...]
			}]},
		] @exact()
	}
}

"the handover Job's script reads nothing but the HelmReleases and Applications it names": test.#WorkflowStepExec & _handover & {
	expect: calls: "vela/kube": "#Apply": [_, _, _, {$params: value: spec: template: spec: containers: [{
		command: [_, _, !~#"helm |jq |label |annotate |-f -|--all|-A\b|get [a-z]+ *$"#]
	}]}]
}

// The Job as the cluster has it, and whether its Roles and ClusterRole are still there.
#Finished: {
	_job: {...}
	_role:    *true | bool
	_cluster: *"" | string
	out: [
		{$params: {cluster: _cluster, value: kind: "Job"}, $returns: value: {kind: "Job", status: _job}},
		for k in ["Role", "ClusterRole"] {
			if _role {{$params: {cluster: _cluster, value: kind: k}, $returns: value: {kind: k}}}
			if !_role {{$params: {cluster: _cluster, value: kind: k}, $returns: err: "\(strings.ToLower(k))s.rbac.authorization.k8s.io \"two-charts-handover\" not found"}}
		},
	]
}

"once the Job has succeeded, its access goes, and the step waits for it to have gone": test.#WorkflowStepExec & _handover & {
	mocks: "vela/kube": "#Read": (#Finished & {_job: succeeded: 1}).out
	expect: {
		phase:   "running"
		message: "removing the handover Job's access, in vela-system"
		calls: "vela/kube": {
			"#Apply"?: _|_
			"#Delete": [
				{$params: {cluster: "", value: {apiVersion: "rbac.authorization.k8s.io/v1", kind: "RoleBinding", metadata: {name: "two-charts-handover", namespace: "vela-system"}}}},
				{$params: {cluster: "", value: {apiVersion: "rbac.authorization.k8s.io/v1", kind: "Role", metadata: {name: "two-charts-handover", namespace: "vela-system"}}}},
				{$params: {cluster: "", value: {apiVersion: "v1", kind: "ServiceAccount", metadata: {name: "two-charts-handover", namespace: "vela-system"}}}},
			] @contains()
		}
	}
}

"handover succeeds once the Job has, and its access has gone": test.#WorkflowStepExec & _handover & {
	mocks: "vela/kube": "#Read": (#Finished & {_job: succeeded: 1, _role: false}).out
	expect: {
		phase: "succeeded"
		calls: "vela/kube": {"#Apply"?: _|_, "#Delete"?: _|_}
	}
}

"handover takes the access away from a failed Job too": test.#WorkflowStepExec & _handover & {
	mocks: "vela/kube": "#Read": (#Finished & {_job: conditions: [{type: "Failed", status: "True", reason: "BackoffLimitExceeded"}]}).out
	expect: {
		phase: "running"
		calls: "vela/kube": {
			"#Delete": [{$params: value: kind: "RoleBinding"}, {$params: value: kind: "Role"}, {$params: value: kind: "ServiceAccount"}] @contains()
		}
	}
}

"handover fails with the Job's reason once it fails and its access has gone": test.#WorkflowStepExec & _handover & {
	mocks: "vela/kube": "#Read": (#Finished & {_job: conditions: [{type: "Failed", status: "True", reason: "BackoffLimitExceeded", message: "Job has reached the specified backoff limit"}], _role: false}).out
	expect: {
		phase:   "failed"
		message: =~"^handing the charts over from flux failed, in Job vela-system/two-charts-handover-[0-9a-f]{10}: Job has reached the specified backoff limit$"
	}
}

// An Argo CD Application of the addon's, listing what it applied: a Deployment, a ClusterRole, a custom resource, a
// Service, a CRD, two RoleBindings, the namespace Argo CD made and a hook.
#Listing: {
	_name: string
	out: {
		$params: value: {kind: "Application", metadata: name: _name}
		$returns: value: {
			kind: "Application"
			metadata: {name: _name, namespace: "argocd"}
			status: resources: [
				{group: "apps", version: "v1", kind: "Deployment", namespace: "demo", name: "demo"},
				{group: "rbac.authorization.k8s.io", version: "v1", kind: "ClusterRole", name: "demo"},
				{group: "example.com", version: "v1alpha1", kind: "Widget", namespace: "demo", name: "w"},
				{version: "v1", kind: "Service", namespace: "demo", name: "demo"},
				{group: "apiextensions.k8s.io", version: "v1", kind: "CustomResourceDefinition", name: "widgets.example.com"},
				{group: "rbac.authorization.k8s.io", version: "v1", kind: "RoleBinding", namespace: "demo", name: "demo"},
				{group: "rbac.authorization.k8s.io", version: "v1", kind: "RoleBinding", namespace: "demo", name: "demo-local"},
				{version: "v1", kind: "Namespace", name: "demo"},
				{group: "batch", version: "v1", kind: "Job", namespace: "demo", name: "demo-pre-install", hook: true},
			]
		}
	}
}

// Helm's marks for release demo, the component that takes it, and no last-applied record of the live object.
_marks: {
	labels: {"app.kubernetes.io/managed-by": "Helm", "app.oam.dev/component": "demo"} @exact()
	annotations: {"meta.helm.sh/release-name": "demo", "meta.helm.sh/release-namespace": "demo", "app.oam.dev/last-applied-configuration": "-"} @exact()
}

"from argo to vela, the controller patches nothing: the Job has marked all of it": test.#WorkflowStepExec & _handover & {
	parameter: from: "argo"
	mocks: "vela/kube": "#Read": [
		for r in (#Finished & {_job: succeeded: 1, _role: false}).out {r},
		(#Listing & {_name: "demo"}).out,
		{$params: value: {kind: "Application", metadata: name: "demo-crds"}, $returns: err: "applications.argoproj.io \"demo-crds\" not found"},
	]
	expect: {
		phase: "succeeded"
		calls: "vela/kube": {"#Patch"?: _|_, "#Apply"?: _|_}
	}
}

// What the marking Job may touch, cluster wide and by name: get and patch on what it marks, per group. Argo CD
// reports kinds, not resources, so any resource of a group by that name; roles and bindings by their own resource,
// with escalate on the roles and bind on the roles the bindings name, which relabelling them needs.
#MarkRule: {
	@exact()
	apiGroups: [string & !="*" & !="rbac.authorization.k8s.io"]
	resources: ["*"]
	resourceNames: [_, ...(string & !="*")]
	verbs: ["get", "patch"]
}
#RBACRule: {
	@exact()
	apiGroups: ["rbac.authorization.k8s.io"]
	resources: ["roles" | "clusterroles" | "rolebindings" | "clusterrolebindings"]
	resourceNames: [_, ...(string & !="*")]
	verbs: ["get", "patch", "escalate"] | ["get", "patch"] | ["bind"]
}

// The bindings as the cluster has them: demo binds a ClusterRole, demo-local a Role in its namespace.
_bindings: [
	{$params: value: {kind: "RoleBinding", metadata: {name: "demo", namespace: "demo"}}, $returns: value: {kind: "RoleBinding", roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "ClusterRole", name: "demo-view"}}},
	{$params: value: {kind: "RoleBinding", metadata: {name: "demo-local", namespace: "demo"}}, $returns: value: {kind: "RoleBinding", roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: "demo-local"}}},
]

"from argo to vela, the handover Job marks what each Application applied, roles and bindings too, by name, and the controller patches nothing": test.#WorkflowStepExec & _handover & {
	parameter: from: "argo"
	mocks: "vela/kube": {
		"#Read": [
			(#Listing & {_name: "demo"}).out,
			{$params: value: {kind: "Application", metadata: name: "demo-crds"}, $returns: err: "applications.argoproj.io \"demo-crds\" not found"},
			for b in _bindings {b},
		]
		"#Apply": [{$returns: value: {}}]
	}
	expect: {
		phase:   "running"
		message: "handing the charts over from argo, leaving what they installed running"
		calls: "vela/kube": {
			"#Patch"?: _|_
			"#Apply": [
				{$params: {cluster: "", value: {kind: "ServiceAccount", metadata: {name: "two-charts-handover", namespace: "vela-system"}}}},
				{$params: {cluster: "", value: {
					kind: "Role"
					metadata: {name: "two-charts-handover", namespace: "argocd"} @exact()
					rules: [{apiGroups: ["argoproj.io"], resources: ["applications"], resourceNames: ["demo-crds", "demo"], verbs: ["get", "patch"]}] @exact()
				}}},
				{$params: {cluster: "", value: {
					kind: "ClusterRole"
					metadata: {name: "two-charts-handover"} @exact()
					rules: [
						#MarkRule & {apiGroups: ["apps"], resourceNames: ["demo"]},
						#MarkRule & {apiGroups: ["example.com"], resourceNames: ["w"]},
						#MarkRule & {apiGroups: [""], resourceNames: ["demo"]},
						#MarkRule & {apiGroups: ["apiextensions.k8s.io"], resourceNames: ["widgets.example.com"]},
						#RBACRule & {resources: ["clusterroles"], resourceNames: ["demo"], verbs: ["get", "patch", "escalate"]},
						#RBACRule & {resources: ["rolebindings"], resourceNames: ["demo", "demo-local"], verbs: ["get", "patch"]},
						#RBACRule & {resources: ["roles"], resourceNames: ["demo-local"], verbs: ["bind"]},
						#RBACRule & {resources: ["clusterroles"], resourceNames: ["demo-view"], verbs: ["bind"]},
					] @exact()
				}}},
				{$params: {cluster: "", value: {kind: "RoleBinding", metadata: {name: "two-charts-handover", namespace: "argocd"}}}},
				{$params: {cluster: "", value: {
					kind: "ClusterRoleBinding"
					metadata: {name: "two-charts-handover"} @exact()
					roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "ClusterRole", name: "two-charts-handover"} @exact()
					subjects: [{@exact(), kind: "ServiceAccount", name: "two-charts-handover", namespace: "vela-system"}] @exact()
				}}},
				{$params: {cluster: "", value: {kind: "Job", metadata: {name: _handoverJob, namespace: "vela-system"}, spec: template: spec: {
					serviceAccountName: "two-charts-handover"
					containers: [{
						command: ["sh", "-c", =~#"(?s)argo\)\n.*finalizers.*kubectl -n argocd get "\$app" "\$name" -o json.*kubectl patch -f "\$object" --type=merge -p "\$patch" -o name"#]
						env: [{name: "FROM", value: "argo"}, {name: "NAMES", value: "demo-crds demo"}, {name: "HOME", value: "/tmp"}, {name: "NAMESPACE", value: "demo"}, {name: "RELEASES", value: "demo-crds=demo-crds demo=demo"}] @exact()
						volumeMounts: [{name: "tmp", mountPath: "/tmp"}] @exact()
					}]
					volumes: [{name: "tmp", emptyDir: {}}] @exact()
				}}}},
			] @exact()
		}
	}
}

"handover fails on a binding it can't read before anything lets go, as the Job's bind access names its role": test.#WorkflowStepExec & _handover & {
	parameter: from: "argo"
	mocks: "vela/kube": "#Read": [
		(#Listing & {_name: "demo"}).out,
		{$params: value: {kind: "Application", metadata: name: "demo-crds"}, $returns: err: "applications.argoproj.io \"demo-crds\" not found"},
		{$params: value: kind: "RoleBinding", $returns: err: "rolebindings.rbac.authorization.k8s.io is forbidden"},
	]
	expect: {
		phase:   "failed"
		message: "reading RoleBinding demo/demo to give the handover Job bind on its role: rolebindings.rbac.authorization.k8s.io is forbidden"
		calls: "vela/kube": {"#Apply"?: _|_, "#Patch"?: _|_}
	}
}

"the marking Job's script prints no object it reads, only names, and keeps a last-applied record an object has": test.#WorkflowStepExec & _handover & {
	parameter: from: "argo"
	mocks: "vela/kube": {
		"#Read": [(#Listing & {_name: "demo"}).out, {$params: value: kind: "Application", $returns: err: "applications.argoproj.io \"demo-crds\" not found"}]
		"#Apply": [{$returns: value: {}}]
	}
	expect: calls: "vela/kube": "#Apply": [_, _, _, _, _, {$params: value: spec: template: spec: containers: [{
		command: [_, _, =~#"(?s)kubectl get -f "\$object" --ignore-not-found -o name.*if index \. "app\.oam\.dev/last-applied-configuration".*"meta\.helm\.sh/release-name": \$release, "meta\.helm\.sh/release-namespace": \$namespace"# & =~#"-o json > /tmp/app\.json 2>/dev/null"# & !~#"(?s)for pair in \$RELEASES.*(-o (yaml|jsonpath)|-o json\n|-o json$|cat |echo "\$|set -x)"#]
	}]}]
}

"once the marking Job has finished, every Role, ClusterRole and binding it had goes": test.#WorkflowStepExec & _handover & {
	parameter: from: "argo"
	mocks: "vela/kube": {
		"#Read": [
			for r in (#Finished & {_job: succeeded: 1}).out {r},
			(#Listing & {_name: "demo"}).out,
			{$params: value: kind: "Application", $returns: err: "applications.argoproj.io \"demo-crds\" not found"},
		]
	}
	expect: {
		phase:   "running"
		message: "removing the handover Job's access, in argocd"
		calls: "vela/kube": {
			"#Patch"?: _|_
			"#Delete": [
				{$params: value: {kind: "RoleBinding", metadata: {name: "two-charts-handover", namespace: "argocd"}}},
				{$params: value: {kind: "ClusterRoleBinding", metadata: name: "two-charts-handover"}},
				{$params: value: {kind: "Role", metadata: {name: "two-charts-handover", namespace: "argocd"}}},
				{$params: value: {kind: "ClusterRole", metadata: name: "two-charts-handover"}},
				{$params: value: {kind: "ServiceAccount", metadata: {name: "two-charts-handover", namespace: "vela-system"}}},
			] @exact()
		}
	}
}

// Flux's HelmRelease CRD as a release serves it: from 2.5 on, it has spec.install.disableTakeOwnership.
#FluxCRD: {
	_takesOver: bool
	_version:   *"" | string
	_cluster:   *"" | string
	out: {
		$params: {cluster: _cluster, value: {apiVersion: "apiextensions.k8s.io/v1", kind: "CustomResourceDefinition", metadata: name: "helmreleases.helm.toolkit.fluxcd.io"}}
		$returns: value: {
			kind: "CustomResourceDefinition"
			metadata: {
				name: "helmreleases.helm.toolkit.fluxcd.io"
				if _version != "" {labels: "app.kubernetes.io/version": _version}
			}
			spec: versions: [
				{name: "v2beta2", schema: openAPIV3Schema: properties: spec: properties: install: properties: {}},
				{name: "v2", schema: openAPIV3Schema: properties: spec: properties: install: properties: {
					remediation: type: "object"
					if _takesOver {disableTakeOwnership: type: "boolean"}
				}},
			]
		}
	}
}

"from argo to flux, Flux takes over what Argo CD applied itself, so nothing is marked": test.#WorkflowStepExec & _handover & {
	parameter: {from: "argo", installWith: "flux"}
	mocks: "vela/kube": "#Read": [(#FluxCRD & {_takesOver: true}).out, for r in (#Finished & {_job: succeeded: 1, _role: false}).out {r}, (#Listing & {_name: "demo"}).out]
	expect: {
		phase: "succeeded"
		calls: "vela/kube": "#Patch"?: _|_
	}
}

"the step waits until every role the marking Job had reads as gone, its ClusterRole too": test.#WorkflowStepExec & _handover & {
	parameter: from: "argo"
	mocks: "vela/kube": {
		"#Read": [
			{$params: value: kind: "Job", $returns: value: {kind: "Job", status: succeeded: 1}},
			{$params: value: kind: "Role", $returns: err: "roles.rbac.authorization.k8s.io \"two-charts-handover\" not found"},
			{$params: value: kind: "ClusterRole", metadata: name: "two-charts-handover", $returns: value: kind: "ClusterRole"},
			(#Listing & {_name: "demo"}).out,
			{$params: value: kind: "Application", $returns: err: "applications.argoproj.io \"demo-crds\" not found"},
		]
	}
	expect: {
		phase:   "running"
		message: "removing the handover Job's access, in argocd"
		calls: "vela/kube": "#Delete": [_, ...]
	}
}

"handover fails on an Application it can't read before anything lets go, rather than leave it unmarked": test.#WorkflowStepExec & _handover & {
	parameter: from: "argo"
	mocks: "vela/kube": "#Read": [{$params: value: kind: "Application", $returns: err: "applications.argoproj.io is forbidden"}]
	expect: {
		phase:   "failed"
		message: =~"^reading Argo CD Application argocd/demo-crds to mark what it applied for Helm: applications.argoproj.io is forbidden$"
		calls: "vela/kube": {"#Apply"?: _|_, "#Patch"?: _|_}
	}
}

"handover runs a Job on every cluster the topology places the addon on, and waits for each": test.#WorkflowStepExec & _handover & {
	parameter: policies: ["deploy-demo"]
	mocks: {
		"vela/multicluster": "#GetPlacementsFromTopologyPolicies": {
			$params: policies: ["deploy-demo"]
			$returns: placements: [{cluster: "local", namespace: "demo"}, {cluster: "east", namespace: "demo"}, {cluster: "east", namespace: "other"}]
		}
		"vela/kube": {
			// A mock matches the first entry that unifies with the call, so the cluster named comes first.
			"#Read": [
				{$params: {cluster: "east", value: kind: "Job"}, $returns: err: "jobs.batch \"two-charts-handover\" not found"},
				for r in (#Finished & {_job: succeeded: 1, _role: false}).out {r},
			]
			"#Apply": [{$returns: value: {}}]
		}
	}
	expect: {
		phase:   "running"
		message: "handing the charts over from flux on cluster east, leaving what they installed running"
		calls: "vela/kube": {
			"#Apply": [
				for k in ["ServiceAccount", "Role", "RoleBinding", "Job"] {$params: {cluster: "east", value: kind: k}},
			] @exact()
		}
	}
}

"from argo to flux on Flux older than 2.5, handover refuses before anything lets go, naming the Flux it found": test.#WorkflowStepExec & _handover & {
	parameter: {from: "argo", installWith: "flux"}
	mocks: "vela/kube": "#Read": [(#FluxCRD & {_takesOver: false, _version: "v2.4.0"}).out]
	expect: {
		phase:   "failed"
		message: "switching from Argo CD to Flux needs Flux 2.5 or later, the first to take over what Argo CD applied, and this cluster runs Flux v2.4.0. Argo CD still runs the charts: upgrade Flux and enable the addon again, or set installWith=argo to stay on Argo CD"
		calls: "vela/kube": {"#Apply"?: _|_, "#Delete"?: _|_, "#Patch"?: _|_}
	}
}

"from argo to flux on an older Flux with no version label, handover says what it lacks": test.#WorkflowStepExec & _handover & {
	parameter: {from: "argo", installWith: "flux"}
	mocks: "vela/kube": "#Read": [(#FluxCRD & {_takesOver: false}).out]
	expect: {
		phase:   "failed"
		message: =~"needs Flux 2.5 or later, the first to take over what Argo CD applied, and this cluster runs an older one: its HelmRelease CRD has no spec.install.disableTakeOwnership\\. "
	}
}

"from argo to flux on Flux 2.5 or later, handover goes ahead": test.#WorkflowStepExec & _handover & {
	parameter: {from: "argo", installWith: "flux"}
	mocks: "vela/kube": "#Read": [(#FluxCRD & {_takesOver: true, _version: "v2.5.0"}).out]
	expect: {
		phase: "running"
		calls: "vela/kube": "#Apply": [{$params: value: kind: "ServiceAccount"}, {$params: value: kind: "Role"}, {$params: value: kind: "RoleBinding"}, {$params: value: kind: "Job"}] @exact()
	}
}

"from argo to flux, handover fails on a HelmRelease CRD it can't read": test.#WorkflowStepExec & _handover & {
	parameter: {from: "argo", installWith: "flux"}
	mocks: "vela/kube": "#Read": [{$params: value: kind: "CustomResourceDefinition", $returns: err: "customresourcedefinitions.apiextensions.k8s.io \"helmreleases.helm.toolkit.fluxcd.io\" not found"}]
	expect: {
		phase:   "failed"
		message: "switching from Argo CD to Flux needs Flux 2.5 or later, and reading its HelmRelease CRD failed: customresourcedefinitions.apiextensions.k8s.io \"helmreleases.helm.toolkit.fluxcd.io\" not found"
		calls: "vela/kube": "#Apply"?: _|_
	}
}

"from argo to flux, handover checks Flux on every cluster before any lets go": test.#WorkflowStepExec & _handover & {
	parameter: {from: "argo", installWith: "flux", policies: ["deploy-demo"]}
	mocks: {
		"vela/multicluster": "#GetPlacementsFromTopologyPolicies": {
			$params: policies: ["deploy-demo"]
			$returns: placements: [{cluster: "local", namespace: "demo"}, {cluster: "east", namespace: "demo"}]
		}
		"vela/kube": "#Read": [(#FluxCRD & {_takesOver: false, _version: "v2.3.1", _cluster: "east"}).out, (#FluxCRD & {_takesOver: true}).out]
	}
	expect: {
		phase:   "failed"
		message: =~"^switching from Argo CD to Flux needs Flux 2.5 or later on cluster east, the first to take over what Argo CD applied, and it runs Flux v2.3.1\\. "
		calls: "vela/kube": "#Apply"?: _|_
	}
}

// Helm's record of a release, as the vela installer or Flux leaves it in the release's namespace.
#HelmRecord: {
	_release:  string
	_revision: *1 | int
	out: {
		apiVersion: "v1"
		kind:       "Secret"
		type:       "helm.sh/release.v1"
		metadata: {
			name:      "sh.helm.release.v1.\(_release).v\(_revision)"
			namespace: "demo"
			labels: {owner: "helm", name: _release, status: "superseded", version: "\(_revision)"}
		}
	}
}
_records: [
	(#HelmRecord & {_release: "demo", _revision: 1}).out,
	(#HelmRecord & {_release: "demo", _revision: 2}).out,
	(#HelmRecord & {_release: "demo-crds", _revision: 4}).out,
	// Another release's record, and a Secret of the chart's own that shares the release's name label.
	(#HelmRecord & {_release: "other"}).out,
	{apiVersion: "v1", kind: "Secret", metadata: {name: "demo-tls", namespace: "demo", labels: name: "demo"}},
]
_kept: {apiVersion: "v1", kind: "Secret", metadata: namespace: "demo"}
#Gone: {
	_name: string
	out: {
		call: kube.#Read & {$params: value: {apiVersion: "v1", kind: "Secret", metadata: {name: _name, namespace: "demo"}}}
		returns: err: =~"not found"
	}
}

// Argo CD renders the charts with no release record, so one an earlier installer left would show the release in
// helm list with nothing behind it.
"ready on argo, once every chart is up, clears the Helm records of the charts' releases, and nothing else": test.#WorkflowStepExec & _argo & {
	resources: [
		for r in _records {r},
		(#MyApp & {_name: "demo-crds", _status: {health: status: "Healthy", sync: status: "Synced"}}).out,
		(#MyApp & {_name: "demo", _status: {health: status: "Healthy", sync: status: "Synced"}}).out,
	]
	expect: {
		phase: "succeeded"
		resources: [_kept & {metadata: name: "sh.helm.release.v1.other.v1"}, _kept & {metadata: name: "demo-tls"}]
		checks: {
			demo1: (#Gone & {_name: "sh.helm.release.v1.demo.v1"}).out
			demo2: (#Gone & {_name: "sh.helm.release.v1.demo.v2"}).out
			crds: (#Gone & {_name: "sh.helm.release.v1.demo-crds.v4"}).out
		}
	}
}

"ready on argo leaves the Helm records while a chart is still syncing": test.#WorkflowStepExec & _argo & {
	resources: [
		for r in _records {r},
		(#MyApp & {_name: "demo-crds", _status: {health: status: "Healthy", sync: status: "Synced"}}).out,
		(#MyApp & {_name: "demo", _status: {health: status: "Progressing", sync: status: "Synced"}}).out,
	]
	expect: {
		phase: "running"
		resources: [_kept & {metadata: name: "sh.helm.release.v1.demo.v1"}, _kept & {metadata: name: "sh.helm.release.v1.demo-crds.v4"}]
	}
}

"ready on flux leaves the Helm records, which Flux upgrades and uninstalls": test.#WorkflowStepExec & _flux & {
	resources: [
		for r in _records {r},
		(#Mine & {_name: "demo-crds", _status: {observedGeneration: 1, conditions: [_ready2]}}).out,
		(#Mine & {_name: "demo", _status: {observedGeneration: 1, conditions: [_ready2]}}).out,
	]
	expect: {
		phase: "succeeded"
		resources: [_kept & {metadata: name: "sh.helm.release.v1.demo.v1"}, _kept & {metadata: name: "sh.helm.release.v1.demo-crds.v4"}]
	}
}

_remove: _check & {parameter: {check: "remove", installWith: "vela", objects: *[
	{apiVersion: "v1", kind: "ServiceAccount", name: "two-charts-guard", namespace: "guard-test"},
	{apiVersion: "rbac.authorization.k8s.io/v1", kind: "ClusterRole", name: "two-charts-guard"},
] | [...{...}]}}

"remove deletes the objects named, namespaced and cluster-scoped": test.#WorkflowStepExec & _remove & {
	resources: [
		{apiVersion: "v1", kind: "Namespace", metadata: name: "guard-test"},
		{apiVersion: "v1", kind: "ServiceAccount", metadata: {name: "two-charts-guard", namespace: "guard-test"}},
		{apiVersion: "rbac.authorization.k8s.io/v1", kind: "ClusterRole", metadata: name: "two-charts-guard", rules: []},
	]
	expect: {
		phase: "succeeded"
		checks: {
			sa: {
				call: kube.#Read & {$params: value: {apiVersion: "v1", kind: "ServiceAccount", metadata: {name: "two-charts-guard", namespace: "guard-test"}}}
				returns: err: =~"not found"
			}
			role: {
				call: kube.#Read & {$params: value: {apiVersion: "rbac.authorization.k8s.io/v1", kind: "ClusterRole", metadata: name: "two-charts-guard"}}
				returns: err: =~"not found"
			}
		}
	}
}

"remove passes over objects already gone": test.#WorkflowStepExec & _remove & {
	expect: phase: "succeeded"
}

"remove deletes on every cluster the topology places the addon on": test.#WorkflowStepExec & _remove & {
	parameter: {policies: ["deploy-two-charts"], objects: [{apiVersion: "rbac.authorization.k8s.io/v1", kind: "ClusterRole", name: "two-charts-guard"}]}
	mocks: {
		"vela/multicluster": "#GetPlacementsFromTopologyPolicies": {$returns: placements: [{cluster: "local"}, {cluster: "spoke-eu"}]}
		"vela/kube": "#Delete": [{$params: cluster: "spoke-eu", $returns: err: "connection refused"}, {$params: cluster: ""}]
	}
	expect: {
		phase:   "failed"
		message: "removing spoke-eu/ClusterRole/two-charts-guard: connection refused"
		calls: "vela/kube": "#Delete": [{$params: cluster: ""}, {$params: cluster: "spoke-eu"}] @contains()
	}
}
