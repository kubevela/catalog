import "vela/test"

// No component installs the chart.
_noChart: spec: components: [{type: "helmchart"}] @contains() @not()

// The webhooks' and the controller's selector: every namespace but the system ones.
_selector: "managedJobsNamespaceSelector:\n  matchExpressions:\n    - key: kubernetes.io/metadata.name\n      operator: NotIn\n      values:\n        - kube-system\n        - kueue-system\n        - vela-system\n"

// The identity a crate install stamps on each of the kueue crate's v1alpha1 definitions, which Applications name as
// kueue/v1alpha1/<name>.
_crate: {
	kind:  string
	_name: string
	metadata: {
		name: "kueue-v1alpha1-\(_name)"
		labels: {
			"definition.oam.dev/crate":             "kueue"
			"definition.oam.dev/crate-api-version": "v1alpha1"
			"definition.oam.dev/name":              _name
		}
		annotations: "definition.oam.dev/crate-full-name": "kueue-v1alpha1-\(_name)"
	}
	spec: {crate: "kueue", apiVersion: "v1alpha1"}
}

// The crate's install: an Application holding the v1alpha1 line's definitions.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-kueue"
	spec: components: [{
		name: "kueue-v1alpha1-defs"
		properties: objects: [
			_crate & {kind: "ComponentDefinition", _name: "local-queue"},
			_crate & {kind: "ComponentDefinition", _name: "multikueue"},
			_crate & {kind: "ComponentDefinition", _name: "priority-class"},
			_crate & {kind: "SourceDefinition", _name: "queue-status"},
			_crate & {kind: "ComponentDefinition", _name: "queue"},
			_crate & {kind: "TraitDefinition", _name: "queued"},
		]
	}]
}]

"installs the pinned chart from its OCI repository": test.#AddonRender & {
	addon: ".."
	expect: {
		components: kueue: {
			type: "helmchart"
			properties: {
				// One reference: the helmchart component reads a repoURL as an HTTP repository's index.
				chart: {source: "oci://registry.k8s.io/kueue/charts/kueue", version: "0.21.2", repoURL?: _|_}
				release: {name: "kueue", namespace: "kueue-system"}
				values: {
					controllerManager: replicas:                1
					managerConfig: controllerManagerConfigYaml: =~"^apiVersion: config.kueue.x-k8s.io/v1beta2\nkind: Configuration\n"
				}
			}
		}
		// The crate component is named for the crate Application it holds.
		components: "crate-kueue": _crateDefs
		// The shared install's check step alone.
		definitions: {WorkflowStepDefinition: "kueue-install-check": _} @exact()
	}
}

"the manager config is the chart's own, with every namespace but the system ones managed": test.#AddonRender & {
	addon: ".."
	expect: components: kueue: properties: values: managerConfig: controllerManagerConfigYaml: """
		apiVersion: config.kueue.x-k8s.io/v1beta2
		kind: Configuration
		health:
		  healthProbeBindAddress: :8081
		metrics:
		  bindAddress: :8443
		webhook:
		  port: 9443
		leaderElection:
		  leaderElect: true
		  resourceName: c1f6bfd2.kueue.x-k8s.io
		controller:
		  groupKindConcurrency:
		    Job.batch: 5
		    Pod: 5
		    Workload.kueue.x-k8s.io: 10
		    LocalQueue.kueue.x-k8s.io: 5
		    Cohort.kueue.x-k8s.io: 1
		    ClusterQueue.kueue.x-k8s.io: 5
		    ResourceFlavor.kueue.x-k8s.io: 1
		clientConnection:
		  qps: 300
		  burst: 500
		managedJobsNamespaceSelector:
		  matchExpressions:
		    - key: kubernetes.io/metadata.name
		      operator: NotIn
		      values:
		        - kube-system
		        - kueue-system
		        - vela-system
		integrations:
		  frameworks:
		    - batch/job
		    - kubeflow.org/mpijob
		    - ray.io/rayjob
		    - ray.io/rayservice
		    - ray.io/raycluster
		    - jobset.x-k8s.io/jobset
		    - workload.codeflare.dev/appwrapper
		    - trainer.kubeflow.org/trainjob
		    - pod
		    - deployment
		    - statefulset
		    - leaderworkerset.x-k8s.io/leaderworkerset

		"""
}

"ships the resource tree rule that puts a workload's Workload under it": test.#AddonRender & {
	addon: ".."
	expect: components: "kueue-resource-topology": {
		type: "k8s-objects"
		properties: objects: [{
			kind: "ConfigMap"
			metadata: {
				namespace: "vela-system"
				labels: {"rules.oam.dev/resources": "true", "rules.oam.dev/resource-format": "json"}
			}
			data: rules: =~#"\{"parentResourceType":\{"group":"batch","kind":"Job"\},"childrenResourceType":\[\{"apiVersion":"kueue.x-k8s.io/v1beta2","kind":"Workload"\}\]\}"#
		}]
	}
}

