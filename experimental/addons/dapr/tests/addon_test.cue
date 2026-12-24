import "vela/test"

// The crate's install: an Application holding the v1alpha1 line's definitions, which Applications name as
// dapr/v1alpha1/<name>.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-dapr"
	spec: components: [{
		properties: {
			objects: [
				for k, names in {
					ComponentDefinition: ["state-store", "pubsub", "binding", "secret-store", "config-store", "component", "resiliency", "configuration"]
					TraitDefinition: ["sidecar", "subscription"]
				} for n in names {
					kind: k
					metadata: name: "dapr-v1alpha1-\(n)"
					spec: {crate: "dapr", apiVersion: "v1alpha1"}
				},
			] @contains()
		}
	}]
}]

_raw: "https://raw.githubusercontent.com/dapr/dapr"

// The CRD files at each Dapr minor this addon supports, which the CRDs Job applies.
_crds: {
	"1.19.3":  "\(_raw)/v1.19.3/charts/dapr/crds/components.yaml \(_raw)/v1.19.3/charts/dapr/crds/configuration.yaml \(_raw)/v1.19.3/charts/dapr/crds/httpendpoints.yaml \(_raw)/v1.19.3/charts/dapr/crds/mcpservers.yaml \(_raw)/v1.19.3/charts/dapr/crds/resiliency.yaml \(_raw)/v1.19.3/charts/dapr/crds/subscription.yaml \(_raw)/v1.19.3/charts/dapr/crds/workflowaccesspolicy.yaml"
	"1.17.21": "\(_raw)/v1.17.21/charts/dapr/crds/components.yaml \(_raw)/v1.17.21/charts/dapr/crds/configuration.yaml \(_raw)/v1.17.21/charts/dapr/crds/httpendpoints.yaml \(_raw)/v1.17.21/charts/dapr/crds/resiliency.yaml \(_raw)/v1.17.21/charts/dapr/crds/subscription.yaml"
}

// The Job applying Dapr's CRDs, before the chart, on every install and upgrade to a new version.
_crdsJob: {
	name: =~"^dapr-crds-[0-9a-f]{10}$"
	type: "task"
	dependsOn: ["dapr-crds-access"]
	properties: {
		image:   =~"^alpine/k8s:[0-9.]+@sha256:[0-9a-f]{64}$"
		restart: "OnFailure"
		env: [{name: "HOME", value: "/tmp"}, {name: "CRDS", value: string}, {name: "FIELD_MANAGER", value: "dapr-addon"}] @exact()
	}
	traits: [{type: "service-account", properties: name: "dapr-crds"}, {type: "json-patch"}]
}

"installs Dapr 1.19.3 into dapr-system, without its CRDs, after a Job applies them from the release": test.#AddonRender & {
	addon: ".."
	expect: {
		components: dapr: {
			type: "helmchart"
			dependsOn: [=~"^dapr-crds-[0-9a-f]{10}$"] @exact()
			properties: {
				chart: {source: "dapr", repoURL: "https://dapr.github.io/helm-charts", version: "1.19.3"}
				release: {name: "dapr", namespace: "dapr-system"}
				options: includeCRDs: false
				values: {
					global: {
						ha: enabled:         false
						mtls: enabled:       true
						prometheus: enabled: true
						logAsJson:          false
						nodeSelector?:      _|_
						tolerations?:       _|_
						priorityClassName?: _|_
						registry?:          _|_
						imagePullSecrets?:  _|_
					}
					dapr_operator: {logLevel: "info", resources?: _|_}
					dapr_placement: {logLevel: "info", resources?: _|_}
					dapr_sentry: {logLevel: "info", resources?: _|_}
					dapr_sidecar_injector: {logLevel: "info", resources?: _|_}
					dapr_scheduler: {
						logLevel:   "info"
						resources?: _|_
						cluster: {inMemoryStorage: false, storageSize?: _|_, storageClassName?: _|_} @exact()
					}
				}
			}
		}
		components: "crate-dapr": _crateDefs
		application: spec: {
			components: [_crdsJob & {properties: env: [_, {value: _crds["1.19.3"]}, _]}] @contains()
			policies: [
				{type: "topology", name: "deploy-dapr", properties: {clusterLabelSelector: {}, clusters?: _|_}},
				{name: "dapr-crds-clean-up", type: "garbage-collect", properties: rules: [{selector: {componentTypes: ["task"], resourceTypes: ["Job"]}, propagation: "cascading"}]},
				{name: "dapr-keep-crds", type: "garbage-collect"},
			] @contains()
		}
		components: "dapr-migrations"?: _|_
		components: "dapr-migrate"?:    _|_
	}
}

