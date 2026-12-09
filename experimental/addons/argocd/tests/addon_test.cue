import "vela/test"

// No component installs the chart.
_noChart: spec: components: [{type: "helmchart"}] @contains() @not()

// The crate's install: an Application holding the v1alpha1 line's definitions, which Applications name in full, as
// argocd/v1alpha1/<name>.
_crateDef: {
	_name: string
	kind:  "ComponentDefinition"
	metadata: {
		name: "argocd-v1alpha1-\(_name)"
		labels: {
			"definition.oam.dev/crate":             "argocd"
			"definition.oam.dev/crate-api-version": "v1alpha1"
			"definition.oam.dev/name":              _name
		}
	}
	spec: {crate: "argocd", apiVersion: "v1alpha1"}
}

_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-argocd"
	spec: components: [{
		name: "argocd-v1alpha1-defs"
		properties: objects: [
			_crateDef & {_name: "application"},
			_crateDef & {_name: "app-project"},
			_crateDef & {_name: "application-set"},
			_crateDef & {_name: "repository"},
			_crateDef & {_name: "cluster"},
		] @contains()
	}]
}]

"installs the pinned argo-cd chart into argocd, dex and notifications off, CRDs kept": test.#AddonRender & {
	addon: ".."
	expect: {
		components: argocd: {
			type: "helmchart"
			properties: {
				chart: {source: "argo-cd", repoURL: "https://argoproj.github.io/argo-helm", version: "10.20.2"}
				release: {name: "argocd", namespace: "argocd"}
				values: {
					crds: keep: true
					dex: enabled:           false
					notifications: enabled: false
					server: replicas:         1
					repoServer: replicas:     1
					applicationSet: replicas: 1
					controller: replicas?:    _|_
					configs: {
						params?: _|_
						cm: "resource.customizations.health.core.oam.dev_Application": =~"obj.status.services"
					}
					global?: _|_
				}
			}
		}
		components: "crate-argocd": _crateDefs
		application: spec: policies: [
			{type: "garbage-collect", name: "argocd-keep-crds"},
			{type: "topology", name: "deploy-argocd", properties: clusterLabelSelector: {}},
		] @contains()
	}
}

"replicas scale the server, the repo server and the ApplicationSet controller": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 3
	expect: components: argocd: properties: values: {
		server: replicas:         3
		repoServer: replicas:     3
		applicationSet: replicas: 3
		controller: replicas?:    _|_
	}
}

"highAvailability adds a PodDisruptionBudget to each part": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, highAvailability: true}
	expect: components: argocd: properties: values: {
		for p in ["controller", "server", "repoServer", "applicationSet", "redis"] {(p): pdb: enabled: true}
	}
}

"refuses highAvailability with one replica": test.#AddonRender & {
	addon: ".."
	parameter: highAvailability: true
	expect: error: =~"highAvailability needs replicas of 2 or more"
}

"insecure serves plain HTTP": test.#AddonRender & {
	addon: ".."
	parameter: insecure: true
	expect: components: argocd: properties: values: configs: params: "server.insecure": true
}

"dex and notifications switch on": test.#AddonRender & {
	addon: ".."
	parameter: {dex: true, notifications: true}
	expect: components: argocd: properties: values: {dex: enabled: true, notifications: enabled: true}
}

"monitoring puts metrics and a ServiceMonitor on each part": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: argocd: properties: values: {
		for p in ["controller", "server", "repoServer", "applicationSet", "dex", "notifications", "redis"] {
			(p): metrics: {enabled: true, serviceMonitor: enabled: true}
		}
	}
}

"keepCRDs false lets the chart and KubeVela delete the CRDs": test.#AddonRender & {
	addon: ".."
	parameter: keepCRDs: false
	expect: {
		components: argocd: properties: values: crds: keep: false
		application: spec: policies: [{name: "argocd-keep-crds"}] @contains() @not()
	}
}

"resources and affinity reach each part; node selector, tolerations and priority class go global": test.#AddonRender & {
	addon: ".."
	parameter: {
		resources: requests: {cpu: "100m", memory: "128Mi"}
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool", operator: "In", values: ["system"]}]}]
		nodeSelector: pool: "system"
		tolerations: [{key: "dedicated", operator: "Exists"}]
		priorityClassName: "system-cluster-critical"
	}
	expect: components: argocd: properties: values: {
		for p in ["controller", "server", "repoServer", "applicationSet", "dex", "notifications", "redis"] {
			(p): {
				resources: requests: {cpu: "100m", memory: "128Mi"}
				affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool"}]}]
			}
		}
		global: {
			nodeSelector: pool: "system"
			tolerations: [{key: "dedicated", operator: "Exists"}]
			priorityClassName: "system-cluster-critical"
		}
	}
}