"the tree rule also covers a pod's Workload": test.#AddonRender & {
	addon: ".."
	expect: components: "kueue-resource-topology": properties: objects: [{
		data: rules: =~#"\{"parentResourceType":\{"group":"","kind":"Pod"\}"#
	}]
}

"the tree puts a Ray workload's Workload under it": test.#AddonRender & {
	addon: ".."
	expect: components: "kueue-resource-topology": properties: objects: [{
		data: rules: =~#"\{"parentResourceType":\{"group":"ray.io","kind":"RayJob"\},"childrenResourceType":\[\{"apiVersion":"kueue.x-k8s.io/v1beta2","kind":"Workload"\}\]\}"# &
		=~#"\{"parentResourceType":\{"group":"ray.io","kind":"RayCluster"\},"childrenResourceType":\[\{"apiVersion":"kueue.x-k8s.io/v1beta2","kind":"Workload"\}\]\}"# &
		=~#"\{"parentResourceType":\{"group":"ray.io","kind":"RayService"\},"childrenResourceType":\[\{"apiVersion":"kueue.x-k8s.io/v1beta2","kind":"Workload"\}\]\}"#
	}]
}

"the tree puts the Workload under every other kind Kueue can queue": test.#AddonRender & {
	addon: ".."
	expect: components: "kueue-resource-topology": properties: objects: [{
		data: rules: =~#"\{"parentResourceType":\{"group":"jobset.x-k8s.io","kind":"JobSet"\},"childrenResourceType":\[\{"apiVersion":"kueue.x-k8s.io/v1beta2","kind":"Workload"\}\]\}"# &
		=~#"\{"parentResourceType":\{"group":"kubeflow.org","kind":"MPIJob"\},"childrenResourceType":\[\{"apiVersion":"kueue.x-k8s.io/v1beta2","kind":"Workload"\}\]\}"# &
		=~#"\{"parentResourceType":\{"group":"kubeflow.org","kind":"PyTorchJob"\},"childrenResourceType":\[\{"apiVersion":"kueue.x-k8s.io/v1beta2","kind":"Workload"\}\]\}"# &
		=~#"\{"parentResourceType":\{"group":"kubeflow.org","kind":"TFJob"\},"childrenResourceType":\[\{"apiVersion":"kueue.x-k8s.io/v1beta2","kind":"Workload"\}\]\}"# &
		=~#"\{"parentResourceType":\{"group":"kubeflow.org","kind":"PaddleJob"\},"childrenResourceType":\[\{"apiVersion":"kueue.x-k8s.io/v1beta2","kind":"Workload"\}\]\}"# &
		=~#"\{"parentResourceType":\{"group":"kubeflow.org","kind":"XGBoostJob"\},"childrenResourceType":\[\{"apiVersion":"kueue.x-k8s.io/v1beta2","kind":"Workload"\}\]\}"# &
		=~#"\{"parentResourceType":\{"group":"kubeflow.org","kind":"JAXJob"\},"childrenResourceType":\[\{"apiVersion":"kueue.x-k8s.io/v1beta2","kind":"Workload"\}\]\}"# &
		=~#"\{"parentResourceType":\{"group":"trainer.kubeflow.org","kind":"TrainJob"\},"childrenResourceType":\[\{"apiVersion":"kueue.x-k8s.io/v1beta2","kind":"Workload"\}\]\}"# &
		=~#"\{"parentResourceType":\{"group":"workload.codeflare.dev","kind":"AppWrapper"\},"childrenResourceType":\[\{"apiVersion":"kueue.x-k8s.io/v1beta2","kind":"Workload"\}\]\}"# &
		=~#"\{"parentResourceType":\{"group":"leaderworkerset.x-k8s.io","kind":"LeaderWorkerSet"\},"childrenResourceType":\[\{"apiVersion":"kueue.x-k8s.io/v1beta2","kind":"Workload"\}\]\}"# &
		=~#"\{"parentResourceType":\{"group":"sparkoperator.k8s.io","kind":"SparkApplication"\},"childrenResourceType":\[\{"apiVersion":"kueue.x-k8s.io/v1beta2","kind":"Workload"\}\]\}"#
	}]
}

"deploys to every cluster unless clusters are named": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		policies: [{type: "topology", properties: clusterLabelSelector: {}}] @contains()
	}
}

"deploys to the named clusters": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["local", "edge-1"]
	expect: application: spec: {
		policies: [{type: "topology", properties: clusters: ["local", "edge-1"]}] @contains()
	}
}

"chartInstall false installs no chart, but still ships the definitions": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		application: _noChart
		components: "crate-kueue": _crateDefs
	}
}

"installWith is accepted, and installs nothing, with chartInstall false": test.#AddonRender & {
	addon: ".."
	parameter: {chartInstall: false, installWith: "flux"}
	expect: {
		application: _noChart
		components: "crate-kueue": _crateDefs
	}
}

