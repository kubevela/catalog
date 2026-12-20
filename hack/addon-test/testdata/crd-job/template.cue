package main

// A chart whose CRDs come from manifests applied by the CRDs Job, as one chart or two, with or without more script,
// and with or without a component of the addon's own that the charts wait for.
_install: {
	name:      "widget"
	namespace: "widget-system"
	chart: {
		source:     "widget"
		repoURL:    "oci://registry.example.com/charts"
		version:    parameter.version
		minVersion: "1.2.0"
	}
	let Base = "\(parameter.crdsURL)/v\(parameter.version)/crds"
	crdJob: {
		urls: ["\(Base)/widgets.yaml", "\(Base)/gadgets.yaml"]
		if parameter.fieldManager != _|_ {fieldManager: parameter.fieldManager}
		if parameter.extra {
			script: """
				kubectl get crd widgets.example.com -o name >/tmp/seen
				"""
			env: [{name: "EXTRA", value: "yes"}]
			rules: [{apiGroups: ["example.com"], resources: ["widgets"], verbs: ["list"]}]
		}
	}
	if parameter.owner {chartsAfter: ["widget-owner"]}
	if !parameter.twoCharts {
		values: replicaCount: *1 | _
	}
	if parameter.twoCharts {
		charts: [{
			name: "widget"
			values: replicaCount: *1 | _
		}, {
			name: "widget-extras"
			after: ["widget"]
		}]
	}
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [
			if parameter.chartInstall && parameter.owner {
				name: "widget-owner"
				type: "k8s-objects"
				properties: objects: [{apiVersion: "rbac.authorization.k8s.io/v1", kind: "ClusterRole", metadata: name: "widget:owner", rules: []}]
			},
			for c in _install.components {c},
		]
		policies: [for p in _install.policies {p}]
	}
}
