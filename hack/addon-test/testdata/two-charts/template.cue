package main

// A CRDs chart, then the chart that uses them, then an optional third: the shared install's multi-chart form.
// The CRDs chart's source differs on the vela installer, as KServe's minimal CRDs do; parameter.fault breaks the
// template one way per refusal of a broken addon.
_install: {
	name:      "demo"
	namespace: parameter.namespace
	chart: {
		source: [if parameter.fault == "source" {"nowhere"}, "demo"][0]
		repoURL:    "https://charts.example.com"
		version:    parameter.version
		minVersion: "1.0.0"
		majors: [1]
	}
	keepCRDs: parameter.keepCRDs
	// The CRDs the charts install, for the owners check to read by name.
	crdNames: [if parameter.fault == "crdName" {"Demos"}, "demos.demo.example.com"]
	charts: [{
		name: "demo-crds"
		source: [if parameter.installWith == "vela" {"demo-crds-minimal"}, "demo-crds"][0]
		crds: true
	}, {
		name: "demo"
		after: ["demo-crds"]
		health: [{resource: {kind: "Deployment", name: "demo-controller"}, condition: type: "Available"}]
		values: replicaCount: *parameter.replicas | _
		if parameter.fromSecret {
			valuesFrom: ["demo-values"]
			waitFor: ["demo-class"]
		}
		// Fields its controller writes into what the chart applied, which Argo CD leaves alone.
		ignoreDifferences: [{
			group: "admissionregistration.k8s.io"
			kind:  "ValidatingWebhookConfiguration"
			jqPathExpressions: [".webhooks[]?.clientConfig.caBundle"]
		}]
	}, if parameter.extra {
		name: "demo-extra"
		after: ["demo"]
		// Released on a line of its own.
		version: parameter.extraVersion
		if parameter.extraRepo != _|_ {repoURL: parameter.extraRepo}
		// Its CRDs come from the addon, not the chart.
		skipCRDs: true
		values: enabled: *true | _
	}, if parameter.fault == "after" {
		name: "demo-early"
		after: ["demo-late"]
	}, if parameter.fault == "after" {
		name: "demo-late"
	}, if parameter.fault == "duplicate" {
		name: "demo"
	}]
	if parameter.fault == "values" {
		values: replicaCount: 1
	}
	if parameter.fault == "ignore" {
		chart: ignoreDifferences: [{kind: "Secret", jsonPointers: ["/data"]}]
	}
}

// A component of the addon's own beside the charts, which the deploy step must apply too.
_class: {
	name: "demo-class"
	type: "k8s-objects"
	properties: objects: [{apiVersion: "demo.example.com/v1", kind: "DemoClass", metadata: name: "demo"}]
	// With fromSecret the demo chart waits for it instead.
	if !parameter.fromSecret {dependsOn: ["demo"]}
}

_migrate: {
	topology: "deploy-demo"
	// A changed migration, as a fix between two upgrade attempts at one version would make.
	if parameter.fault == "entry" {
		entries: "zz-changed.yaml": "kind: migration\ndescription: changed\n"
	}
	access: []
	from: major: 0
	// A takeover whose release names APIs since removed.
	if parameter.mapAPIs {
		takeover: {
			version:     "0.x"
			helmRelease: "vela-system/demo"
			release:     "demo"
			mapAPIs: [{from: "policy/v1beta1", to: "policy/v1", kinds: ["PodDisruptionBudget"]}, {
				from: "autoscaling/v2beta2"
				to:   "autoscaling/v2"
				kinds: ["HorizontalPodAutoscaler", "VerticalPodAutoscaler"]
			}, if parameter.fault == "map" {from: "policy/v1", to: "policy/v1", kinds: ["PodDisruptionBudget"]}]
		}
	}
	deploy: [for c in _install.components {c.name}, _class.name]
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}, _class, for c in _migrate.components {c}]
		if _migrate.run {
			workflow: steps: _migrate.steps
		}
		policies: [for p in _install.policies {p}, for p in _migrate.policies {p}, {
			type: "topology"
			name: "deploy-demo"
			properties: clusters: ["local"]
		}, if _keep != _|_ {
			type: "garbage-collect"
			name: "demo-keep"
			properties: rules: [_keep, {selector: {componentNames: ["demo-class"]}, strategy: "never"}]
		}]
	}
}

// A keep rule of the addon's own, as parameter.fault picks it: one that would hold the demo chart's Helm release
// records, and one that keeps only the chart's ConfigMaps.
_keep: {
	if parameter.fault == "keepChart" {selector: componentNames: ["demo"], strategy: "never"}
	if parameter.fault == "keepSecrets" {selector: resourceTypes: ["Secret"], strategy: "never"}
	if parameter.fault == "keepRecord" {selector: {componentNames: ["demo"], resourceTypes: ["Secret"], resourceNames: ["sh.helm.release.v1.demo.v1"]}, strategy: "never"}
	if parameter.fault == "" {selector: {componentNames: ["demo"], resourceTypes: ["ConfigMap"]}, strategy: "never"}
}