"installWith flux reads the chart from an OCI HelmRepository": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: components: kueue: {
		type: "k8s-objects"
		properties: objects: [{
			apiVersion: "source.toolkit.fluxcd.io/v1"
			kind:       "HelmRepository"
			metadata: {name: "kueue", namespace: "vela-system"}
			spec: {url: "oci://registry.k8s.io/kueue/charts", type: "oci"}
		}, {
			apiVersion: "helm.toolkit.fluxcd.io/v2"
			kind:       "HelmRelease"
			spec: {
				releaseName:     "kueue"
				targetNamespace: "kueue-system"
				chart: spec: {chart: "kueue", version: "0.21.2"}
				values: controllerManager: replicas: 1
				// The chart ships its CRDs in templates/, which Helm's uninstall deletes without this.
				postRenderers: [{kustomize: patches: [{
					target: kind: "CustomResourceDefinition"
					patch: =~"helm.sh/resource-policy: keep"
				}]}]
			}
		}]
	}
}

"keepCRDs false installs with Flux without the keep post-renderer": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", keepCRDs: false}
	expect: components: kueue: properties: objects: [_, {spec: postRenderers?: _|_}]
}

"installWith argo renders an Argo CD Application with the values as YAML": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: components: kueue: {
		type: "k8s-objects"
		properties: objects: [{
			apiVersion: "argoproj.io/v1alpha1"
			kind:       "Application"
			spec: {
				source: {
					repoURL:        "oci://registry.k8s.io/kueue/charts/kueue"
					path:           "."
					chart?:         _|_
					targetRevision: "0.21.2"
					helm: {releaseName: "kueue", values: =~"controllerManager:\n  replicas: 1\n"}
				}
				destination: namespace: "kueue-system"
			}
		}]
	}
}

"an exact version overrides the pin": test.#AddonRender & {
	addon: ".."
	parameter: version: "0.20.3"
	expect: components: kueue: properties: chart: version: "0.20.3"
}

"refuses a range on the vela installer, which pulls an OCI chart by its exact version": test.#AddonRender & {
	addon: ".."
	parameter: version: "~0.20.0"
	expect: error:      =~"version ~0.20.0 is a range, and the vela installer pulls an OCI chart by its exact version"
}

"takes a range with installWith flux": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", version: "~0.20.0"}
	expect: components: kueue: properties: {
		objects: [{kind: "HelmRelease", spec: chart: spec: version: "~0.20.0"}] @contains()
	}
}

"refuses a range across 0.x minors, each of which can break": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", version: ">=0.20.0 <0.22.0"}
	expect: error: =~#"range ">=0.20.0 <0.22.0" has no single lower bound"#
}

"refuses a chart older than 0.20.0, the line Kubeflow Trainer 2.4 is tested with": test.#AddonRender & {
	addon: ".."
	parameter: version: "0.19.15"
	expect: error:      =~"version 0.19.15 is older than 0.20.0, the oldest this addon supports"
}

"never garbage-collects the chart's CRDs, so disabling keeps every queue": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		policies: [{
			name: "kueue-keep-crds"
			type: "garbage-collect"
			properties: rules: [{
				selector: {componentNames: ["kueue"], resourceTypes: ["CustomResourceDefinition"]}
				strategy: "never"
			}]
		}] @contains()
	}
}

"keepCRDs false lets disabling remove the CRDs": test.#AddonRender & {
	addon: ".."
	parameter: keepCRDs: false
	expect: application: spec: {
		policies: [{name: "kueue-keep-crds"}] @contains() @not()
	}
}

"the release follows the namespace, which Kueue's selector leaves alone": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "queues"
	expect: components: kueue: properties: {
		release: namespace: "queues"
		values: managerConfig: controllerManagerConfigYaml: =~"\n        - kube-system\n        - queues\n        - vela-system\n"
	}
}

"releaseName takes over an existing release": test.#AddonRender & {
	addon: ".."
	parameter: releaseName: "kueue-prod"
	expect: components: kueue: properties: release: name: "kueue-prod"
}

"replicas sets the controller's": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 3
	expect: components: kueue: properties: values: controllerManager: replicas: 3
}

"highAvailability adds the chart's PodDisruptionBudget": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, highAvailability: true}
	expect: components: kueue: properties: values: controllerManager: podDisruptionBudget: enabled: true
}

"refuses highAvailability with one replica": test.#AddonRender & {
	addon: ".."
	parameter: highAvailability: true
	expect: error:               =~"highAvailability needs replicas of 2 or more"
}

"monitoring adds the chart's ServiceMonitor": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: kueue: properties: values: enablePrometheus: true
}

"dashboard enables KueueViz with its ingresses off": test.#AddonRender & {
	addon: ".."
	parameter: dashboard: true
	expect: components: kueue: properties: values: {
		enableKueueViz: true
		kueueViz: {
			ingress: enabled: false
			backend: {
				auth: mode: "TokenReview"
				ingress: {enabled: false, host: "localhost:8081", tlsSecretName: ""}
				env: [{name: "KUEUEVIZ_ALLOWED_ORIGINS", value: "http://localhost:8080"}]
			}
			frontend: ingress: enabled: false
		}
	}
}

