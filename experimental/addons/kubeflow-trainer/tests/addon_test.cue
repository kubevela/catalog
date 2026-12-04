import "vela/test"

// The identity a crate install stamps on each of the kubeflow-trainer crate's v1alpha1 definitions, which
// Applications name as kubeflow-trainer/v1alpha1/<name>.
_crate: {
	kind:  string
	_name: string
	metadata: {
		name: "kubeflow-trainer-v1alpha1-\(_name)"
		labels: {
			"definition.oam.dev/crate":             "kubeflow-trainer"
			"definition.oam.dev/crate-api-version": "v1alpha1"
			"definition.oam.dev/name":              _name
		}
		annotations: "definition.oam.dev/crate-full-name": "kubeflow-trainer-v1alpha1-\(_name)"
	}
	spec: {crate: "kubeflow-trainer", apiVersion: "v1alpha1"}
}

// The crate's install: an Application holding the v1alpha1 line's definitions.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-kubeflow-trainer"
	spec: components: [{
		properties: objects: [
			_crate & {kind: "ComponentDefinition", _name: "job"},
			_crate & {kind: "ComponentDefinition", _name: "runtime"},
			_crate & {kind: "WorkflowStepDefinition", _name: "wait"},
		]
	}]
}]

_raw: "https://raw.githubusercontent.com"

// The CRDs the Job applies for Trainer 2.4.0: Trainer's four from the release tag, then the JobSet release the chart
// bundles.
_trainerCRDs: "\(_raw)/kubeflow/trainer/v2.4.0/manifests/base/crds/trainer.kubeflow.org_trainjobs.yaml \(_raw)/kubeflow/trainer/v2.4.0/manifests/base/crds/trainer.kubeflow.org_clustertrainingruntimes.yaml \(_raw)/kubeflow/trainer/v2.4.0/manifests/base/crds/trainer.kubeflow.org_trainingruntimes.yaml \(_raw)/kubeflow/trainer/v2.4.0/manifests/base/crds/trainer.kubeflow.org_optimizationjobs.yaml"
_jobSetCRD: "\(_raw)/kubernetes-sigs/jobset/v0.13.0/config/components/crd/bases/jobset.x-k8s.io_jobsets.yaml"

// The Job applying the CRDs, before the chart, on every install and upgrade to a new version.
_crdsJob: {
	name: =~"^kubeflow-trainer-crds-[0-9a-f]{10}$"
	type: "task"
	dependsOn: ["kubeflow-trainer-crds-access"]
	properties: {
		image:   =~"^alpine/k8s:[0-9.]+@sha256:[0-9a-f]{64}$"
		restart: "OnFailure"
		env: [{name: "HOME", value: "/tmp"}, {name: "CRDS", value: string}, {name: "FIELD_MANAGER", value: "kubeflow-trainer-addon"}] @exact()
	}
	traits: [{type: "service-account", properties: name: "kubeflow-trainer-crds"}, {type: "json-patch"}]
}

// The values every parameter maps onto, at their defaults.
_defaults: {
	crds: enabled: false
	image: {
		registry?:    _|_
		pullSecrets?: _|_
	}
	manager: {
		replicas: 1
		podAnnotations: "kubeflow-trainer.addons.oam.dev/gang-scheduling": "none"
		resources?:    _|_
		nodeSelector?: _|_
		tolerations?:  _|_
		affinity?:     _|_
		config?: _|_
	}
	jobset: {
		install: true
		controller: {
			replicas: 1
			podDisruptionBudget: enabled: false
			resources?:    _|_
			nodeSelector?: _|_
			tolerations?:  _|_
			affinity?:     _|_
		}
		image?: _|_
	}
	prometheus: enabled: false
	runtimes: {
		torchDistributed: enabled:     true
		deepspeedDistributed: enabled: true
		mlxDistributed: enabled:       true
		jaxDistributed: enabled:       true
		xgboostDistributed: enabled:   true
		torchtuneDistributed: {
			llama3_2_1B: enabled:  false
			llama3_2_3B: enabled:  false
			qwen2_5_1_5B: enabled: false
		}
		installer?: _|_
	}
	dataCache?: _|_
}

