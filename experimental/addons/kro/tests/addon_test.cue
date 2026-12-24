import "vela/test"

// The crate's install: an Application holding the v1alpha1 line's definitions, which Applications name as
// kro/v1alpha1/<name>.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-kro"
	spec: components: [{
		properties: {
			objects: [{
				kind: "ComponentDefinition"
				metadata: name: "kro-v1alpha1-rgd"
				spec: {crate: "kro", apiVersion: "v1alpha1"}
			}, {
				kind: "ComponentDefinition"
				metadata: name: "kro-v1alpha1-instance"
				spec: {crate: "kro", apiVersion: "v1alpha1"}
			}] @contains()
		}
	}]
}]

_raw: "https://raw.githubusercontent.com/kubernetes-sigs/kro"

// The CRD files at each kro release this addon supports, which the CRDs Job applies.
_crds: {
	"0.10.0": "\(_raw)/v0.10.0/helm/crds/internal.kro.run_graphrevisions.yaml \(_raw)/v0.10.0/helm/crds/kro.run_graphs.yaml \(_raw)/v0.10.0/helm/crds/kro.run_resourcegraphdefinitions.yaml"
}

// The Job applying kro's CRDs, before the chart, on every install and upgrade to a new version.
_crdsJob: {
	name: =~"^kro-crds-[0-9a-f]{10}$"
	type: "task"
	dependsOn: ["kro-crds-access"]
	properties: {
		image:   =~"^alpine/k8s:[0-9.]+@sha256:[0-9a-f]{64}$"
		restart: "OnFailure"
		env: [{name: "HOME", value: "/tmp"}, {name: "CRDS", value: string}, {name: "FIELD_MANAGER", value: "kro-addon"}] @exact()
	}
	traits: [{type: "service-account", properties: name: "kro-crds"}, {type: "json-patch"}]
}

"installs kro's OCI chart into kro-system, without its CRDs, after a Job applies them from the release": test.#AddonRender & {
	addon: ".."
	expect: {
		components: kro: {
			type: "helmchart"
			dependsOn: [=~"^kro-crds-[0-9a-f]{10}$"] @exact()
			properties: {
				chart: {source: "oci://registry.k8s.io/kro/charts/kro", version: "0.10.0"}
				release: {name: "kro", namespace: "kro-system"}
				options: includeCRDs: false
				values: {
					deployment: {
						replicaCount:       1
						resources?:         _|_
						nodeSelector?:      _|_
						tolerations?:       _|_
						affinity?:          _|_
						priorityClassName?: _|_
					}
					rbac: mode: "unrestricted"
					config: {
						allowCRDDeletion: false
						logLevel:         "info"
						featureGates?:    _|_
					}
					metrics?:          _|_
					image?:            _|_
					imagePullSecrets?: _|_
				}
			}
		}
		components: "crate-kro": _crateDefs
		application: spec: {
			components: [_crdsJob & {properties: env: [_, {value: _crds["0.10.0"]}, _]}] @contains()
			policies: [
				{type: "topology", name: "deploy-kro", properties: {clusterLabelSelector: {}, clusters?: _|_}},
				{name: "kro-crds-clean-up", type: "garbage-collect", properties: rules: [{selector: {componentTypes: ["task"], resourceTypes: ["Job"]}, propagation: "cascading"}]},
			] @contains()
		}
	}
}

"the CRDs Job's account may touch CustomResourceDefinitions only": test.#AddonRender & {
	addon: ".."
	expect: components: "kro-crds-access": properties: {
		objects: [{
			kind: "ServiceAccount"
			metadata: {name: "kro-crds", namespace: "vela-system"}
		}, {
			kind: "ClusterRole"
			rules: [{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], verbs: ["get", "list", "create", "patch", "update"]}] @exact()
		}, {
			kind: "ClusterRoleBinding"
			subjects: [{kind: "ServiceAccount", name: "kro-crds", namespace: "vela-system"}]
		}] @exact()
	}
}

"the CRDs Job runs only the shared apply": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		components: [_crdsJob & {
			properties: cmd: ["sh", "-c", =~"-f /tmp/crds/$"]
		}] @contains()
	}
}