"certManager lets cert-manager issue Kueue's certificates": test.#AddonRender & {
	addon: ".."
	parameter: certManager: true
	expect: components: kueue: properties: values: enableCertManager: true
}

"integrations replace the frameworks Kueue manages": test.#AddonRender & {
	addon: ".."
	parameter: integrations: ["batch/job", "deployment"]
	expect: components: kueue: properties: values: managerConfig: controllerManagerConfigYaml: =~"\nintegrations:\n  frameworks:\n    - batch/job\n    - deployment\n$"
}

"refuses a framework Kueue has no integration for": test.#AddonRender & {
	addon: ".."
	parameter: integrations: ["batch/job", "apps/daemonset"]
	expect: error: =~"parameter.integrations"
}

"enforce labelled holds only workloads that name a queue": test.#AddonRender & {
	addon: ".."
	expect: components: kueue: properties: values: managerConfig: controllerManagerConfigYaml: !~"manageJobsWithoutQueueName" & !~"matchLabels"
}

"enforce namespaces holds every workload in a labelled namespace, and leaves the others alone": test.#AddonRender & {
	addon: ".."
	parameter: enforce: "namespaces"
	expect: components: kueue: properties: values: managerConfig: controllerManagerConfigYaml: =~"\nmanageJobsWithoutQueueName: true\nmanagedJobsNamespaceSelector:\n  matchLabels:\n    kueue.oam.dev/enforce: \"true\"\n  matchExpressions:\n    - key: kubernetes.io/metadata.name\n      operator: NotIn\n      values:\n        - kube-system\n        - kueue-system\n        - vela-system\n"
}

"excludeNamespaces adds to the system ones, which always stay": test.#AddonRender & {
	addon: ".."
	parameter: excludeNamespaces: ["monitoring", "argocd"]
	expect: components: kueue: properties: values: managerConfig: controllerManagerConfigYaml: =~"\n        - kube-system\n        - kueue-system\n        - vela-system\n        - monitoring\n        - argocd\n"
}

"hamiQuotas counts HAMi's per-vGPU memory and cores as totals": test.#AddonRender & {
	addon: ".."
	parameter: hamiQuotas: true
	expect: components: kueue: properties: values: managerConfig: controllerManagerConfigYaml: =~"""
		\\nresources:
		  transformations:
		    - input: nvidia.com/gpucores
		      strategy: Replace
		      multiplyBy: nvidia.com/gpu
		      outputs:
		        nvidia.com/total-gpucores: "1"
		    - input: nvidia.com/gpumem
		      strategy: Replace
		      multiplyBy: nvidia.com/gpu
		      outputs:
		        nvidia.com/total-gpumem: "1"

		"""
}

"resourceTransformations come after HAMi's": test.#AddonRender & {
	addon: ".."
	parameter: {
		hamiQuotas: true
		resourceTransformations: [{input: "nvidia.com/mig-4g.5gb", strategy: "Replace", outputs: {"example.com/accelerator-memory": "5Gi"}}]
	}
	expect: components: kueue: properties: values: managerConfig: controllerManagerConfigYaml: =~"nvidia.com/total-gpumem: \"1\"\n    - input: nvidia.com/mig-4g.5gb\n(      .*\n)*      strategy: Replace\n"
}

"a resource transformation retains its input unless told to replace it": test.#AddonRender & {
	addon: ".."
	parameter: resourceTransformations: [{input: "example.com/gpu", outputs: {"example.com/gpu-memory": "16Gi"}}]
	expect: components: kueue: properties: values: managerConfig: controllerManagerConfigYaml: =~"\nresources:\n  transformations:\n    - input: example.com/gpu\n(      .*\n)*      strategy: Retain\n"
}

"waitForPodsReady admits a gang job all or nothing": test.#AddonRender & {
	addon: ".."
	parameter: waitForPodsReady: {timeout: "10m", blockAdmission: true}
	expect: components: kueue: properties: values: managerConfig: controllerManagerConfigYaml: =~"(^|\n)waitForPodsReady:\n  timeout: 10m\n  blockAdmission: true\n"
}

"fairSharing turns on preemption by share": test.#AddonRender & {
	addon: ".."
	parameter: fairSharing: true
	expect: components: kueue: properties: values: managerConfig: controllerManagerConfigYaml: =~"(^|\n)fairSharing:\n  preemptionStrategies:\n    - LessThanOrEqualToFinalShare\n    - LessThanInitialShare\n"
}

"featureGates become the chart's list": test.#AddonRender & {
	addon: ".."
	parameter: featureGates: {PartialAdmission: true, TopologyAwareScheduling: false}
	expect: components: kueue: properties: values: controllerManager: featureGates: [
		{name: "PartialAdmission", enabled: true},
		{name: "TopologyAwareScheduling", enabled: false},
	]
}

