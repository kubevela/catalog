package main

import (
	"encoding/yaml"
	"list"
)

_install: {
	name:      "kueue"
	namespace: parameter.namespace
	chart: {
		source:  "kueue"
		repoURL: "oci://registry.k8s.io/kueue/charts"
		version: parameter.version
		// 0.20 is the line Kubeflow Trainer 2.4 is tested with; _managerConfig writes its v1beta2 configuration.
		minVersion: "0.20.0"
	}
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		controllerManager: {
			replicas: *parameter.replicas | _
			if parameter.highAvailability {
				podDisruptionBudget: enabled: *true | _
			}
			if len(_featureGates) > 0 {
				featureGates: *[for k, v in _featureGates {name: k, enabled: v}] | _
			}
			if parameter.resources != _|_ {
				manager: resources: *parameter.resources | _
			}
			if parameter.priorityClassName != _|_ {
				manager: priorityClassName: *parameter.priorityClassName | _
			}
			if parameter.imageRegistry != _|_ {
				manager: image: repository: *"\(parameter.imageRegistry)/kueue/kueue" | _
			}
			if parameter.imagePullSecrets != _|_ {
				imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _
			}
			if parameter.nodeSelector != _|_ {
				nodeSelector: *parameter.nodeSelector | _
			}
			if parameter.tolerations != _|_ {
				tolerations: *parameter.tolerations | _
			}
			if parameter.affinity != _|_ {
				affinity: *parameter.affinity | _
			}
		}
		// The chart reads the webhooks' namespaceSelector out of this string too.
		managerConfig: controllerManagerConfigYaml: *yaml.Marshal(_managerConfig) | _
		if parameter.monitoring {
			enablePrometheus: *true | _
		}
		if parameter.certManager {
			enableCertManager: *true | _
		}
		if parameter.dashboard {
			enableKueueViz: *true | _
			// The chart's ingresses default on, for *.kueueviz.local hosts nobody has. Without them the dashboard is
			// reached by port-forward: the page on localhost:8080 opens its websocket to the backend on localhost:8081.
			kueueViz: {
				ingress: enabled: *false | _
				backend: {
					ingress: {
						enabled:       *false | _
						host:          *"localhost:8081" | _
						tlsSecretName: *"" | _
					}
					env: *[{name: "KUEUEVIZ_ALLOWED_ORIGINS", value: "http://localhost:8080"}] | _
				}
				frontend: ingress: enabled: *false | _
			}
		}
		if parameter.imageRegistry != _|_ || parameter.imagePullSecrets != _|_ {
			kueueViz: {
				for part in ["backend", "frontend"] {
					(part): {
						if parameter.imageRegistry != _|_ {
							image: repository: *"\(parameter.imageRegistry)/kueue/kueueviz-\(part)" | _
						}
						if parameter.imagePullSecrets != _|_ {
							imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _
						}
					}
				}
			}
		}
	}
	// The chart's CRDs carry no keep policy of their own.
	keepCRDs: parameter.keepCRDs

	if parameter.highAvailability && parameter.replicas < 2 {
		_refuse: "highAvailability needs replicas of 2 or more: a PodDisruptionBudget over one pod blocks every drain": true & false
	}
}

// The 0.20.8 chart's default manager configuration, with the designed parameters applied. Each value is a default,
// so the same key in parameter.managerConfig replaces it, and a struct there merges with the addon's.
_managerConfig: {
	apiVersion: "config.kueue.x-k8s.io/v1beta2"
	kind:       "Configuration"
	health: healthProbeBindAddress: *":8081" | _
	metrics: bindAddress:           *":8443" | _
	webhook: port:                  *9443 | _
	leaderElection: {
		leaderElect:  *true | _
		resourceName: *"c1f6bfd2.kueue.x-k8s.io" | _
	}
	controller: groupKindConcurrency: {
		"Job.batch":                     *5 | _
		Pod:                             *5 | _
		"Workload.kueue.x-k8s.io":       *10 | _
		"LocalQueue.kueue.x-k8s.io":     *5 | _
		"Cohort.kueue.x-k8s.io":         *1 | _
		"ClusterQueue.kueue.x-k8s.io":   *5 | _
		"ResourceFlavor.kueue.x-k8s.io": *1 | _
	}
	clientConnection: {
		qps:   *300 | _
		burst: *500 | _
	}
	if parameter.waitForPodsReady != _|_ {
		waitForPodsReady: {
			timeout:        *parameter.waitForPodsReady.timeout | _
			blockAdmission: *parameter.waitForPodsReady.blockAdmission | _
		}
	}
	if parameter.manageJobsWithoutQueueName {
		manageJobsWithoutQueueName: *true | _
	}

	// Kueue's webhooks fail closed, so vela-system stays out: KubeVela's own pods and Jobs never wait on Kueue.
	managedJobsNamespaceSelector: *{
		matchExpressions: [{
			key:      "kubernetes.io/metadata.name"
			operator: "NotIn"
			values: ["kube-system", parameter.namespace, "vela-system", if parameter.excludeNamespaces != _|_ for n in parameter.excludeNamespaces {n}]
		}]
	} | _
	integrations: frameworks: *parameter.integrations | _
	if parameter.fairSharing {
		fairSharing: preemptionStrategies: *["LessThanOrEqualToFinalShare", "LessThanInitialShare"] | _
	}
	if len(_transformations) > 0 {
		resources: transformations: *_transformations | _
	}
	if parameter.managerConfig != _|_ {
		parameter.managerConfig
	}
}

// Kueue admits SparkApplications only with its alpha gate on, so listing the integration turns it on; featureGates
// can still turn it off.
_featureGates: {
	if parameter.featureGates != _|_ {parameter.featureGates}
	if list.Contains(parameter.integrations, "sparkoperator.k8s.io/sparkapplication") {
		SparkApplicationIntegration: *true | bool
	}
}

_transformations: [
	// HAMi asks per vGPU; Kueue's quota counts the total, as Kueue's "Using HAMi" page configures it.
	if parameter.hamiQuotas for r in ["gpucores", "gpumem"] {
		input:      "nvidia.com/\(r)"
		strategy:   "Replace"
		multiplyBy: "nvidia.com/gpu"
		outputs: "nvidia.com/total-\(r)": "1"
	},
	if parameter.resourceTransformations != _|_ for t in parameter.resourceTransformations {t},
]

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}, _resourceTopology]
		policies: [for p in _install.policies {p}, {
			type: "topology"
			name: "deploy-kueue"
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusterLabelSelector: {}}
			}
		}]
	}
}
