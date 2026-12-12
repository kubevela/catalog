// The shared install's check step, synced in as definitions/two-charts-install-check.cue. This file sorts first:
// vela def test's render cases leak the kinds they output into client-go's global scheme.
import "vela/test"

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
		calls: "vela/kube": "#Read": [{$params: cluster: ""}, {$params: cluster: ""}] @exact()
	}
}

// The addon's Argo CD Application for a chart, at a state Argo CD reports.
#MyApp: #App & {
	_labels: "app.oam.dev/name": "addon-two-charts"
	_status: {...}
	// The source Argo CD last compared, and last synced: the spec's, unless a case says otherwise.
	_compared: *out.spec.source | {...}
	_synced:   *_compared | {...}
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
		calls: "vela/kube": "#Apply": [{
			$params: value: {kind: "ServiceAccount", metadata: {name: "two-charts-adopt-crds", namespace: "vela-system"}}
		}, {
			// Only the CRDs it stamps, and only to read and mark them.
			$params: value: {kind: "ClusterRole", metadata: name: "two-charts-adopt-crds", rules: [{
				apiGroups: ["apiextensions.k8s.io"]
				resources: ["customresourcedefinitions"]
				resourceNames: ["gadgets.demo.example", "widgets.demo.example"]
				verbs: ["get", "patch"]
			}] @exact()}
		}, {
			$params: value: {kind: "ClusterRoleBinding", metadata: name: "two-charts-adopt-crds"}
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
	expect: {
		phase: "succeeded"
		calls: "vela/kube": {"#List": _} @exact()
	}
}

"owners on flux stamps nothing, as Flux takes over what Argo CD applied": test.#WorkflowStepExec & _owners & {
	parameter: installWith: "flux"
	resources: [(#ArgoTracked & {_plural: "pulleys"}).out]
	expect: {
		phase: "succeeded"
		calls: "vela/kube": {"#List": _} @exact()
	}
}

"owners stamps nothing while it refuses another owner": test.#WorkflowStepExec & _owners & {
	resources: [(#ArgoTracked & {_plural: "springs"}).out, (#App & {_name: "my-demo"}).out]
	expect: {
		phase: "failed"
		calls: "vela/kube": {"#List": _} @exact()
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
		calls: "vela/kube": "#Apply": [{
			$params: value: {kind: "ServiceAccount", metadata: name: "two-charts-adopt-crds"}
		}, {
			$params: value: {kind: "ClusterRole", rules: [{resourceNames: ["queues.demo.example"] @exact()}]}
		}, {
			$params: value: {kind: "ClusterRoleBinding"}
		}, {
			// The charts and their values go in as data, never through the shell.
			$params: value: {kind: "ConfigMap", metadata: {name: =~"^two-charts-adopt-crds-[0-9a-f]{10}$", namespace: "vela-system"}, data: {
				pairs:         ""
				candidates:    "queues.demo.example"
				"charts.json": "[{\"chart\":\"render-crds\",\"release\":\"render-crds\",\"repo\":\"https://charts.example\",\"version\":\"1.2.3\",\"crds\":true},{\"chart\":\"render\",\"release\":\"render\",\"repo\":\"https://charts.example\",\"version\":\"1.2.3\",\"crds\":false}]"
				"values-0.json": "{}"
				"values-1.json": "{\"greeting\":\"$(touch /tmp/owned) 'quoted'\"}"
			} @exact()}
		}, {
			$params: value: {kind: "Job", spec: template: spec: {
				containers: [{env: [{name: "NAMESPACE", value: "demo"}, {name: "HOME", value: "/tmp"}] @exact()}]
				volumes: [{name: "tmp"}, {name: "inputs", configMap: name: =~"^two-charts-adopt-crds-[0-9a-f]{10}$"}]
			}}
		}] @exact()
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
		calls: "vela/kube": "#Apply": [{$params: {
			cluster: ""
			value: {apiVersion: "v1", kind: "ConfigMap", metadata: {name: "demo-migrate", namespace: "vela-system"} @exact()} @exact()
		}}] @exact()
	}
}

"record leaves a record already there as it is": test.#WorkflowStepExec & _record & {
	resources: [{apiVersion: "v1", kind: "ConfigMap", metadata: {name: "demo-migrate", namespace: "vela-system"}, data: chartVersion: "0.1.0"}]
	expect: {
		phase: "succeeded"
		calls: "vela/kube": "#Apply"?: _|_
	}
}

// handover, on a switch of installer: the one being left lets go of the releases, leaving them running.
_handover: _check & {parameter: {check: "handover", from: *"flux" | _, installWith: *"vela" | _, charts: [{name: "demo-crds", source: "demo-crds", release: "demo-crds"}, {name: "demo", source: "demo", release: "demo"}]}}
_handoverJob: =~"^two-charts-handover-[0-9a-f]{10}$"
// Each apply answered as applied, the Job as it stands.
#Applied: {
	_job: {...}
	out: [{$params: value: kind: "Job", $returns: value: {kind: "Job", status: _job}}, {$returns: value: {}}]
}

"handover from flux suspends the HelmReleases in a Job, whose account may do that alone": test.#WorkflowStepExec & _handover & {
	expect: {
		phase:   "running"
		message: "handing the charts over from flux, leaving what they installed running"
		calls: "vela/kube": "#Apply": [{
			$params: {cluster: "", value: {kind: "ServiceAccount", metadata: {name: "two-charts-handover", namespace: "vela-system"}}}
		}, {
			$params: value: {kind: "ClusterRole", metadata: name: "two-charts-handover", rules: [
				{apiGroups: ["helm.toolkit.fluxcd.io"], resources: ["helmreleases"], verbs: ["get", "patch"]},
			] @exact()}
		}, {
			$params: value: {kind: "ClusterRoleBinding", subjects: [{kind: "ServiceAccount", name: "two-charts-handover", namespace: "vela-system"}]}
		}, {
			$params: value: {kind: "ConfigMap", metadata: {name: _handoverJob, namespace: "vela-system"}, data: {
				"charts.json": "[{\"name\":\"demo-crds\",\"release\":\"demo-crds\"},{\"name\":\"demo\",\"release\":\"demo\"}]"
			} @exact()}
		}, {
			$params: value: {kind: "Job", metadata: {name: _handoverJob, namespace: "vela-system"}, spec: template: spec: {
				serviceAccountName: "two-charts-handover"
				containers: [{
					command: ["sh", "-c", =~#"(?s)flux\)\n.*kubectl -n vela-system patch "\$hr" "\$name" --type=merge -p '\{"spec":\{"suspend":true\}\}'"#]
					env: [{name: "FROM", value: "flux"}, {name: "NAMESPACE", value: "demo"}, {name: "HOME", value: "/tmp"}] @exact()
				}]
				volumes: [{name: "tmp"}, {name: "inputs", configMap: name: _handoverJob}]
			}}
		}] @exact()
	}
}

"handover from argo stops each Application syncing, marks what it applied for Helm, then drops its finalizer": test.#WorkflowStepExec & _handover & {
	parameter: from: "argo"
	expect: calls: "vela/kube": "#Apply": [_, {
		$params: value: rules: [
			{apiGroups: ["argoproj.io"], resources: ["applications"], verbs: ["get", "patch"]},
			{apiGroups: ["*"], resources: ["*"], verbs: ["get", "list", "patch"]},
		] @exact()
	}, _, _, {
		$params: value: spec: template: spec: containers: [{
			command: [_, _, =~#"(?s)argo\)\n.*--type=merge -p '\{"spec":\{"syncPolicy":\{"automated":null\}\}\}'.*= Running.*if \(\.group // ""\) == "" then \.kind else .*kubectl label "\$@" app\.kubernetes\.io/managed-by=Helm --overwrite\n.*kubectl annotate "\$@" meta\.helm\.sh/release-name="\$release" meta\.helm\.sh/release-namespace="\$NAMESPACE" --overwrite.*-p '\{"metadata":\{"finalizers":null\}\}'"#]
			env: [{name: "FROM", value: "argo"}, ...]
		}]
	}]
}

"handover from vela takes KubeVela's marks off what each release installed, so its clean-up leaves it": test.#WorkflowStepExec & _handover & {
	parameter: {from: "vela", installWith: "argo"}
	expect: calls: "vela/kube": "#Apply": [_, {
		$params: value: rules: [{apiGroups: ["*"], resources: ["*"], verbs: ["get", "list", "patch"]}] @exact()
	}, _, _, {
		$params: value: spec: template: spec: containers: [{
			command: [_, _, =~#"(?s)vela\)\n.*helm -n "\$NAMESPACE" get manifest "\$release" \|\n\s*kubectl -n "\$NAMESPACE" label -f - owner\.oam\.dev/kind- owner\.oam\.dev/name- owner\.oam\.dev/namespace- app\.oam\.dev/name- app\.oam\.dev/namespace-"#]
		}]
	}]
}

"handover succeeds once the Job has": test.#WorkflowStepExec & _handover & {
	mocks: "vela/kube": "#Apply": (#Applied & {_job: succeeded: 1}).out
	expect: phase: "succeeded"
}

"handover fails with the Job's reason once it fails": test.#WorkflowStepExec & _handover & {
	mocks: "vela/kube": "#Apply": (#Applied & {_job: conditions: [{type: "Failed", status: "True", reason: "BackoffLimitExceeded", message: "Job has reached the specified backoff limit"}]}).out
	expect: {
		phase:   "failed"
		message: =~"^handing the charts over from flux failed, in Job vela-system/two-charts-handover-[0-9a-f]{10}: Job has reached the specified backoff limit$"
	}
}

"handover runs a Job on every cluster the topology places the addon on, and waits for each": test.#WorkflowStepExec & _handover & {
	parameter: policies: ["deploy-demo"]
	mocks: {
		"vela/multicluster": "#GetPlacementsFromTopologyPolicies": {
			$params: policies: ["deploy-demo"]
			$returns: placements: [{cluster: "local", namespace: "demo"}, {cluster: "east", namespace: "demo"}, {cluster: "east", namespace: "other"}]
		}
		"vela/kube": "#Apply": [{$params: {cluster: "", value: kind: "Job"}, $returns: value: status: succeeded: 1}, {$returns: value: {}}]
	}
	expect: {
		phase:   "running"
		message: "handing the charts over from flux on cluster east, leaving what they installed running"
		calls: "vela/kube": "#Apply": [
			for c in ["", "east"] for k in ["ServiceAccount", "ClusterRole", "ClusterRoleBinding", "ConfigMap", "Job"] {$params: {cluster: c, value: kind: k}},
		] @exact()
	}
}