"the CRDs Job's account may touch CustomResourceDefinitions only": test.#AddonRender & {
	addon: ".."
	expect: components: "dapr-crds-access": properties: {
		objects: [{
			kind: "ServiceAccount"
			metadata: {name: "dapr-crds", namespace: "vela-system"}
		}, {
			kind: "ClusterRole"
			rules: [{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], verbs: ["get", "list", "create", "patch", "update"]}] @exact()
		}, {
			kind: "ClusterRoleBinding"
			subjects: [{kind: "ServiceAccount", name: "dapr-crds", namespace: "vela-system"}]
		}] @exact()
	}
}

"crdsURL points the Job at a mirror of the repository": test.#AddonRender & {
	addon: ".."
	parameter: crdsURL: "https://mirror.example.com/dapr/"
	expect: application: spec: {
		components: [_crdsJob & {
			properties: env: [_, {value: =~"^https://mirror\\.example\\.com/dapr/v1\\.19\\.3/charts/dapr/crds/components\\.yaml "}, _]
		}] @contains()
	}
}

"Dapr 1.17 applies the five CRDs it has, without MCPServer and WorkflowAccessPolicy": test.#AddonRender & {
	addon: ".."
	parameter: version: "1.17.21"
	expect: {
		components: dapr: properties: chart: version: "1.17.21"
		application: spec: {
			components: [_crdsJob & {properties: env: [_, {value: _crds["1.17.21"]}, _]}] @contains()
		}
	}
}

"refuses a release older than 1.17.0": test.#AddonRender & {
	addon: ".."
	parameter: version: "1.16.9"
	expect: error:      =~"version 1\\.16\\.9 is older than 1\\.17\\.0"
}

"refuses a minor newer than the addon knows the CRD files of": test.#AddonRender & {
	addon: ".."
	parameter: version: "1.20.0"
	expect: error:      =~"Dapr 1\\.20\\.0 is newer than this addon knows: it applies the CRDs of Dapr 1\\.17 to 1\\.19 only"
}

"refuses a range on any installer, since the CRDs come from one release": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", version: "~1.19.0"}
	expect: error: =~"version ~1\\.19\\.0 is a range, and the CRDs Job applies one release's CRDs: give an exact version"
}

"namespace moves the control plane": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "dapr"
	expect: components: dapr: properties: release: namespace: "dapr"
}

"highAvailability runs three replicas of each service": test.#AddonRender & {
	addon: ".."
	parameter: highAvailability: true
	expect: components: dapr: properties: values: global: ha: enabled: true
}

"mtls false turns off mutual TLS": test.#AddonRender & {
	addon: ".."
	parameter: mtls: false
	expect: components: dapr: properties: values: global: mtls: enabled: false
}

"monitoring false drops the scrape annotations": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: false
	expect: components: dapr: properties: values: global: prometheus: enabled: false
}

"logLevel reaches every control plane service, and jsonLogs the format": test.#AddonRender & {
	addon: ".."
	parameter: {logLevel: "debug", jsonLogs: true}
	expect: components: dapr: properties: values: {
		global: logAsJson:               true
		dapr_operator: logLevel:         "debug"
		dapr_placement: logLevel:        "debug"
		dapr_scheduler: logLevel:        "debug"
		dapr_sentry: logLevel:           "debug"
		dapr_sidecar_injector: logLevel: "debug"
	}
}

"refuses a log level Dapr has no name for": test.#AddonRender & {
	addon: ".."
	parameter: logLevel: "trace"
	expect: error:       =~"trace"
}

"schedulerStorage in-memory keeps no volume": test.#AddonRender & {
	addon: ".."
	parameter: schedulerStorage: "in-memory"
	expect: components: dapr: properties: values: dapr_scheduler: cluster: inMemoryStorage: true
}

"the scheduler's volume size and class": test.#AddonRender & {
	addon: ".."
	parameter: {schedulerStorageSize: "4Gi", schedulerStorageClass: "fast"}
	expect: components: dapr: properties: values: dapr_scheduler: cluster: {inMemoryStorage: false, storageSize: "4Gi", storageClassName: "fast"}
}