_everywhere: {type: "topology", name: "deploy-kubeflow-trainer", properties: {clusterLabelSelector: {}, clusters?: _|_}}

"installs Trainer's OCI chart into kubeflow-system on every cluster, without its CRDs, after a Job applies them": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "kubeflow-trainer": {
			type: "helmchart"
			dependsOn: [=~"^kubeflow-trainer-crds-[0-9a-f]{10}$"] @exact()
			properties: {
				// One reference: the helmchart component reads a repoURL as an HTTP repository's index.
				chart: {source: "oci://ghcr.io/kubeflow/charts/kubeflow-trainer", version: "2.4.0", repoURL?: _|_}
				release: {name: "kubeflow-trainer", namespace: "kubeflow-system"}
				options: includeCRDs: false
				values: _defaults
			}
		}
		components: "crate-kubeflow-trainer": _crateDefs
		components: "kubeflow-trainer-pdb"?:  _|_
		application: spec: {
			components: [_crdsJob & {properties: env: [_, {value: "\(_trainerCRDs) \(_jobSetCRD)"}, _]}] @contains()
			policies: [
				_everywhere,
				{name: "kubeflow-trainer-crds-clean-up", type: "garbage-collect", properties: rules: [{selector: {componentTypes: ["task"], resourceTypes: ["Job"]}, propagation: "cascading"}]},
			] @contains()
		}
		// The crate's definitions, and the shared install's check step.
		definitions: {WorkflowStepDefinition: "kubeflow-trainer-install-check": _} @exact()
		plan: dependencies: [{name: "volcano"}] @contains() @not()
	}
}

"the CRDs Job's account may touch CustomResourceDefinitions only": test.#AddonRender & {
	addon: ".."
	expect: components: "kubeflow-trainer-crds-access": properties: {
		objects: [{
			kind: "ServiceAccount"
			metadata: {name: "kubeflow-trainer-crds", namespace: "vela-system"}
		}, {
			kind: "ClusterRole"
			rules: [{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], verbs: ["get", "list", "create", "patch", "update"]}] @exact()
		}, {
			kind: "ClusterRoleBinding"
			subjects: [{kind: "ServiceAccount", name: "kubeflow-trainer-crds", namespace: "vela-system"}]
		}] @exact()
	}
}

"jobSet existing leaves JobSet out: no controller, no CRD": test.#AddonRender & {
	addon: ".."
	parameter: jobSet: "existing"
	expect: {
		components: "kubeflow-trainer": properties: values: jobset: install: false
		application: spec: components: [_crdsJob & {properties: env: [_, {value: _trainerCRDs}, _]}] @contains()
	}
}

"crdsURL points the Job at a mirror holding both repositories' layout": test.#AddonRender & {
	addon: ".."
	parameter: crdsURL: "https://mirror.example.com/raw/"
	expect: application: spec: components: [_crdsJob & {
		properties: env: [_, {value: =~"^https://mirror\\.example\\.com/raw/kubeflow/trainer/v2\\.4\\.0/manifests/base/crds/trainer\\.kubeflow\\.org_trainjobs\\.yaml .* https://mirror\\.example\\.com/raw/kubernetes-sigs/jobset/v0\\.13\\.0/config/components/crd/bases/jobset\\.x-k8s\\.io_jobsets\\.yaml$"}, _]
	}] @contains()
}

"another 2.4 patch release fetches its own CRDs, with the same JobSet": test.#AddonRender & {
	addon: ".."
	parameter: version: "2.4.1"
	expect: {
		components: "kubeflow-trainer": properties: chart: version: "2.4.1"
		application: spec: components: [_crdsJob & {
			properties: env: [_, {value: =~"^\(_raw)/kubeflow/trainer/v2\\.4\\.1/manifests/base/crds/trainer\\.kubeflow\\.org_trainjobs\\.yaml .*/jobset/v0\\.13\\.0/"}, _]
		}] @contains()
	}
}