"listing the SparkApplication integration turns on Kueue's gate for it": test.#AddonRender & {
	addon: ".."
	parameter: integrations: ["batch/job", "sparkoperator.k8s.io/sparkapplication"]
	expect: components: kueue: properties: values: controllerManager: featureGates: [
		{name: "SparkApplicationIntegration", enabled: true},
	]
}

"featureGates still win over the gate the Spark integration turns on": test.#AddonRender & {
	addon: ".."
	parameter: {
		integrations: ["batch/job", "sparkoperator.k8s.io/sparkapplication"]
		featureGates: {SparkApplicationIntegration: false, PartialAdmission: true}
	}
	expect: components: kueue: properties: values: controllerManager: featureGates: [
		{name: "SparkApplicationIntegration", enabled: false},
		{name: "PartialAdmission", enabled: true},
	] @contains()
}

"resources reach the controller": test.#AddonRender & {
	addon: ".."
	parameter: resources: requests: {cpu: "250m", memory: "256Mi"}
	expect: components: kueue: properties: values: controllerManager: manager: resources: requests: {cpu: "250m", memory: "256Mi"}
}

"placement reaches the controller": test.#AddonRender & {
	addon: ".."
	parameter: {
		nodeSelector: pool: "system"
		tolerations: [{key: "dedicated", value: "system", effect: "NoSchedule"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{
			matchExpressions: [{key: "pool", operator: "In", values: ["system"]}]
		}]
		priorityClassName: "system-cluster-critical"
	}
	expect: components: kueue: properties: values: controllerManager: {
		nodeSelector: pool: "system"
		tolerations: [{key: "dedicated", operator: "Equal", value: "system", effect: "NoSchedule"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{
			matchExpressions: [{key: "pool", operator: "In", values: ["system"]}]
		}]
		manager: priorityClassName: "system-cluster-critical"
	}
}

"refuses a toleration effect Kubernetes does not have": test.#AddonRender & {
	addon: ".."
	parameter: tolerations: [{key: "dedicated", effect: "NoRun"}]
	expect: error: =~"parameter tolerations.0.effect: .*conflicting values"
}

"pulls every image from a mirror with pull secrets": test.#AddonRender & {
	addon: ".."
	parameter: {imageRegistry: "registry.example.com", imagePullSecrets: ["mirror-creds"]}
	expect: components: kueue: properties: values: {
		controllerManager: {
			manager: image: repository: "registry.example.com/kueue/kueue"
			imagePullSecrets: [{name: "mirror-creds"}]
		}
		kueueViz: {
			backend: {image: repository: "registry.example.com/kueue/kueueviz-backend", imagePullSecrets: [{name: "mirror-creds"}]}
			frontend: {image: repository: "registry.example.com/kueue/kueueviz-frontend", imagePullSecrets: [{name: "mirror-creds"}]}
		}
	}
}

"managerConfig sets one key without replacing the configuration": test.#AddonRender & {
	addon: ".."
	parameter: managerConfig: {clientConnection: qps: 50, objectRetentionPolicies: workloads: afterFinished: "1h"}
	expect: components: kueue: properties: values: managerConfig: controllerManagerConfigYaml: =~"clientConnection:\n  qps: 50\n  burst: 500\n(.|\n)*\nobjectRetentionPolicies:\n  workloads:\n    afterFinished: 1h\n"
}

"managerConfig replaces a list the addon sets": test.#AddonRender & {
	addon: ".."
	parameter: managerConfig: integrations: frameworks: ["batch/job"]
	expect: components: kueue: properties: values: managerConfig: controllerManagerConfigYaml: =~"\nintegrations:\n  frameworks:\n    - batch/job\n$"
}

"the chart's own manager config wins outright": test.#AddonRender & {
	addon: ".."
	parameter: {hamiQuotas: true, values: managerConfig: controllerManagerConfigYaml: "apiVersion: config.kueue.x-k8s.io/v1beta2\nkind: Configuration\n"}
	expect: components: kueue: properties: values: managerConfig: controllerManagerConfigYaml: "apiVersion: config.kueue.x-k8s.io/v1beta2\nkind: Configuration\n"
}

"values override what the parameters set": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, values: controllerManager: replicas: 4}
	expect: components: kueue: properties: values: controllerManager: replicas: 4
}

"values pass a setting the addon has no parameter for": test.#AddonRender & {
	addon: ".."
	parameter: values: enableVisibilityAPF: true
	expect: components: kueue: properties: values: enableVisibilityAPF: true
}

"sends nothing for a parameter left unset, so the chart's own default applies": test.#AddonRender & {
	addon: ".."
	expect: components: kueue: properties: values: {
		enablePrometheus?:  _|_
		enableKueueViz?:    _|_
		enableCertManager?: _|_
		kueueViz?:          _|_
		controllerManager: {
			featureGates?:        _|_
			manager?:             _|_
			nodeSelector?:        _|_
			podDisruptionBudget?: _|_
		}
		managerConfig: controllerManagerConfigYaml: !~"resources:|waitForPodsReady|fairSharing|manageJobsWithoutQueueName"
	}
}

