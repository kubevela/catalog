package main

import "strings"

_registry: [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, ""][0]

// The CRDs the chart leaves off by default whose kinds the crate's definitions write.
_crateCRDs: ["datadogSLOs", "datadogDashboards", "datadogAgentProfiles", "datadogGenericResources"]

_install: {
	name: "datadog-operator"
	// Fixed: the Secret holding the keys lives here on each cluster, and the DatadogAgent with it.
	namespace: "datadog"
	chart: {
		source:  "datadog-operator"
		repoURL: "https://helm.datadoghq.com"
		version: parameter.version
		// The oldest chart whose CRDs take everything the crate's definitions write: DatadogInstrumentation's apm and
		// the software_catalog_entity and slo_correction generic resource types arrive in it.
		minVersion: "2.28.0"
	}
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		replicaCount:         *parameter.replicas | _
		apiKeyExistingSecret: *parameter.credentialsSecret | _
		appKeyExistingSecret: *parameter.credentialsSecret | _
		site:                 *parameter.site | _
		if parameter.clusterName != _|_ {clusterName: *parameter.clusterName | _}
		logLevel: *parameter.logLevel | _
		// The chart watches only the operator's own namespace unless told; one empty name is every namespace.
		watchNamespaces: *[if parameter.watchNamespaces != _|_ {parameter.watchNamespaces}, [""]][0] | _
		datadogMonitor: enabled:         *parameter.apiResources.monitors | _
		datadogSLO: enabled:             *parameter.apiResources.slos | _
		datadogDashboard: enabled:       *parameter.apiResources.dashboards | _
		datadogAgentProfile: enabled:    *parameter.apiResources.agentProfiles | _
		datadogGenericResource: enabled: *parameter.apiResources.genericResources | _
		// The CRDs ship in templates/, through the datadog-crds subchart, so an upgrade updates them.
		datadogCRDs: {
			keepCrds: *parameter.keepCRDs | _
			crds: {for c in _crateCRDs {(c): *true | _}}
		}
		if parameter.resources != _|_ {resources: *parameter.resources | _}
		if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
		if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
		if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
		if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
		if _registry != "" {image: repository: *"\(_registry)/operator" | _}
		if parameter.imagePullSecrets != _|_ {imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
	}
	// Concrete, so it meets the shared default without a second one.
	keepCRDs: [if parameter.values.datadogCRDs.keepCrds != _|_ {parameter.values.datadogCRDs.keepCrds}, parameter.keepCRDs][0]
}

// KubeVela records every object it applies, the helmchart component's values and the DatadogAgent included, in the
// ResourceTracker, so keys are only ever read from the Secret people create.
_keys: [
	for k in ["apiKey", "appKey"] if parameter.values[k] != _|_ {"values.\(k)"},
	for k in ["apiKey", "appKey"] if parameter.agentSpec.global.credentials[k] != _|_ {"agentSpec.global.credentials.\(k)"},
]
if len(_keys) > 0 {
	_refuseKeys: "\(_keys[0]) would be recorded in plain text in the ResourceTracker: put the key in the Secret credentialsSecret names": true & false
}

_features: parameter.features

// The DatadogAgent the addon makes from its parameters, with agentSpec merged over it.
_agentSpec: {
	global: {
		site: *parameter.site | _
		credentials: {
			apiSecret: {secretName: *parameter.credentialsSecret | _, keyName: *"api-key" | _}
			appSecret: {secretName: *parameter.credentialsSecret | _, keyName: *"app-key" | _}
		}
		if parameter.clusterName != _|_ {clusterName: *parameter.clusterName | _}
		if _registry != "" {registry: *_registry | _}
	}
	features: {
		apm: enabled: *_features.apm | _
		logCollection: {enabled: *_features.logs | _, containerCollectAll: *_features.logs | _}
		liveProcessCollection: enabled: *_features.processes | _
		npm: enabled:                   *_features.networkMonitoring | _
		usm: enabled:                   *_features.serviceMonitoring | _
		// Workload autoscaling needs the admission controller.
		admissionController: enabled: *(_features.admissionController || _features.autoscaling) | _
		clusterChecks: enabled:       *_features.clusterChecks | _
		externalMetricsServer: {enabled: *_features.externalMetrics | _, useDatadogMetrics: *_features.externalMetrics | _}
		autoscaling: workload: enabled: *_features.autoscaling | _
	}
}
if parameter.agentSpec != _|_ {
	_agentSpec: parameter.agentSpec
}

_agent: [if parameter.chartInstall && parameter.agent {
	name: "datadog-agent"
	type: "k8s-objects"
	// The chart brings the DatadogAgent CRD and the operator that reconciles it.
	dependsOn: [_install.name]
	properties: objects: [{
		apiVersion: "datadoghq.com/v2alpha1"
		kind:       "DatadogAgent"
		metadata: {
			name:      "datadog"
			namespace: _install.namespace
			// Deleted in the foreground: it stays until the DatadogAgentInternal the operator made from it, and the
			// agents under that, are gone, so the delete order below keeps the operator until its finalizers have run.
			finalizers: ["foregroundDeletion"]
		}
		spec: _agentSpec
	}]
}]

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}, for c in _agent {c}]
		policies: [for p in _install.policies {p}, {
			// The operator removes the agents through the DatadogAgentInternal's finalizer, so it must outlive the
			// DatadogAgent, which stays until that has run.
			type: "garbage-collect"
			name: "datadog-operator-delete-order"
			properties: order: "dependency"
		}, {
			type: "topology"
			name: "deploy-datadog-operator"
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusterLabelSelector: {}}
			}
		}]
	}
}
