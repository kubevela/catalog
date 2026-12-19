package main

import (
	"encoding/yaml"
	"list"
	"regexp"
	"strconv"
)

// Kueue's controller from its chart, then the crate's definitions. Ahead of the chart, guards refuse a Kueue this
// addon can't take over and, on 0.21, CRDs still storing v1beta1; after it, a check waits for the controller, its
// CRDs, its visibility API and its webhook. Disabling deletes kueue-in-use first, which an admission policy refuses
// while any ClusterQueue, ResourceFlavor, AdmissionCheck or Topology exists: only Kueue's controller removes their
// finalizers.
//
//   guard ◄ kueue ◄ kueue-in-use-guard ◄ kueue-in-use
//              ▲ verify (kueue-ready)

_topology: "deploy-kueue"

// The minors this addon carries a manager configuration for, as the chart's version names them.
_carried: ["20", "21"]
_minorOf: {
	v: string
	out: [if v =~ "0\\.[0-9]+" {regexp.FindSubmatch("0\\.([0-9]+)", v)[1]}, ""][0]
}
_minor: (_minorOf & {v: parameter.version}).out
// The configuration copy to write: the version's minor, or 0.21's while that minor is refused below.
_config: [if list.Contains(_carried, _minor) {_minor}, "21"][0]

// The hub's Kubernetes minor as of the last enable, upgrade or parameter change, or -1 where it isn't known.
_kube: [
	if context.cluster != _|_ if context.cluster.kubernetesVersion != _|_ {context.cluster.kubernetesVersion.minor},
	-1,
][0]

// The chart minor the previous enable or upgrade installed, or "" on a first install.
_wasMinor: [
	if context.addon != _|_ if context.addon.previousParameters != _|_ if context.addon.previousParameters.version != _|_ {
		(_minorOf & {v: "\(context.addon.previousParameters.version)"}).out
	},
	"",
][0]

// Feature gates Kueue 0.21 removed: listing one, on or off, stops the controller from starting.
_removedGates: ["ManagedJobsNamespaceSelectorAlwaysRespected", "MultiKueueManagerQuotaAutomation", "TASReplaceNodeDueToNotReadyOverFixedTime"]
_setGates: [if parameter.featureGates != _|_ {parameter.featureGates}, {}][0]

// Addon templates take no errs, so a refusal is a conflict whose path is the message; the first problem is the one
// shown.
_problems: [
	if parameter.chartInstall if !list.Contains(_carried, _minor) if _minor != "" if strconv.Atoi(_minor) > 21 {
		"version \(parameter.version) is not a Kueue 0.20 or 0.21 release: this addon carries the manager configuration of those two minors. A later minor comes with a later addon"
	},
	if parameter.chartInstall if _minor == "21" if _kube == 34 {
		"Kueue 0.21 needs Kubernetes 1.35 or later, and this cluster runs 1.34: set version=0.20.11, the newest 0.20"
	},
	if parameter.chartInstall if _wasMinor == "21" if _minor == "20" {
		"version can't go back from Kueue 0.21 to 0.20: 0.21's visibility APIService sets a caBundle that 0.20's can't take, so the API server refuses both. Stay on 0.21"
	},
	for g in _removedGates if _setGates[g] != _|_ if _config == "21" {
		"featureGates: Kueue 0.21 removed the \(g) gate and won't start with it listed: drop it"
	},
	if list.Contains(parameter.integrations, "disaggregatedset.x-k8s.io/disaggregatedset") if _config == "20" {
		"integrations: disaggregatedset.x-k8s.io/disaggregatedset needs Kueue 0.21, and version is \(parameter.version)"
	},
	if parameter.networkPolicy if _config == "20" {
		"networkPolicy needs Kueue 0.21, whose chart first ships the NetworkPolicies, and version is \(parameter.version)"
	},
	if parameter.multiKueue != _|_ if _config == "20" {
		"multiKueue needs Kueue 0.21, the first to read ClusterProfile v1alpha2 access providers by default, and version is \(parameter.version)"
	},
	if parameter.highAvailability && parameter.replicas < 2 {
		"highAvailability needs replicas of 2 or more: a PodDisruptionBudget over one pod blocks every drain"
	},
]
if len(_problems) > 0 {
	_refuse: "\(_problems[0])": true & false
}

// A manager image of the form repository:tag.
_managerImage: [
	if parameter.multiKueue != _|_ if parameter.multiKueue.managerImage != _|_ {
		let M = regexp.FindSubmatch("^(.+):([^:/]+)$", parameter.multiKueue.managerImage)
		{repository: M[1], tag: M[2]}
	},
	{},
][0]

_release: [if parameter.releaseName != _|_ {parameter.releaseName}, "kueue"][0]