"leaves CRD updates to Flux": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: application: spec: {
		policies: [{type: "resource-update"}] @contains() @not()
	}
}

// --- carried minors and the cluster's Kubernetes ---

// The default configuration both charts write, which each carried minor's copy reproduces.
_chartConfig: """
	apiVersion: config.kueue.x-k8s.io/v1beta2
	kind: Configuration
	health:
	  healthProbeBindAddress: :8081
	metrics:
	  bindAddress: :8443
	webhook:
	  port: 9443
	leaderElection:
	  leaderElect: true
	  resourceName: c1f6bfd2.kueue.x-k8s.io
	controller:
	  groupKindConcurrency:
	    Job.batch: 5
	    Pod: 5
	    Workload.kueue.x-k8s.io: 10
	    LocalQueue.kueue.x-k8s.io: 5
	    Cohort.kueue.x-k8s.io: 1
	    ClusterQueue.kueue.x-k8s.io: 5
	    ResourceFlavor.kueue.x-k8s.io: 1
	clientConnection:
	  qps: 300
	  burst: 500

	"""

"0.21.2 writes chart 0.21.2's default configuration": test.#AddonRender & {
	addon: ".."
	expect: components: kueue: properties: values: managerConfig: controllerManagerConfigYaml: =~"^\(_chartConfig)managedJobsNamespaceSelector:"
}

"0.20.11 writes chart 0.20.11's default configuration": test.#AddonRender & {
	addon: ".."
	parameter: version: "0.20.11"
	expect: components: kueue: properties: {
		chart: version: "0.20.11"
		values: managerConfig: controllerManagerConfigYaml: =~"^\(_chartConfig)managedJobsNamespaceSelector:"
	}
}

"refuses a Kueue minor the addon carries no configuration for": test.#AddonRender & {
	addon: ".."
	parameter: version: "0.22.0"
	expect: error: =~"version 0.22.0 is not a Kueue 0.20 or 0.21 release: this addon carries the manager configuration of those two minors"
}

"refuses Kubernetes 1.33, which no Kueue release supports": test.#AddonRender & {
	addon: ".."
	facts: {vela: "v1.12.0", kubernetes: "v1.33.4"}
	expect: error: =~"addon kueue needs Kubernetes >=1.34.0; the cluster is v1.33.4"
}

"refuses Kueue 0.21 on Kubernetes 1.34, naming 0.20.11": test.#AddonRender & {
	addon: ".."
	facts: {vela: "v1.12.0", kubernetes: "v1.34.2"}
	expect: error: =~"Kueue 0.21 needs Kubernetes 1.35 or later, and this cluster runs 1.34: set version=0.20.11"
}

"takes Kueue 0.20.11 on Kubernetes 1.34": test.#AddonRender & {
	addon: ".."
	facts: {vela: "v1.12.0", kubernetes: "v1.34.2"}
	parameter: version: "0.20.11"
	expect: components: kueue: properties: chart: version: "0.20.11"
}

"takes Kueue 0.21 on Kubernetes 1.35": test.#AddonRender & {
	addon: ".."
	facts: {vela: "v1.12.0", kubernetes: "v1.35.5"}
	expect: components: kueue: properties: chart: version: "0.21.2"
}

"refuses each gate Kueue 0.21 removed": test.#AddonRender & {
	addon: ".."
	parameter: featureGates: ManagedJobsNamespaceSelectorAlwaysRespected: true
	expect: error: =~"featureGates: Kueue 0.21 removed the ManagedJobsNamespaceSelectorAlwaysRespected gate and won't start with it listed: drop it"
}

"refuses MultiKueueManagerQuotaAutomation on 0.21, even turned off": test.#AddonRender & {
	addon: ".."
	parameter: featureGates: MultiKueueManagerQuotaAutomation: false
	expect: error: =~"removed the MultiKueueManagerQuotaAutomation gate"
}

"refuses TASReplaceNodeDueToNotReadyOverFixedTime on 0.21": test.#AddonRender & {
	addon: ".."
	parameter: featureGates: TASReplaceNodeDueToNotReadyOverFixedTime: true
	expect: error: =~"removed the TASReplaceNodeDueToNotReadyOverFixedTime gate"
}

"takes the gates 0.21 removed on 0.20": test.#AddonRender & {
	addon: ".."
	parameter: {version: "0.20.11", featureGates: MultiKueueManagerQuotaAutomation: true}
	expect: components: kueue: properties: values: controllerManager: featureGates: [{name: "MultiKueueManagerQuotaAutomation", enabled: true}]
}

"takes the DisaggregatedSet integration on 0.21": test.#AddonRender & {
	addon: ".."
	parameter: integrations: ["batch/job", "disaggregatedset.x-k8s.io/disaggregatedset"]
	expect: components: kueue: properties: values: managerConfig: controllerManagerConfigYaml: =~"\n    - disaggregatedset.x-k8s.io/disaggregatedset\n"
}