"crdsURL points the Job at a mirror of the repository": test.#AddonRender & {
	addon: ".."
	parameter: crdsURL: "https://mirror.example.com/kro/"
	expect: application: spec: {
		components: [_crdsJob & {
			properties: env: [_, {value: "https://mirror.example.com/kro/v0.10.0/helm/crds/internal.kro.run_graphrevisions.yaml https://mirror.example.com/kro/v0.10.0/helm/crds/kro.run_graphs.yaml https://mirror.example.com/kro/v0.10.0/helm/crds/kro.run_resourcegraphdefinitions.yaml"}, _]
		}] @contains()
	}
}

"another 0.10 patch release fetches its own CRDs": test.#AddonRender & {
	addon: ".."
	parameter: version: "0.10.1"
	expect: {
		components: kro: properties: chart: version: "0.10.1"
		application: spec: {
			components: [_crdsJob & {
				properties: env: [_, {value: =~"^\(_raw)/v0\\.10\\.1/helm/crds/internal\\.kro\\.run_graphrevisions\\.yaml "}, _]
			}] @contains()
		}
	}
}

// The OCI tags have no v, while each chart's Chart.yaml and the git tags do: the addon installs the tag.
"version v0.10.0 installs the chart tag 0.10.0, with the CRDs from git tag v0.10.0": test.#AddonRender & {
	addon: ".."
	parameter: version: "v0.10.0"
	expect: {
		components: kro: properties: chart: version: "0.10.0"
		application: spec: {
			components: [_crdsJob & {properties: env: [_, {value: _crds["0.10.0"]}, _]}] @contains()
		}
	}
}

"flux: version v0.10.0 is the tag 0.10.0 on the HelmRelease too": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", version: "v0.10.0"}
	expect: components: kro: properties: objects: [_, {kind: "HelmRelease", spec: chart: spec: version: "0.10.0"}]
}

"argo: version v0.10.0 is the tag 0.10.0 as the target revision": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "argo", version: "v0.10.0"}
	expect: components: kro: properties: objects: [{kind: "Application", spec: source: targetRevision: "0.10.0"}]
}

"refuses a release older than 0.10.0": test.#AddonRender & {
	addon: ".."
	parameter: version: "0.9.4"
	expect: error:      =~"version 0\\.9\\.4 is older than 0\\.10\\.0"
}

"refuses a minor newer than the addon knows the CRD files of": test.#AddonRender & {
	addon: ".."
	parameter: version: "0.11.0"
	expect: error:      =~"kro 0\\.11\\.0 is newer than this addon knows: it applies the CRDs of kro 0\\.10 only"
}

"refuses a range on any installer, since the CRDs come from one release": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", version: "~0.10.0"}
	expect: error: =~"version ~0\\.10\\.0 is a range, and the CRDs Job applies one release's CRDs: give an exact version"
}

"replicas scale the controller": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 2
	expect: components: kro: properties: values: deployment: replicaCount: 2
}

"controllerAccess aggregation grants kro only what labelled ClusterRoles add": test.#AddonRender & {
	addon: ".."
	parameter: controllerAccess: "aggregation"
	expect: components: kro: properties: values: rbac: mode: "aggregation"
}

"refuses a controllerAccess kro has no mode for": test.#AddonRender & {
	addon: ".."
	parameter: controllerAccess: "none"
	expect: error:               =~"none"
}

"deleteInstanceCRDs lets kro delete an RGD's CRD with it": test.#AddonRender & {
	addon: ".."
	parameter: deleteInstanceCRDs: true
	expect: components: kro: properties: values: config: allowCRDDeletion: true
}

"featureGates reach the controller": test.#AddonRender & {
	addon: ".."
	parameter: featureGates: {CELOmitFunction: true, InstanceConditionEvents: false}
	expect: components: kro: properties: values: config: featureGates: {CELOmitFunction: true, InstanceConditionEvents: false}
}

"featureGates takes a gate the addon doesn't name, beside the ones it does": test.#AddonRender & {
	addon: ".."
	parameter: featureGates: {GraphKind: true, SomeLaterGate: true}
	expect: components: kro: properties: values: config: featureGates: {GraphKind: true, SomeLaterGate: true}
}