_install: {
	name:      "kueue"
	namespace: parameter.namespace
	chart: {
		source:  "kueue"
		repoURL: "oci://registry.k8s.io/kueue/charts"
		version: parameter.version
		// 0.20 is the line Kubeflow Trainer 2.4 is tested with, and the oldest whose manager configuration the addon carries.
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
			if parameter.imageRegistry != _|_ if _managerImage.repository == _|_ {
				manager: image: repository: *"\(parameter.imageRegistry)/kueue/kueue" | _
			}
			// A manager image built with the ClusterProfile access plugins, which the chart has no volume to mount.
			if _managerImage.repository != _|_ {
				manager: image: {
					repository: *_managerImage.repository | _
					tag:        *_managerImage.tag | _
				}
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
		if parameter.networkPolicy {
			networkPolicy: enabled: *true | _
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
					// The dashboard shows every namespace's workloads: TokenReview makes the page ask for a bearer
					// token and lets each user see what their RBAC allows.
					auth: mode: *"TokenReview" | _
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
	topologies: [_topology]
	// The guards first; then the chart and the in-use guard, in one step.
	if !_migrate.run {
		deploySteps: [for s in _migrate.guardSteps {s}, {
			name: "deploy"
			type: "deploy"
			properties: policies: [_topology, "kueue-install"]
		}]
	}
	// The verify Job then waits for Kueue to answer.
	ready: after: [for s in _migrate.verifySteps {s}]
}

// The default manager configuration of each carried minor's chart, as its own copy: the chart replaces its defaults
// outright with the YAML the addon writes, so each minor's defaults are the addon's to keep. Each value is a default,
// so the same key in parameter.managerConfig replaces it.
_managerConfig: {
	// chart 0.20.11, templates/manager/_config.tpl
	if _config == "20" {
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
	}
	// chart 0.21.2, templates/manager/_config.tpl
	if _config == "21" {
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
	}
	if parameter.waitForPodsReady != _|_ {
		waitForPodsReady: {
			timeout:        *parameter.waitForPodsReady.timeout | _
			blockAdmission: *parameter.waitForPodsReady.blockAdmission | _
		}
	}
	// enforce namespaces holds every workload in a labelled namespace until it names a queue.
	if parameter.enforce == "namespaces" {
		manageJobsWithoutQueueName: *true | _
	}

	// Kueue's webhooks fail closed, so vela-system stays out: KubeVela's own pods and Jobs never wait on Kueue.
	managedJobsNamespaceSelector: *{
		if parameter.enforce == "namespaces" {
			matchLabels: "kueue.oam.dev/enforce": "true"
		}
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
	// MultiKueue reaches workers only through ClusterProfiles, each access provider an exec plugin in the manager's
	// image that hands Kueue a credential when it connects.
	if parameter.multiKueue != _|_ {
		multiKueue: clusterProfile: accessProviders: *[for a in parameter.multiKueue.accessProviders {
			name: a.name
			execConfig: {
				apiVersion: "client.authentication.k8s.io/v1"
				command:    a.command
				if a.args != _|_ {args: a.args}
				if a.env != _|_ {env: [for k, v in a.env {name: k, value: v}]}
				provideClusterInfo: true
				interactiveMode:    "Never"
			}
		}] | _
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

_migrate: {
	topology: _topology
	// No earlier version of this addon exists, so no upgrade migrates anything.
	from: major: 0
	access: []
	// existing-install lists Deployments in every namespace, for a Kueue controller under any name; stored-versions
	// reads Kueue's CRDs, by name.
	guard: {
		access: [
			{apiGroups: ["apps"], resources: ["deployments"], verbs: ["list"]},
			{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], resourceNames: _crdNames, verbs: ["get"]},
		]
		context: {release: _release, minor: _config, crds: _crdNames}
	}
	// kueue-ready reads the controller, its CRDs, the visibility APIService and the webhook Service's endpoints, by name.
	verify: {
		access: [
			{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["kueue-controller-manager"], verbs: ["get"]},
			{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], resourceNames: _crdNames, verbs: ["get"]},
			{apiGroups: ["apiregistration.k8s.io"], resources: ["apiservices"], resourceNames: ["v1beta2.visibility.kueue.x-k8s.io"], verbs: ["get"]},
			{apiGroups: [""], resources: ["endpoints"], resourceNames: ["kueue-webhook-service"], verbs: ["get"]},
		]
		context: crds: _crdNames
	}
	deploy: [for c in _install.components {c.name}, for c in _inUse {c.name}]
}

// The CRDs every carried minor's chart ships and Kueue serves without its alpha APIs.
_crdNames: [for n in ["admissionchecks", "clusterqueues", "cohorts", "localqueues", "multikueueclusters", "multikueueconfigs", "provisioningrequestconfigs", "resourceflavors", "topologies", "workloadpriorityclasses", "workloads"] {"\(n).kueue.x-k8s.io"}]

// _inUse refuses the disable while Kueue holds objects only its controller can finalize: an admission policy over
// deleting the marker ConfigMap, one per kind, with every object of that kind as a parameter, so it fails once per
// object found and passes when there are none. The kinds are cluster scoped: an admission policy reads its parameters
// from one namespace, and every admitted Workload belongs to a ClusterQueue. KubeVela deletes the marker first, and
// nothing it depends on until the marker is gone.
_guardName: "kueue-in-use"
_guarded: [
	{kind: "ClusterQueue", plural: "clusterqueues"},
	{kind: "ResourceFlavor", plural: "resourceflavors"},
	{kind: "AdmissionCheck", plural: "admissionchecks"},
	{kind: "Topology", plural: "topologies"},
]
// Why goes inside a CEL string in single quotes, so it holds none itself.
let Why = "the kueue addon is still needed: only its controller removes the finalizers on Kueue objects, and the Jobs it suspended stay suspended without it. Delete the queues, flavours and admission checks first (their Applications, or kubectl delete), then disable again"
_inUsePolicies: [for g in _guarded {
	let N = "\(_guardName)-\(g.plural)"
	[{
		apiVersion: "admissionregistration.k8s.io/v1"
		kind:       "ValidatingAdmissionPolicy"
		metadata: name: N
		spec: {
			failurePolicy: "Fail"
			paramKind: {apiVersion: "kueue.x-k8s.io/v1beta2", kind: g.kind}
			matchConstraints: resourceRules: [{
				apiGroups: [""]
				apiVersions: ["v1"]
				resources: ["configmaps"]
				operations: ["DELETE"]
				resourceNames: [_guardName]
			}]
			validations: [{expression: "false", messageExpression: "'\(g.kind) ' + params.metadata.name + ' exists: \(Why)'"}]
		}
	}, {
		apiVersion: "admissionregistration.k8s.io/v1"
		kind:       "ValidatingAdmissionPolicyBinding"
		metadata: name: N
		spec: {
			policyName: N
			validationActions: ["Deny"]
			paramRef: {selector: {}, parameterNotFoundAction: "Allow"}
			matchResources: namespaceSelector: matchLabels: "kubernetes.io/metadata.name": parameter.namespace
		}
	}]
}]
_inUse: [if parameter.chartInstall {
	name: "\(_guardName)-guard"
	type: "k8s-objects"
	dependsOn: [for c in _install.components {c.name}]
	properties: objects: [for p in _inUsePolicies for o in p {o}]
}, if parameter.chartInstall {
	name: _guardName
	type: "k8s-objects"
	dependsOn: ["\(_guardName)-guard", for c in _install.components {c.name}]
	properties: objects: [{
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {name: _guardName, namespace: parameter.namespace}
		data: reason: "Deleting this ConfigMap is refused while any ClusterQueue, ResourceFlavor, AdmissionCheck or Topology exists: the kueue addon's disable deletes it before the controller"
	}]
}]

// A MultiKueueCluster reading a kubeconfig, from a Secret or a path, keeps a long-lived worker credential on the
// manager; one naming a ClusterProfile gets a credential from an access provider each time it connects. The policy
// reads every request as v1beta2, converting 0.20's v1beta1.
_credentialsPolicy: [if parameter.multiKueueCredentials == "clusterProfile" {
	name: "kueue-multikueue-credentials"
	type: "k8s-objects"
	properties: objects: [{
		apiVersion: "admissionregistration.k8s.io/v1"
		kind:       "ValidatingAdmissionPolicy"
		metadata: name: "kueue-multikueue-credentials"
		spec: {
			failurePolicy: "Fail"
			matchConstraints: {
				matchPolicy: "Equivalent"
				resourceRules: [{
					apiGroups: ["kueue.x-k8s.io"]
					apiVersions: ["v1beta2"]
					resources: ["multikueueclusters"]
					operations: ["CREATE", "UPDATE"]
				}]
			}
			validations: [{
				expression:        "!has(object.spec.clusterSource) || !has(object.spec.clusterSource.kubeConfig)"
				messageExpression: "'MultiKueueCluster ' + object.metadata.name + ' reads a kubeconfig (locationType ' + (has(object.spec.clusterSource.kubeConfig.locationType) ? object.spec.clusterSource.kubeConfig.locationType : 'Secret') + '), which keeps a long-lived worker credential on the manager: set clusterSource.clusterProfileRef to a ClusterProfile instead, or enable the kueue addon with multiKueueCredentials=any'"
			}]
		}
	}, {
		apiVersion: "admissionregistration.k8s.io/v1"
		kind:       "ValidatingAdmissionPolicyBinding"
		metadata: name: "kueue-multikueue-credentials"
		spec: {
			policyName: "kueue-multikueue-credentials"
			validationActions: ["Deny"]
		}
	}]
}]

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [
			for c in _install.components {c},
			for c in _inUse {c},
			for c in _credentialsPolicy {c},
			_resourceTopology,
			for c in _migrate.components {c},
		]
		policies: [
			for p in _install.policies {p},
			for p in _migrate.policies {p},
			{
				type: "topology"
				name: _topology
				properties: {
					if parameter.clusters != _|_ {clusters: parameter.clusters}
					if parameter.clusters == _|_ {clusterLabelSelector: {}}
				}
			},
			{
				type: "override"
				name: "kueue-install"
				properties: selector: [for c in _install.components {c.name}, for c in _inUse {c.name}, for c in _credentialsPolicy {c.name}, _resourceTopology.name]
			},
		]
	}
}