"imageRegistry moves Argo CD's, Redis's and Dex's images": test.#AddonRender & {
	addon: ".."
	parameter: imageRegistry: "registry.example.com/"
	expect: components: argocd: properties: values: {
		global: image: repository: "registry.example.com/argoproj/argocd"
		redis: image: repository:  "registry.example.com/docker/library/redis"
		dex: image: repository:    "registry.example.com/dexidp/dex"
	}
}

"imagePullSecrets become the chart's global list": test.#AddonRender & {
	addon: ".."
	parameter: imagePullSecrets: ["mirror-creds"]
	expect: components: argocd: properties: values: global: imagePullSecrets: [{name: "mirror-creds"}]
}

"values win over a parameter's mapping": test.#AddonRender & {
	addon: ".."
	parameter: {dex: true, values: {dex: enabled: false, server: service: type: "NodePort"}}
	expect: components: argocd: properties: values: {dex: enabled: false, server: service: type: "NodePort"}
}

"named clusters replace every cluster": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["local"]
	expect: application: spec: policies: [{type: "topology", name: "deploy-argocd", properties: {clusters: ["local"], clusterLabelSelector?: _|_}}] @contains()
}

"chartInstall false installs no chart, but still ships the definition": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: application: _noChart
}

"chartInstall false still ships the definition": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: components: "crate-argocd": _crateDefs
}

"the default installs with vela and needs no other addon": test.#AddonRender & {
	addon: ".."
	expect: plan: {
		scenarios: flux: false
		dependencies: [{name: "fluxcd"}] @contains() @not()
	}
}

"installWith flux has a HelmRelease install the argo-cd chart, and needs the fluxcd addon 4.0.0 or later": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		application: _noChart
		components: argocd: {
			type: "k8s-objects"
			properties: objects: [{
				apiVersion: "source.toolkit.fluxcd.io/v1"
				kind:       "HelmRepository"
				metadata: {name: "argocd", namespace: "vela-system"}
				spec: url: "https://argoproj.github.io/argo-helm"
			}, {
				apiVersion: "helm.toolkit.fluxcd.io/v2"
				kind:       "HelmRelease"
				metadata: {name: "argocd", namespace: "vela-system"}
				spec: {
					releaseName:     "argocd"
					targetNamespace: "argocd"
					chart: spec: {chart: "argo-cd", version: "10.20.2", sourceRef: {kind: "HelmRepository", name: "argocd"}}
					values: {crds: keep: true, dex: enabled: false, notifications: enabled: false}
					// keepCRDs marks the chart's templates/ CRDs for Helm to leave at uninstall.
					postRenderers: [{kustomize: patches: [{target: kind: "CustomResourceDefinition"}]}]
				}
			}]
		}
		components: "crate-argocd": _crateDefs
		// Flux keeps the CRDs by their annotation; the keep policy is the vela installer's.
		application: spec: policies: [{name: "argocd-keep-crds"}] @contains() @not()
		plan: {
			scenarios: flux: true
			dependencies: [{name: "fluxcd", version: ">=4.0.0"}] @contains()
		}
	}
}

"refuses Argo CD installing itself, naming the installers it takes": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: error: =~"parameter installWith: conflicting values .*\"argo\""
}

"a range within the major is accepted": test.#AddonRender & {
	addon: ".."
	parameter: version: "^10.20.0"
	expect: components: argocd: properties: chart: version: "^10.20.0"
}

"refuses a chart older than 8.0.0 (Argo CD 3.0)": test.#AddonRender & {
	addon: ".."
	parameter: version: "7.9.1"
	expect: error: =~"version 7.9.1 is older than 8.0.0, the oldest this addon supports"
}

"refuses a range spanning majors": test.#AddonRender & {
	addon: ".."
	parameter: version: ">=9 <11"
	expect: error: =~"spans more than one major"
}

// Argo CD reads a KubeVela Application's health through a Lua check the chart writes into argocd-cm.
"Argo CD reads a KubeVela Application's health from its phase and its services": test.#AddonRender & {
	addon: ".."
	expect: components: argocd: properties: values: configs: cm: "resource.customizations.health.core.oam.dev_Application": =~"phase == \"running\" and #unhealthy == 0" & =~"workflowSuspending" & =~"observedGeneration"
}

"kubeVelaHealth false leaves Argo CD's default for KubeVela Applications": test.#AddonRender & {
	addon: ".."
	parameter: kubeVelaHealth: false
	expect: components: argocd: properties: values: configs?: _|_
}

"values win over the health check": test.#AddonRender & {
	addon: ".."
	parameter: values: configs: cm: "resource.customizations.health.core.oam.dev_Application": "hs = {status = \"Healthy\"}\nreturn hs"
	expect: components: argocd: properties: values: configs: cm: "resource.customizations.health.core.oam.dev_Application": "hs = {status = \"Healthy\"}\nreturn hs"
}