"refuses a feature gate that isn't on or off": test.#AddonRender & {
	addon: ".."
	parameter: featureGates: GraphKind: "true"
	expect: error: =~"GraphKind"
}

"logLevel reaches the controller": test.#AddonRender & {
	addon: ".."
	parameter: logLevel: "debug"
	expect: components: kro: properties: values: config: logLevel: "debug"
}

"monitoring adds the metrics Service and a ServiceMonitor": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: kro: properties: values: metrics: {service: create: true, serviceMonitor: enabled: true}
}

"pod settings reach the controller": test.#AddonRender & {
	addon: ".."
	parameter: {
		resources: requests: {cpu: "200m", memory: "256Mi"}
		nodeSelector: pool: "platform"
		tolerations: [{key: "platform", operator: "Exists"}]
		affinity: podAntiAffinity: preferredDuringSchedulingIgnoredDuringExecution: [{weight: 100, podAffinityTerm: {topologyKey: "kubernetes.io/hostname"}}]
		priorityClassName: "system-cluster-critical"
	}
	expect: components: kro: properties: values: deployment: {
		resources: requests: {cpu: "200m", memory: "256Mi"}
		nodeSelector: pool: "platform"
		tolerations: [{key: "platform", operator: "Exists"}]
		affinity: podAntiAffinity: preferredDuringSchedulingIgnoredDuringExecution: [{weight: 100}]
		priorityClassName: "system-cluster-critical"
	}
}

"imageRegistry and imagePullSecrets reach the controller's image": test.#AddonRender & {
	addon: ".."
	parameter: {imageRegistry: "registry.example.com/", imagePullSecrets: ["mirror-creds"]}
	expect: components: kro: properties: values: {
		image: repository: "registry.example.com/kro/kro"
		imagePullSecrets: [{name: "mirror-creds"}]
	}
}

"values win over a parameter's mapping": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, values: deployment: replicaCount: 3}
	expect: components: kro: properties: values: deployment: replicaCount: 3
}

"flux: an OCI HelmRepository and a HelmRelease that skips the CRDs, after the Job": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		components: kro: {
			type: "k8s-objects"
			dependsOn: [=~"^kro-crds-[0-9a-f]{10}$"] @exact()
			properties: {
				objects: [{
					kind: "HelmRepository"
					spec: {url: "oci://registry.k8s.io/kro/charts", type: "oci"}
				}, {
					kind: "HelmRelease"
					metadata: name: "kro"
					spec: {
						targetNamespace: "kro-system"
						chart: spec: {chart: "kro", version: "0.10.0"}
						install: crds: "Skip"
						upgrade: crds: "Skip"
						values: rbac: mode: "unrestricted"
					}
				}] @exact()
			}
		}
		application: spec: {
			components: [_crdsJob] @contains()
		}
		plan: {
			dependencies: [{name: "fluxcd", version: ">=4.0.0"}] @contains()
		}
	}
}

"argo: the chart from its OCI repository, skipping its CRDs, after the Job": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		components: kro: {
			dependsOn: [=~"^kro-crds-[0-9a-f]{10}$"] @exact()
			properties: {
				objects: [{
					kind: "Application"
					metadata: name: "kro"
					spec: {
						source: {repoURL: "oci://registry.k8s.io/kro/charts/kro", path: ".", targetRevision: "0.10.0", helm: {skipCrds: true, values: =~"mode: unrestricted"}}
						destination: namespace: "kro-system"
					}
				}] @exact()
			}
		}
		application: spec: {
			components: [_crdsJob] @contains()
		}
		plan: {
			dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
		}
	}
}

"chartInstall false ships the definitions alone": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		components: "crate-kro": _crateDefs
		application: spec: {
			components: [{type: "helmchart" | "task"}] @contains() @not()
			policies: [{name: "kro-crds-clean-up"}] @contains() @not()
		}
		components: "kro-crds-access"?: _|_
		components: kro?:               _|_
	}
}

"named clusters replace every cluster": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["local"]
	expect: application: spec: {
		policies: [{type: "topology", name: "deploy-kro", properties: {clusters: ["local"], clusterLabelSelector?: _|_}}] @contains()
	}
}