"refuses the DisaggregatedSet integration on 0.20": test.#AddonRender & {
	addon: ".."
	parameter: {version: "0.20.11", integrations: ["batch/job", "disaggregatedset.x-k8s.io/disaggregatedset"]}
	expect: error: =~"integrations: disaggregatedset.x-k8s.io/disaggregatedset needs Kueue 0.21, and version is 0.20.11"
}

"networkPolicy turns on the chart's NetworkPolicies": test.#AddonRender & {
	addon: ".."
	parameter: networkPolicy: true
	expect: components: kueue: properties: values: networkPolicy: enabled: true
}

"no NetworkPolicies by default": test.#AddonRender & {
	addon: ".."
	expect: components: kueue: properties: values: networkPolicy?: _|_
}

"refuses networkPolicy on 0.20, whose chart has none": test.#AddonRender & {
	addon: ".."
	parameter: {version: "0.20.11", networkPolicy: true}
	expect: error: =~"networkPolicy needs Kueue 0.21, whose chart first ships the NetworkPolicies, and version is 0.20.11"
}

// --- the in-use guard ---

_inUseVAP: {
	_kind:   string
	_plural: string
	apiVersion: "admissionregistration.k8s.io/v1"
	kind:       "ValidatingAdmissionPolicy"
	metadata: name: "kueue-in-use-\(_plural)"
	spec: {
		failurePolicy: "Fail"
		paramKind: {apiVersion: "kueue.x-k8s.io/v1beta2", kind: _kind}
		matchConstraints: resourceRules: [{apiGroups: [""], apiVersions: ["v1"], resources: ["configmaps"], operations: ["DELETE"], resourceNames: ["kueue-in-use"]}] @exact()
		validations: [{expression: "false", messageExpression: "'\(_kind) ' + params.metadata.name + ' exists: the kueue addon is still needed: only its controller removes the finalizers on Kueue objects, and the Jobs it suspended stay suspended without it. Delete the queues, flavours and admission checks first (their Applications, or kubectl delete), then disable again'"}] @exact()
	}
}
_inUseBinding: {
	_plural: string
	kind: "ValidatingAdmissionPolicyBinding"
	metadata: name: "kueue-in-use-\(_plural)"
	spec: {
		policyName: "kueue-in-use-\(_plural)"
		validationActions: ["Deny"]
		paramRef: {selector: {}, parameterNotFoundAction: "Allow"} @exact()
		matchResources: namespaceSelector: matchLabels: "kubernetes.io/metadata.name": "kueue-system"
	}
}

"refuses the disable while any ClusterQueue, ResourceFlavor, AdmissionCheck or Topology exists": test.#AddonRender & {
	addon: ".."
	expect: components: "kueue-in-use-guard": {
		type: "k8s-objects"
		dependsOn: ["kueue"]
		properties: objects: [
			_inUseVAP & {_kind: "ClusterQueue", _plural: "clusterqueues"},
			_inUseBinding & {_plural: "clusterqueues"},
			_inUseVAP & {_kind: "ResourceFlavor", _plural: "resourceflavors"},
			_inUseBinding & {_plural: "resourceflavors"},
			_inUseVAP & {_kind: "AdmissionCheck", _plural: "admissionchecks"},
			_inUseBinding & {_plural: "admissionchecks"},
			_inUseVAP & {_kind: "Topology", _plural: "topologies"},
			_inUseBinding & {_plural: "topologies"},
		] @exact()
	}
}

"the marker goes first on disable, after its guard": test.#AddonRender & {
	addon: ".."
	expect: components: "kueue-in-use": {
		dependsOn: ["kueue-in-use-guard", "kueue"] @exact()
		properties: objects: [{kind: "ConfigMap", metadata: {name: "kueue-in-use", namespace: "kueue-system"}}]
	}
}

"disabling deletes in dependency order, so the guard outlives the marker": test.#AddonRender & {
	addon: ".."
	expect: application: spec: policies: [{type: "garbage-collect", properties: order: "dependency"}] @contains()
}

"disabling deletes in dependency order on Argo CD": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: application: spec: policies: [{type: "garbage-collect", properties: order: "dependency"}] @contains()
}

"disabling deletes in dependency order on Flux": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: application: spec: policies: [{type: "garbage-collect", properties: order: "dependency"}] @contains()
}

"the marker follows the namespace": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "queues"
	expect: components: {
		"kueue-in-use": properties: objects: [{metadata: namespace: "queues"}]
		"kueue-in-use-guard": properties: objects: [_, {spec: matchResources: namespaceSelector: matchLabels: "kubernetes.io/metadata.name": "queues"}, ...]
	}
}

"no in-use guard with chartInstall false": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: components: {
		"kueue-in-use"?:       _|_
		"kueue-in-use-guard"?: _|_
	}
}