"refuses a release older than 2.4.0": test.#AddonRender & {
	addon: ".."
	parameter: version: "2.3.0"
	expect: error:      =~"version 2\\.3\\.0 is older than 2\\.4\\.0"
}

"refuses a minor newer than the addon knows the CRDs and JobSet of": test.#AddonRender & {
	addon: ".."
	parameter: version: "2.5.0"
	expect: error:      =~"Kubeflow Trainer 2\\.5\\.0 is newer than this addon knows: it applies the CRDs of Trainer 2\\.4 only"
}

"refuses another major": test.#AddonRender & {
	addon: ".."
	parameter: version: "3.0.0"
	expect: error:      =~"3\\.0\\.0"
}

"refuses a range on any installer, since the CRDs come from one release": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", version: "~2.4.0"}
	expect: error: =~"version ~2\\.4\\.0 is a range"
}

"runtimes picks the built-in runtimes the chart's installer applies": test.#AddonRender & {
	addon: ".."
	parameter: runtimes: ["torch-distributed", "torchtune-qwen2.5-1.5b"]
	expect: components: "kubeflow-trainer": properties: values: runtimes: {
		torchDistributed: enabled:     true
		deepspeedDistributed: enabled: false
		mlxDistributed: enabled:       false
		jaxDistributed: enabled:       false
		xgboostDistributed: enabled:   false
		torchtuneDistributed: {
			llama3_2_1B: enabled:  false
			llama3_2_3B: enabled:  false
			qwen2_5_1_5B: enabled: true
		}
	}
}

"no runtimes leaves every built-in off, and the installer with them": test.#AddonRender & {
	addon: ".."
	parameter: runtimes: []
	expect: components: "kubeflow-trainer": properties: values: runtimes: {
		torchDistributed: enabled:     false
		deepspeedDistributed: enabled: false
		mlxDistributed: enabled:       false
		jaxDistributed: enabled:       false
		xgboostDistributed: enabled:   false
	}
}

"refuses a runtime the chart doesn't ship": test.#AddonRender & {
	addon: ".."
	parameter: runtimes: ["tensorflow-distributed"]
	expect: error: =~"tensorflow-distributed"
}

"gangScheduling volcano makes the volcano addon a dependency and restarts the manager to see PodGroups": test.#AddonRender & {
	addon: ".."
	parameter: gangScheduling: "volcano"
	expect: {
		components: "kubeflow-trainer": properties: values: manager: podAnnotations: "kubeflow-trainer.addons.oam.dev/gang-scheduling": "volcano"
		plan: {
			scenarios: volcano: true
			dependencies: [{name: "volcano", version: ">=2.0.0"}] @contains()
		}
	}
}

"gangScheduling volcano with chartInstall false needs no Volcano": test.#AddonRender & {
	addon: ".."
	parameter: {gangScheduling: "volcano", chartInstall: false}
	expect: plan: {
		scenarios: volcano: false
		dependencies: [{name: "volcano"}] @contains() @not()
	}
}

"replicas scale both controllers": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 2
	expect: components: "kubeflow-trainer": properties: values: {
		manager: replicas: 2
		jobset: controller: replicas: 2
	}
}

"highAvailability adds JobSet's PodDisruptionBudget, and one of the addon's own for Trainer's manager": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, highAvailability: true}
	expect: {
		components: "kubeflow-trainer": properties: values: jobset: controller: podDisruptionBudget: enabled: true
		components: "kubeflow-trainer-pdb": {
			type: "k8s-objects"
			dependsOn: ["kubeflow-trainer"]
			properties: objects: [{
				apiVersion: "policy/v1"
				kind:       "PodDisruptionBudget"
				metadata: {name: "kubeflow-trainer-controller-manager", namespace: "kubeflow-system"}
				spec: {
					minAvailable: 1
					selector: matchLabels: {
						"app.kubernetes.io/name":      "kubeflow-trainer"
						"app.kubernetes.io/part-of":   "kubeflow"
						"app.kubernetes.io/component": "manager"
					} @exact()
				}
			}] @exact()
		}
	}
}

