import "vela/test"

// The crate's install: an Application holding the v1alpha1 line's definitions, which Applications name as
// envoy-gateway/v1alpha1/<name>.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-envoy-gateway"
	spec: components: [{
		properties: {
			objects: [{
				kind: "ComponentDefinition"
				metadata: name: "envoy-gateway-v1alpha1-gateway"
				spec: {crate: "envoy-gateway", apiVersion: "v1alpha1"}
			}, {
				kind: "TraitDefinition"
				metadata: name: "envoy-gateway-v1alpha1-http-route"
				spec: {crate: "envoy-gateway", apiVersion: "v1alpha1"}
			}] @contains()
		}
	}]
}]

_gatewayClass: {
	type: "k8s-objects"
	dependsOn: ["envoy-gateway"]
	properties: objects: [{kind: "GatewayClass", metadata: name: "envoy-gateway", spec: controllerName: "gateway.envoyproxy.io/gatewayclass-controller"}]
}

// The Job applying the CRDs, before the chart, on every install and upgrade to a new version.
_crdsJob: {
	name: =~"^envoy-gateway-crds-[0-9a-f]{10}$"
	type: "task"
	dependsOn: ["envoy-gateway-crds-access"]
	properties: {
		image:   =~"^alpine/k8s:[0-9.]+@sha256:[0-9a-f]{64}$"
		restart: "OnFailure"
		cmd: ["sh", "-c", string]
		env: [{name: "HOME", value: "/tmp"}, {name: "CRDS", value: string}, {name: "FIELD_MANAGER", value: "envoy-gateway-addon"}, {name: "BASE", value: string}]
	}
	traits: [{type: "service-account", properties: name: "envoy-gateway-crds"}, {type: "json-patch"}]
}

"installs gateway-helm without its CRDs, after a Job applies them from the release": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "envoy-gateway": {
			type: "helmchart"
			dependsOn: [=~"^envoy-gateway-crds-[0-9a-f]{10}$"]
			properties: {
				chart: {source: "oci://docker.io/envoyproxy/gateway-helm", version: "1.10.0"}
				release: {name: "envoy-gateway", namespace: "envoy-gateway-system"}
				options: includeCRDs: false
				healthStatus: [{resource: {kind: "Deployment", name: "envoy-gateway"}, condition: type: "Available"}]
				values: {
					crds: enabled: false
					deployment: {replicas: 1, envoyGateway?: _|_, pod?: _|_, priorityClassName?: _|_}
					podDisruptionBudget?: _|_
					global?:              _|_
				}
			}
		}
		components: "envoy-gateway-crds"?: _|_
		components: "envoy-gateway-class": _gatewayClass
		components: "crate-envoy-gateway": _crateDefs
		application: spec: {
			components: [_crdsJob & {properties: env: [_, {value: "https://github.com/envoyproxy/gateway/releases/download/v1.10.0/envoy-gateway-crds.yaml"}, _, {value: "https://github.com/envoyproxy/gateway/releases/download/v1.10.0"}]}] @contains()
			policies: [
				{type: "topology", name: "deploy-envoy-gateway", properties: clusterLabelSelector: {}},
				// The Job being replaced is an earlier version's, so by type, not name, or its pods are orphaned.
				{type: "garbage-collect", properties: rules: [{selector: {componentTypes: ["task"], resourceTypes: ["Job"]}, propagation: "cascading"}]},
			] @contains()
		}
	}
}

"the CRDs Job applies Envoy Gateway's CRDs, and the Gateway API's where the cluster has none or they are the addon's": test.#AddonRender & {
	addon: ".."
	expect: application: spec: components: [_crdsJob & {
		properties: {
			env: [_, {value: =~"/envoy-gateway-crds.yaml$"}, _, _]
			cmd: [_, _, =~"kubectl apply --server-side --force-conflicts --field-manager=\"\\$FIELD_MANAGER\" -f /tmp/crds/" & =~"\\$BASE/install.yaml" & =~"addons.oam.dev/gateway-api"]
		}
	}] @contains()
}

