package main

import (
	"strconv"
	"strings"
)

// _mm is the version's major and minor, where it has them.
_mm: [if parameter.version =~ "^[0-9]+\\.[0-9]+\\." {[for x in strings.Split(parameter.version, ".")[0:2] {strconv.Atoi(x)}]}, [0, 0]][0]
_minor: "\(_mm[0]).\(_mm[1])"
// The JobSet release each Trainer minor this addon knows bundles as its subchart, whose CRD the Job applies.
_jobSetVersions: "2.4": "v0.13.0"
_newer: _mm[0] > 2 || (_mm[0] == 2 && _mm[1] > 4)
// A minor the addon doesn't list takes 2.4's JobSet, so the URLs build while the version is refused.
_jobSet: [if _jobSetVersions[_minor] != _|_ {_jobSetVersions[_minor]}, _jobSetVersions["2.4"]][0]
_crdsBase: strings.TrimSuffix(parameter.crdsURL, "/")

// Each built-in runtime the chart's installer applies, by the value that switches it on.
_on: {for r in parameter.runtimes {(r): true}}
let On = {
	for r in ["torch-distributed", "deepspeed-distributed", "mlx-distributed", "jax-distributed", "xgboost-distributed", "torchtune-llama3.2-1b", "torchtune-llama3.2-3b", "torchtune-qwen2.5-1.5b"] {
		(r): _on[r] != _|_
	}
}
_registry: [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, ""][0]
_pullSecrets: [if parameter.imagePullSecrets != _|_ {[for n in parameter.imagePullSecrets {name: n}]}, []][0]

// The pod settings both controllers take, as each chart writes them.
_pods: {
	if parameter.resources != _|_ {resources: *parameter.resources | _}
	if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
	if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
	if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
}

_install: {
	name:      "kubeflow-trainer"
	namespace: parameter.namespace
	chart: {
		source:  "kubeflow-trainer"
		repoURL: "oci://ghcr.io/kubeflow/charts"
		version: parameter.version
		// The oldest chart taking the values this addon writes (the cert-management and runtime installer values are
		// 2.4's), and the oldest whose CRD files the addon lists.
		minVersion: "2.4.0"
		majors: [2]
	}
	// The chart's CRDs never install: the CRDs Job applies Trainer's from the release, and JobSet's from the release
	// the chart bundles, on every installer.
	crdJob: urls: [
		for c in ["trainjobs", "clustertrainingruntimes", "trainingruntimes", "optimizationjobs"] {
			"\(_crdsBase)/kubeflow/trainer/v\(parameter.version)/manifests/base/crds/trainer.kubeflow.org_\(c).yaml"
		},
		if parameter.jobSet == "bundled" {
			"\(_crdsBase)/kubernetes-sigs/jobset/\(_jobSet)/config/components/crd/bases/jobset.x-k8s.io_jobsets.yaml"
		},
	]
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		crds: enabled: *false | _
		image: {
			if _registry != "" {registry: *_registry | _}
			if parameter.imagePullSecrets != _|_ {pullSecrets: *_pullSecrets | _}
		}
		manager: _pods & {
			replicas: *parameter.replicas | _
			// Trainer looks for Volcano's PodGroup CRD once, at start: a change of choice restarts the manager.
			podAnnotations: "kubeflow-trainer.addons.oam.dev/gang-scheduling": *parameter.gangScheduling | _
			if parameter.featureGates != _|_ {config: featureGates: *parameter.featureGates | _}
		}
		jobset: {
			install: *(parameter.jobSet == "bundled") | _
			controller: _pods & {
				replicas: *parameter.replicas | _
				podDisruptionBudget: enabled: *parameter.highAvailability | _
			}
			if _registry != "" || parameter.imagePullSecrets != _|_ {
				image: {
					if _registry != "" {repository: *"\(_registry)/jobset/jobset" | _}
					if parameter.imagePullSecrets != _|_ {pullSecrets: *_pullSecrets | _}
				}
			}
		}
		prometheus: enabled: *parameter.monitoring | _
		runtimes: {
			torchDistributed: enabled:     *On["torch-distributed"] | _
			deepspeedDistributed: enabled: *On["deepspeed-distributed"] | _
			mlxDistributed: enabled:       *On["mlx-distributed"] | _
			jaxDistributed: enabled:       *On["jax-distributed"] | _
			xgboostDistributed: enabled:   *On["xgboost-distributed"] | _
			torchtuneDistributed: {
				llama3_2_1B: enabled:  *On["torchtune-llama3.2-1b"] | _
				llama3_2_3B: enabled:  *On["torchtune-llama3.2-3b"] | _
				qwen2_5_1_5B: enabled: *On["torchtune-qwen2.5-1.5b"] | _
			}
			if _registry != "" || parameter.imagePullSecrets != _|_ {
				installer: {
					if _registry != "" {image: registry: *_registry | _}
					if parameter.imagePullSecrets != _|_ {imagePullSecrets: *_pullSecrets | _}
				}
			}
			if _registry != "" {
				deepspeedDistributed: image: registry: *_registry | _
				mlxDistributed: image: registry:       *_registry | _
				xgboostDistributed: image: registry:   *_registry | _
				torchtuneDistributed: image: registry: *_registry | _
			}
		}
	}
}

// The chart has no PodDisruptionBudget for Trainer's manager, so the addon adds one.
_pdb: {
	name: "kubeflow-trainer-pdb"
	type: "k8s-objects"
	dependsOn: [_install.name]
	properties: objects: [{
		apiVersion: "policy/v1"
		kind:       "PodDisruptionBudget"
		metadata: {name: "kubeflow-trainer-controller-manager", namespace: parameter.namespace}
		spec: {
			minAvailable: 1
			selector: matchLabels: {
				"app.kubernetes.io/name":      "kubeflow-trainer"
				"app.kubernetes.io/part-of":   "kubeflow"
				"app.kubernetes.io/component": "manager"
			}
		}
	}]
}

if parameter.highAvailability && parameter.replicas < 2 {
	_refuseHA: "highAvailability needs replicas of 2 or more: a PodDisruptionBudget over one pod blocks every drain": true & false
}

// A minor the addon doesn't list may ship other CRD files, bundle another JobSet, or take other values.
if parameter.chartInstall if _newer {
	_refuseNewer: "Kubeflow Trainer \(parameter.version) is newer than this addon knows: it applies the CRDs of Trainer 2.4 only. Upgrade the addon for a later Trainer": true & false
}

// The data cache's LeaderWorkerSet CRD is in its subchart's crds/, which no installer applies beside the CRDs Job.
if parameter.values != _|_ if parameter.values.dataCache != _|_ if parameter.values.dataCache.enabled != _|_ if parameter.values.dataCache.enabled == true {
	_refuseDataCache: "the data cache needs LeaderWorkerSet's CRD, which this addon doesn't apply: leave values.dataCache.enabled off": true & false
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [
			for c in _install.components {c},
			if parameter.chartInstall && parameter.highAvailability {_pdb},
		]
		policies: [for p in _install.policies {p}, {
			type: "topology"
			name: "deploy-kubeflow-trainer"
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusterLabelSelector: {}}
			}
		}]
	}
}