"names every CRD the chart installs, for the owners check to read by name rather than list them all": test.#AddonRender & {
	addon: ".."
	expect: application: spec: workflow: steps: [{
		name: "install-owners"
		properties: crdNames: [
			"admissionchecks.kueue.x-k8s.io", "clusterqueues.kueue.x-k8s.io", "cohorts.kueue.x-k8s.io", "localqueues.kueue.x-k8s.io",
			"multikueueclusters.kueue.x-k8s.io", "multikueueconfigs.kueue.x-k8s.io", "provisioningrequestconfigs.kueue.x-k8s.io",
			"resourceflavors.kueue.x-k8s.io", "topologies.kueue.x-k8s.io", "workloadpriorityclasses.kueue.x-k8s.io", "workloads.kueue.x-k8s.io",
		] @exact()
	}] @contains()
}

"checks for another Kueue, deploys everything in one step, waits for Kueue, then the crate": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		workflow: steps: [
			{name: "install-owners"},
			{name: "guard"},
			{name: "guard-clean-up"},
			{name: "deploy", properties: policies: ["deploy-kueue", "kueue-install"]},
			{name: "verify"},
			{name: "verify-clean-up"},
			{name: "crate-kueue"},
		] @exact()
		policies: [{
			type: "override"
			name: "kueue-install"
			properties: selector: ["kueue", "kueue-in-use-guard", "kueue-in-use", "kueue-multikueue-credentials", "kueue-resource-topology"] @exact()
		}] @contains()
	}
}

// --- MultiKueue ---

"refuses kubeconfig workers by default, with an admission policy": test.#AddonRender & {
	addon: ".."
	expect: components: "kueue-multikueue-credentials": properties: objects: [{
		kind: "ValidatingAdmissionPolicy"
		metadata: name: "kueue-multikueue-credentials"
		spec: {
			failurePolicy: "Fail"
			matchConstraints: {
				matchPolicy: "Equivalent"
				resourceRules: [{apiGroups: ["kueue.x-k8s.io"], apiVersions: ["v1beta2"], resources: ["multikueueclusters"], operations: ["CREATE", "UPDATE"]}] @exact()
			}
			validations: [{expression: "!has(object.spec.clusterSource) || !has(object.spec.clusterSource.kubeConfig)"}]
		}
	}, {
		kind: "ValidatingAdmissionPolicyBinding"
		spec: {policyName: "kueue-multikueue-credentials", validationActions: ["Deny"]}
	}] @exact()
}

"multiKueueCredentials any leaves workers' credentials to the user": test.#AddonRender & {
	addon: ".."
	parameter: multiKueueCredentials: "any"
	expect: components: "kueue-multikueue-credentials"?: _|_
}

"multiKueue writes each access provider as an exec plugin Kueue runs": test.#AddonRender & {
	addon: ".."
	parameter: multiKueue: accessProviders: [{name: "hub-token", command: "/plugins/token", args: ["--audience", "worker"], env: AUDIENCE: "worker"}]
	expect: components: kueue: properties: values: managerConfig: controllerManagerConfigYaml: =~"\nmultiKueue:\n  clusterProfile:\n    accessProviders:\n      - name: hub-token\n        execConfig:\n          args:\n            - --audience\n            - worker\n          env:\n            - name: AUDIENCE\n              value: worker\n          apiVersion: client.authentication.k8s.io/v1\n          command: /plugins/token\n          provideClusterInfo: true\n          interactiveMode: Never\n"
}

"multiKueue's manager image replaces the chart's": test.#AddonRender & {
	addon: ".."
	parameter: {
		imageRegistry: "mirror.example.com"
		multiKueue: {
			accessProviders: [{name: "hub-token", command: "/plugins/token"}]
			managerImage: "registry.example.com:5000/kueue/kueue-clusterprofile:v0.21.2"
		}
	}
	expect: components: kueue: properties: values: controllerManager: manager: image: {repository: "registry.example.com:5000/kueue/kueue-clusterprofile", tag: "v0.21.2"} @exact()
}

"refuses a manager image without a tag": test.#AddonRender & {
	addon: ".."
	parameter: multiKueue: {
		accessProviders: [{name: "hub-token", command: "/plugins/token"}]
		managerImage: "registry.example.com/kueue/kueue-clusterprofile"
	}
	expect: error: =~"kueue-clusterprofile"
}

"refuses multiKueue without an access provider": test.#AddonRender & {
	addon: ".."
	parameter: multiKueue: accessProviders: []
	expect: error: =~"accessProviders"
}

"refuses multiKueue on 0.20": test.#AddonRender & {
	addon: ".."
	parameter: {version: "0.20.11", multiKueue: accessProviders: [{name: "hub-token", command: "/plugins/token"}]}
	expect: error: =~"multiKueue needs Kueue 0.21, the first to read ClusterProfile v1alpha2 access providers by default, and version is 0.20.11"
}

"no MultiKueue configuration by default": test.#AddonRender & {
	addon: ".."
	expect: components: kueue: properties: values: managerConfig: controllerManagerConfigYaml: !~"multiKueue"
}