"refuses a scheduler volume size that isn't a quantity": test.#AddonRender & {
	addon: ".."
	parameter: schedulerStorageSize: "lots"
	expect: error:                   =~"lots"
}

"pod settings reach every control plane service": test.#AddonRender & {
	addon: ".."
	parameter: {
		resources: requests: {cpu: "100m", memory: "128Mi"}
		nodeSelector: pool: "platform"
		tolerations: [{key: "platform", operator: "Exists"}]
		priorityClassName: "system-cluster-critical"
	}
	expect: components: dapr: properties: values: {
		global: {
			nodeSelector: pool: "platform"
			tolerations: [{key: "platform", operator: "Exists"}]
			priorityClassName: "system-cluster-critical"
		}
		dapr_operator: resources: requests: {cpu: "100m", memory: "128Mi"}
		dapr_placement: resources: requests: {cpu: "100m", memory: "128Mi"}
		dapr_scheduler: resources: requests: {cpu: "100m", memory: "128Mi"}
		dapr_sentry: resources: requests: {cpu: "100m", memory: "128Mi"}
		dapr_sidecar_injector: resources: requests: {cpu: "100m", memory: "128Mi"}
	}
}

"imageRegistry and imagePullSecrets reach Dapr's images": test.#AddonRender & {
	addon: ".."
	parameter: {imageRegistry: "registry.example.com/dapr/", imagePullSecrets: ["mirror-creds"]}
	expect: components: dapr: properties: values: global: {
		registry: "registry.example.com/dapr"
		imagePullSecrets: [{name: "mirror-creds"}]
	}
}

"values win over a parameter's mapping": test.#AddonRender & {
	addon: ".."
	parameter: {highAvailability: true, values: global: ha: enabled: false}
	expect: components: dapr: properties: values: global: ha: enabled: false
}

"values reach the chart where no parameter goes": test.#AddonRender & {
	addon: ".."
	parameter: values: dapr_sidecar_injector: webhookFailurePolicy: "Fail"
	expect: components: dapr: properties: values: dapr_sidecar_injector: {webhookFailurePolicy: "Fail", logLevel: "info"}
}

"flux: a HelmRelease that skips the CRDs, after the Job, needing fluxcd 4": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		components: dapr: {
			type: "k8s-objects"
			dependsOn: [=~"^dapr-crds-[0-9a-f]{10}$"] @exact()
			properties: {
				objects: [{
					kind: "HelmRepository"
					spec: url: "https://dapr.github.io/helm-charts"
				}, {
					kind: "HelmRelease"
					metadata: name: "dapr"
					spec: {
						targetNamespace: "dapr-system"
						chart: spec: {chart: "dapr", version: "1.19.3"}
						install: crds: "Skip"
						upgrade: crds: "Skip"
						values: global: mtls: enabled: true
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

"argo: an Argo CD Application that skips the CRDs, after the Job, needing argocd 1": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		components: dapr: {
			dependsOn: [=~"^dapr-crds-[0-9a-f]{10}$"] @exact()
			properties: {
				objects: [{
					kind: "Application"
					metadata: name: "dapr"
					spec: {
						source: {repoURL: "https://dapr.github.io/helm-charts", chart: "dapr", targetRevision: "1.19.3", helm: {skipCrds: true, values: =~"enabled: true"}}
						destination: namespace: "dapr-system"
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
		components: "crate-dapr": _crateDefs
		application: spec: {
			components: [{type: "helmchart" | "task"}] @contains() @not()
			policies: [{name: "dapr-crds-clean-up"}] @contains() @not()
		}
		components: "dapr-crds-access"?: _|_
		components: dapr?:               _|_
	}
}

"named clusters replace every cluster": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["local"]
	expect: application: spec: {
		policies: [{type: "topology", name: "deploy-dapr", properties: {clusters: ["local"], clusterLabelSelector?: _|_}}] @contains()
	}
}

"the released traits ship beside the crate": test.#AddonRender & {
	addon: ".."
	expect: definitions: TraitDefinition: {
		"dapr-publish-injection": {}
		"dapr-subscribe-injection": {}
		"dapr-publish-message-broker": {}
		"dapr-subscription": {}
	}
}

"the scheduler's volumes are the StatefulSet's own, so no garbage-collect rule names them": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		policies: [{properties: rules: [{selector: resourceTypes: ["PersistentVolumeClaim"]}]}] @contains() @not()
	}
}