"the CRDs Job's account may touch CustomResourceDefinitions only": test.#AddonRender & {
	addon: ".."
	expect: components: "envoy-gateway-crds-access": {
		type: "k8s-objects"
		properties: objects: [{
			kind: "ServiceAccount"
			metadata: {name: "envoy-gateway-crds", namespace: "vela-system"}
		}, {
			kind: "ClusterRole"
			metadata: name: "envoy-gateway-crds"
			rules: [{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], verbs: ["get", "list", "create", "patch", "update"]}] @exact()
		}, {
			kind: "ClusterRoleBinding"
			metadata: name: "envoy-gateway-crds"
			roleRef: {kind: "ClusterRole", name: "envoy-gateway-crds"}
			subjects: [{kind: "ServiceAccount", name: "envoy-gateway-crds", namespace: "vela-system"}]
		}] @exact()
	}
}

"another version fetches its own release, under a Job name of its own": test.#AddonRender & {
	addon: ".."
	parameter: version: "1.9.4"
	expect: application: spec: components: [_crdsJob & {
		properties: env: [_, {value: "https://github.com/envoyproxy/gateway/releases/download/v1.9.4/envoy-gateway-crds.yaml"}, _, {value: "https://github.com/envoyproxy/gateway/releases/download/v1.9.4"}]
	}] @contains()
}

"crdsURL points the Job at a mirror": test.#AddonRender & {
	addon: ".."
	parameter: crdsURL: "https://mirror.example.com/envoy/"
	expect: application: spec: components: [{
		type: "task"
		properties: env: [_, {name: "CRDS", value: "https://mirror.example.com/envoy/v1.10.0/envoy-gateway-crds.yaml"}, _, {name: "BASE", value: "https://mirror.example.com/envoy/v1.10.0"}]
	}] @contains()
}

"gatewayClass names the GatewayClass": test.#AddonRender & {
	addon: ".."
	parameter: gatewayClass: "public"
	expect: components: "envoy-gateway-class": properties: objects: [{metadata: name: "public"}]
}

"namespace moves the release": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "gateways"
	expect: components: "envoy-gateway": properties: release: namespace: "gateways"
}

"replicas and highAvailability": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, highAvailability: true}
	expect: components: "envoy-gateway": properties: values: {deployment: replicas: 2, podDisruptionBudget: minAvailable: 1}
}

"refuses highAvailability with one replica": test.#AddonRender & {
	addon: ".."
	parameter: highAvailability: true
	expect: error:               =~"highAvailability needs replicas of 2 or more"
}

"pod settings reach the controller": test.#AddonRender & {
	addon: ".."
	parameter: {
		resources: requests: {cpu: "200m", memory: "512Mi"}
		nodeSelector: pool: "edge"
		tolerations: [{key: "edge", operator: "Exists"}]
		affinity: podAntiAffinity: preferredDuringSchedulingIgnoredDuringExecution: [{weight: 100, podAffinityTerm: {topologyKey: "kubernetes.io/hostname"}}]
		priorityClassName: "system-cluster-critical"
	}
	expect: components: "envoy-gateway": properties: values: deployment: {
		envoyGateway: resources: requests: {cpu: "200m", memory: "512Mi"}
		pod: {
			nodeSelector: pool: "edge"
			tolerations: [{key: "edge", operator: "Exists"}]
			affinity: podAntiAffinity: preferredDuringSchedulingIgnoredDuringExecution: [{weight: 100}]
		}
		priorityClassName: "system-cluster-critical"
	}
}

"imageRegistry and imagePullSecrets go global, for the controller, proxies and rate limiter": test.#AddonRender & {
	addon: ".."
	parameter: {imageRegistry: "registry.example.com/", imagePullSecrets: ["mirror-creds"]}
	expect: components: "envoy-gateway": properties: values: global: {imageRegistry: "registry.example.com", imagePullSecrets: [{name: "mirror-creds"}]}
}

"values win over a parameter's mapping": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, values: "envoy-gateway": deployment: replicas: 3}
	expect: components: "envoy-gateway": properties: values: deployment: replicas: 3
}

