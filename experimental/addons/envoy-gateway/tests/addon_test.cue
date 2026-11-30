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

"installs gateway-helm, CRDs and all, from Docker Hub's OCI registry": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "envoy-gateway": {
			type:       "helmchart"
			dependsOn?: _|_
			properties: {
				chart: {source: "oci://docker.io/envoyproxy/gateway-helm", version: "1.10.0"}
				release: {name: "envoy-gateway", namespace: "envoy-gateway-system"}
				healthStatus: [{resource: {kind: "Deployment", name: "envoy-gateway"}, condition: type: "Available"}]
				values: {
					crds: enabled: true
					deployment: {replicas: 1, envoyGateway?: _|_, pod?: _|_, priorityClassName?: _|_}
					podDisruptionBudget?: _|_
					global?:              _|_
				}
			}
		}
		// A Helm release of gateway-crds-helm passes the 1 MiB Secret Helm stores it in.
		components: "envoy-gateway-crds"?: _|_
		components: "envoy-gateway-class": _gatewayClass
		components: "crate-envoy-gateway": _crateDefs
		application: spec: {
			policies: [
				{type: "topology", name: "deploy-envoy-gateway", properties: clusterLabelSelector: {}},
			] @contains()
		}
	}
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

"refuses a range on the vela installer, which pulls OCI charts by exact version": test.#AddonRender & {
	addon: ".."
	parameter: version: "^1.10.0"
	expect: error:      =~"the vela installer pulls an OCI chart by its exact version"
}

"refuses a release older than 1.4.0, which has no CRDs chart": test.#AddonRender & {
	addon: ".."
	parameter: version: "1.3.2"
	expect: error:      =~"version 1.3.2 is older than 1.4.0"
}

"flux: an OCI HelmRepository and a HelmRelease that creates and replaces the CRDs": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", version: "^1.10.0"}
	expect: {
		components: "envoy-gateway": {
			type: "k8s-objects"
			properties: {
				objects: [{
					kind: "HelmRepository"
					spec: {url: "oci://docker.io/envoyproxy", type: "oci"}
				}, {
					kind: "HelmRelease"
					metadata: name: "envoy-gateway"
					spec: {
						chart: spec: {chart: "gateway-helm", version: "^1.10.0"}
						install: crds: "CreateReplace"
						upgrade: crds: "CreateReplace"
						values: crds: enabled: true
					}
				}] @exact()
			}
		}
		components: "envoy-gateway-class": _gatewayClass
		plan: {
			dependencies: [{name: "fluxcd"}] @contains()
		}
	}
}

"argo: the CRDs chart applied server-side and kept, then gateway-helm without its CRDs": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		components: "envoy-gateway": properties: {
			objects: [{
				kind: "Application"
				metadata: {name: "envoy-gateway-crds", namespace: "argocd", finalizers: []}
				spec: {
					source: {repoURL: "oci://docker.io/envoyproxy/gateway-crds-helm", targetRevision: "1.10.0", helm: values: "crds:\n  gatewayAPI:\n    enabled: true\n    channel: experimental\n  envoyGateway:\n    enabled: true\n"}
					syncPolicy: syncOptions: ["CreateNamespace=true", "ServerSideApply=true"]
				}
			}, {
				kind: "Application"
				metadata: {name: "envoy-gateway", finalizers: ["resources-finalizer.argocd.argoproj.io"]}
				spec: source: {repoURL: "oci://docker.io/envoyproxy/gateway-helm", helm: values: =~"crds:\n  enabled: false\n"}
			}] @exact()
		}
		components: "envoy-gateway-class": _gatewayClass
		plan: {
			dependencies: [{name: "argocd"}] @contains()
		}
	}
}

"chartInstall false ships the definitions alone, with no GatewayClass": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		components: "crate-envoy-gateway": _crateDefs
		application: spec: {
			components: [{type: "helmchart"}] @contains() @not()
		}
		components: "envoy-gateway-class"?: _|_
	}
}

"named clusters replace every cluster": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["local"]
	expect: application: spec: {
		policies: [{type: "topology", name: "deploy-envoy-gateway", properties: {clusters: ["local"], clusterLabelSelector?: _|_}}] @contains()
	}
}