"refuses highAvailability with one replica": test.#AddonRender & {
	addon: ".."
	parameter: highAvailability: true
	expect: error:               =~"highAvailability needs replicas of 2 or more"
}

"monitoring adds Trainer's ServiceMonitor": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: "kubeflow-trainer": properties: values: prometheus: enabled: true
}

"featureGates reach Trainer's manager": test.#AddonRender & {
	addon: ".."
	parameter: featureGates: {TrainJobStatus: true, OptimizationJob: false}
	expect: components: "kubeflow-trainer": properties: values: manager: config: featureGates: {TrainJobStatus: true, OptimizationJob: false} @exact()
}

"featureGates takes a gate the addon doesn't name": test.#AddonRender & {
	addon: ".."
	parameter: featureGates: {TrainJobStatus: true, SomeLaterGate: true}
	expect: components: "kubeflow-trainer": properties: values: manager: config: featureGates: {TrainJobStatus: true, SomeLaterGate: true}
}

"refuses a feature gate that isn't on or off": test.#AddonRender & {
	addon: ".."
	parameter: featureGates: TrainJobStatus: "true"
	expect: error: =~"TrainJobStatus"
}

"pod settings reach both controllers": test.#AddonRender & {
	addon: ".."
	parameter: {
		resources: requests: {cpu: "200m", memory: "256Mi"}
		nodeSelector: pool: "platform"
		tolerations: [{key: "platform", operator: "Exists"}]
		affinity: podAntiAffinity: preferredDuringSchedulingIgnoredDuringExecution: [{weight: 100, podAffinityTerm: {topologyKey: "kubernetes.io/hostname"}}]
	}
	expect: components: "kubeflow-trainer": properties: values: {
		manager: {
			resources: requests: {cpu: "200m", memory: "256Mi"}
			nodeSelector: pool: "platform"
			tolerations: [{key: "platform", operator: "Exists"}]
			affinity: podAntiAffinity: preferredDuringSchedulingIgnoredDuringExecution: [{weight: 100}]
		}
		jobset: controller: {
			resources: requests: {cpu: "200m", memory: "256Mi"}
			nodeSelector: pool: "platform"
			tolerations: [{key: "platform", operator: "Exists"}]
			affinity: podAntiAffinity: preferredDuringSchedulingIgnoredDuringExecution: [{weight: 100}]
		}
	}
}

"refuses a memory that isn't a quantity": test.#AddonRender & {
	addon: ".."
	parameter: resources: limits: memory: "lots"
	expect: error: =~"lots"
}

"imageRegistry and imagePullSecrets reach every image the chart pulls": test.#AddonRender & {
	addon: ".."
	parameter: {imageRegistry: "registry.example.com/", imagePullSecrets: ["mirror-creds"]}
	expect: components: "kubeflow-trainer": properties: values: {
		image: {registry: "registry.example.com", pullSecrets: [{name: "mirror-creds"}]}
		jobset: image: {repository: "registry.example.com/jobset/jobset", pullSecrets: [{name: "mirror-creds"}]}
		runtimes: {
			installer: {image: registry: "registry.example.com", imagePullSecrets: [{name: "mirror-creds"}]}
			deepspeedDistributed: image: registry: "registry.example.com"
			mlxDistributed: image: registry:       "registry.example.com"
			xgboostDistributed: image: registry:   "registry.example.com"
			torchtuneDistributed: image: registry: "registry.example.com"
		}
	}
}

"values win over a parameter's mapping": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, values: manager: replicas: 3}
	expect: components: "kubeflow-trainer": properties: values: {
		manager: replicas: 3
		jobset: controller: replicas: 2
	}
}

"refuses the data cache through values, as the CRDs Job applies no LeaderWorkerSet CRD": test.#AddonRender & {
	addon: ".."
	parameter: values: dataCache: enabled: true
	expect: error: =~"the data cache needs LeaderWorkerSet's CRD"
}