"refuses a range on any installer, since the CRDs come from one release": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", version: "^1.10.0"}
	expect: error: =~"version \\^1.10.0 is a range, and the CRDs Job applies one release's CRDs: give an exact version"
}

"refuses a release older than 1.4.0, the first to publish its CRDs as a file of their own": test.#AddonRender & {
	addon: ".."
	parameter: version: "1.3.2"
	expect: error:      =~"version 1.3.2 is older than 1.4.0"
}

"flux: an OCI HelmRepository and a HelmRelease that skips the CRDs, after the Job": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		components: "envoy-gateway": {
			type: "k8s-objects"
			dependsOn: [=~"^envoy-gateway-crds-"]
			properties: {
				objects: [{
					kind: "HelmRepository"
					spec: {url: "oci://docker.io/envoyproxy", type: "oci"}
				}, {
					kind: "HelmRelease"
					metadata: name: "envoy-gateway"
					spec: {
						chart: spec: {chart: "gateway-helm", version: "1.10.0"}
						install: crds: "Skip"
						upgrade: crds: "Skip"
						values: crds: enabled: false
					}
				}] @exact()
			}
		}
		application: spec: components: [_crdsJob] @contains()
		components: "envoy-gateway-class": _gatewayClass
		plan: {
			dependencies: [{name: "fluxcd", version: ">=4.0.0"}] @contains()
		}
	}
}

"argo: gateway-helm skipping its CRDs, after the Job, with no CRDs chart": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		components: "envoy-gateway": {
			dependsOn: [=~"^envoy-gateway-crds-"]
			properties: objects: [{
				kind: "Application"
				metadata: {name: "envoy-gateway", finalizers: ["resources-finalizer.argocd.argoproj.io"]}
				spec: source: {repoURL: "oci://docker.io/envoyproxy/gateway-helm", helm: {skipCrds: true, values: =~"crds:\n  enabled: false\n"}}
			}] @exact()
		}
		application: spec: components: [_crdsJob] @contains()
		components: "envoy-gateway-class": _gatewayClass
		plan: {
			dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
		}
	}
}

"chartInstall false ships the definitions alone, with no GatewayClass": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		components: "crate-envoy-gateway": _crateDefs
		// No chart, and no CRDs Job: the CRDs are yours too.
		application: spec: {
			components: [{type: "helmchart" | "task"}] @contains() @not()
		}
		components: "envoy-gateway-class"?:       _|_
		components: "envoy-gateway-crds-access"?: _|_
	}
}

"named clusters replace every cluster": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["local"]
	expect: application: spec: {
		policies: [{type: "topology", name: "deploy-envoy-gateway", properties: {clusters: ["local"], clusterLabelSelector?: _|_}}] @contains()
	}
}

// The chart makes certgen's ServiceAccount, Role, RoleBinding, ClusterRole and ClusterRoleBinding as Helm hooks, which no
// uninstall deletes, so Helm deletes them once the hooks they serve succeed.
_certgenRBAC: certgen: rbac: annotations: "helm.sh/hook-delete-policy": "before-hook-creation,hook-succeeded"

"certgen's access goes once its Job succeeds, so nothing of it outlives the addon": test.#AddonRender & {
	addon: ".."
	expect: components: "envoy-gateway": properties: values: _certgenRBAC
}

"certgen's access goes once its Job succeeds, through Flux": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: components: "envoy-gateway": properties: objects: [_, {kind: "HelmRelease", spec: values: _certgenRBAC}]
}

"certgen's access goes once its Job succeeds, through Argo CD": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: components: "envoy-gateway": properties: objects: [{spec: source: helm: values: =~"certgen:\n  rbac:\n    annotations:\n      helm.sh/hook-delete-policy: before-hook-creation,hook-succeeded\n"}]
}

"values can keep certgen's access": test.#AddonRender & {
	addon: ".."
	parameter: values: "envoy-gateway": certgen: rbac: annotations: "helm.sh/hook-delete-policy": "before-hook-creation"
	expect: components: "envoy-gateway": properties: values: certgen: rbac: annotations: "helm.sh/hook-delete-policy": "before-hook-creation"
}
