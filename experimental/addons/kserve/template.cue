package main

// The chart settings that every pod parameter maps onto, for a controller's values.
_pods: {
	if parameter.resources != _|_ {resources: *parameter.resources | _}
	if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
	if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
	if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
}

// The runtimes in kserve-runtime-configs whose images are KServe's own, and so on a mirror of its registry.
_ownRuntimes: ["sklearnserver", "xgbserver", "lgbserver", "huggingfaceserver", "pmmlserver", "paddleserver", "predictiveserver", "autogluonserver"]

_install: {
	name: "kserve"
	// KServe's CRDs name the kserve namespace in their webhook and CA injection settings, so it is fixed.
	namespace: "kserve"
	chart: {
		source:     "kserve-resources"
		repoURL:    "oci://ghcr.io/kserve/charts"
		version:    parameter.version
		minVersion: "v0.21.0"
		majors: [0]
	}
	keepCRDs: parameter.keepCRDs
	// Upstream's order: CRDs, then the controllers, then the runtimes, whose objects go through the controllers'
	// webhooks. Each parameter becomes a default, so the same key in parameter.values wins.
	charts: [{
		name: "kserve-crd"
		// The full CRDs are over the annotation limit the vela installer hits (kubevela#7782); the minimal ones
		// keep the kinds and printer columns without the OpenAPI schema. The release name stays, so switching
		// installer adopts it.
		source: [if parameter.installWith == "vela" {"kserve-crd-minimal"}, "kserve-crd"][0]
		crds: true
	}, if parameter.llm {
		name: "kserve-llmisvc-crd"
		// Both CRD charts carry ClusterStorageContainer, and the second leaves it to the release that has it.
		after: ["kserve-crd"]
		crds: true
	}, {
		name: "kserve-resources"
		after: ["kserve-crd"]
		health: [{resource: {kind: "Deployment", name: "kserve-controller-manager"}, condition: type: "Available"}]
		values: kserve: {
			controller: _pods & {
				deploymentMode: *parameter.deploymentMode | _
				gateway: {
					domain:                 *parameter.domain | _
					urlScheme:              *parameter.urlScheme | _
					disableIngressCreation: *(parameter.ingress == "none") | _
					ingressGateway: {
						enableGatewayApi: *(parameter.ingress == "gateway") | _
						if parameter.ingressClassName != _|_ {className: *parameter.ingressClassName | _}
						if parameter.gateway != _|_ {kserveGateway: *parameter.gateway | _}
					}
				}
				if parameter.imagePullSecrets != _|_ {
					// The chart writes these into the ServiceAccount as they are.
					imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _
				}
				if parameter.imageRegistry != _|_ {image: *"\(parameter.imageRegistry)/kserve/kserve-controller" | _}
			}
			if parameter.imageRegistry != _|_ {
				agent: image:   *"\(parameter.imageRegistry)/kserve/agent" | _
				router: image:  *"\(parameter.imageRegistry)/kserve/router" | _
				storage: image: *"\(parameter.imageRegistry)/kserve/storage-initializer" | _
				servingruntime: art: image: *"\(parameter.imageRegistry)/kserve/art-explainer" | _
			}
			if parameter.monitoring {
				// The chart takes these as strings.
				metricsaggregator: {enableMetricAggregation: *"true" | _, enablePrometheusScraping: *"true" | _}
			}
			if parameter.defaultResources != _|_ {
				inferenceservice: resources: *parameter.defaultResources | _
			}
			if parameter.s3 != _|_ {
				// The chart writes each into the storage initializer's config as a string, in the form KServe reads.
				storage: s3: {
					if parameter.s3.endpoint != _|_ {endpoint: *parameter.s3.endpoint | _}
					if parameter.s3.region != _|_ {region: *parameter.s3.region | _}
					if parameter.s3.useHttps != _|_ {useHttps: *[if parameter.s3.useHttps {"1"}, "0"][0] | _}
					if parameter.s3.verifySSL != _|_ {verifySSL: *[if parameter.s3.verifySSL {"1"}, "0"][0] | _}
					if parameter.s3.useVirtualBucket != _|_ {useVirtualBucket: *"\(parameter.s3.useVirtualBucket)" | _}
					if parameter.s3.useAnonymousCredential != _|_ {useAnonymousCredential: *"\(parameter.s3.useAnonymousCredential)" | _}
				}
			}
		}
	}, if parameter.llm {
		name: "kserve-llmisvc-resources"
		after: ["kserve-llmisvc-crd", "kserve-resources"]
		health: [{resource: {kind: "Deployment", name: "llmisvc-controller-manager"}, condition: type: "Available"}]
		values: kserve: {
			// kserve-resources owns the inferenceservice-config ConfigMap, the Issuer and the storage container.
			createSharedResources: *false | _
			llmisvc: controller: _pods & {
				// This chart takes the secrets' names.
				if parameter.imagePullSecrets != _|_ {imagePullSecrets: *parameter.imagePullSecrets | _}
				if parameter.imageRegistry != _|_ {image: *"\(parameter.imageRegistry)/kserve/llmisvc-controller" | _}
			}
		}
	}, if parameter.runtimes || parameter.llm {
		name: "kserve-runtime-configs"
		after: ["kserve-resources", if parameter.llm {"kserve-llmisvc-resources"}]
		values: kserve: {
			servingruntime: {
				enabled: *parameter.runtimes | _
				if parameter.imageRegistry != _|_ for r in _ownRuntimes {
					(r): image: *"\(parameter.imageRegistry)/kserve/\(r)" | _
				}
			}
			if parameter.llm {llmisvcConfigs: enabled: *true | _}
		}
	}]
}

_problems: [
	if parameter.llm && parameter.chartInstall && parameter.installWith == "vela" {
		"llm needs installWith flux or argo: with its five charts the vela installer runs past the admission check's timeout, and its rewrite of the LLMInferenceService CRDs on each reconcile empties their conversion webhook's CA bundle"
	},
	if parameter.gateway != _|_ && parameter.ingress != "gateway" {
		"gateway is used only with ingress=gateway: set that, or drop gateway"
	},
	if parameter.gateway == _|_ && parameter.ingress == "gateway" {
		"ingress=gateway needs a gateway: name it as namespace/name, such as envoy-gateway-system/kserve"
	},
	if parameter.ingressClassName != _|_ && parameter.ingress != "ingress" {
		"ingressClassName is used only with ingress=ingress: set that, or drop ingressClassName"
	},
]
// Addon templates take no errs, so a refusal is a conflict whose path is the message.
if len(_problems) > 0 {
	_refuse: "\(_problems[0])": true & false
}

_chartNames: [for c in _install.components {c.name}]

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}, _topology]
		policies: [for p in _install.policies {p}, {
			type: "topology"
			name: "deploy-kserve"
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusterLabelSelector: {}}
			}
		}, {
			// VelaUX reads the resource tree rules on the hub, wherever the models run.
			type: "topology"
			name: "deploy-kserve-hub"
			properties: clusters: ["local"]
		}, if len(_chartNames) > 0 {
			type: "override"
			name: "kserve-charts"
			properties: selector: _chartNames
		}, {
			type: "override"
			name: "kserve-hub"
			properties: selector: [_topology.name]
		}]
		workflow: steps: [if len(_chartNames) > 0 {
			name: "deploy"
			type: "deploy"
			properties: policies: ["deploy-kserve", "kserve-charts"]
		}, {
			name: "deploy-hub"
			type: "deploy"
			properties: policies: ["deploy-kserve-hub", "kserve-hub"]
		}]
	}
}