"flux: an OCI HelmRepository and a HelmRelease that skips the CRDs, after the Job": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		components: "kubeflow-trainer": {
			type: "k8s-objects"
			dependsOn: [=~"^kubeflow-trainer-crds-[0-9a-f]{10}$"] @exact()
			properties: objects: [{
				kind: "HelmRepository"
				spec: {url: "oci://ghcr.io/kubeflow/charts", type: "oci"}
			}, {
				kind: "HelmRelease"
				metadata: name: "kubeflow-trainer"
				spec: {
					targetNamespace: "kubeflow-system"
					chart: spec: {chart: "kubeflow-trainer", version: "2.4.0"}
					install: crds: "Skip"
					upgrade: crds: "Skip"
					values: crds: enabled: false
				}
			}] @exact()
		}
		application: spec: components: [_crdsJob] @contains()
		plan: dependencies: [{name: "fluxcd", version: ">=4.0.0"}] @contains()
	}
}

"argo: the chart from its OCI repository, skipping its CRDs, after the Job": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		components: "kubeflow-trainer": {
			dependsOn: [=~"^kubeflow-trainer-crds-[0-9a-f]{10}$"] @exact()
			properties: objects: [{
				kind: "Application"
				metadata: name: "kubeflow-trainer"
				spec: {
					source: {repoURL: "oci://ghcr.io/kubeflow/charts/kubeflow-trainer", path: ".", targetRevision: "2.4.0", helm: {skipCrds: true, values: =~"enabled: false"}}
					destination: namespace: "kubeflow-system"
				}
			}] @exact()
		}
		application: spec: components: [_crdsJob] @contains()
		plan: dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
	}
}

"chartInstall false ships the definitions and config templates alone": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		components: "crate-kubeflow-trainer": _crateDefs
		application: spec: {
			components: [{type: "helmchart" | "task"}] @contains() @not()
			policies: [{name: "kubeflow-trainer-crds-clean-up"}] @contains() @not()
		}
		components: "kubeflow-trainer-crds-access"?: _|_
		components: "kubeflow-trainer"?:             _|_
		configTemplates: {"config-template-huggingface-credentials": _, "config-template-s3-credentials": _}
	}
}

"named clusters replace every cluster": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["local"]
	expect: application: spec: policies: [{type: "topology", name: "deploy-kubeflow-trainer", properties: {clusters: ["local"], clusterLabelSelector?: _|_}}] @contains()
}

"namespace moves the controllers and the manager's PodDisruptionBudget": test.#AddonRender & {
	addon: ".."
	parameter: {namespace: "training", replicas: 2, highAvailability: true}
	expect: {
		components: "kubeflow-trainer": properties: release: namespace: "training"
		components: "kubeflow-trainer-pdb": properties: objects: [{metadata: namespace: "training"}]
	}
}

"refuses a namespace that isn't a Kubernetes name": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "Kubeflow System"
	expect: error: =~"Kubeflow System"
}

"ships the credentials config templates, sensitive and scoped to a project": test.#AddonRender & {
	addon: ".."
	expect: configTemplates: {
		"config-template-huggingface-credentials": {
			metadata: {
				namespace: "vela-system"
				labels: "config.oam.dev/scope":          "project"
				annotations: "config.oam.dev/sensitive": "true"
			}
			data: {
				schema:   =~"required:\n- token\n"
				template: =~"ACCESS_TOKEN: parameter.token"
			}
		}
		"config-template-s3-credentials": {
			metadata: {
				labels: "config.oam.dev/scope":          "project"
				annotations: "config.oam.dev/sensitive": "true"
			}
			data: {
				schema:   =~"required:\n- accessKeyID\n- secretAccessKey\n"
				template: =~"ACCESS_KEY_ID: +parameter.accessKeyID" & =~"SECRET_ACCESS_KEY: +parameter.secretAccessKey" & =~"REGION: +parameter.region" & =~"ENDPOINT: +parameter.endpoint" & =~"ROLE_ARN: +parameter.roleARN"
			}
		}
	}
}
