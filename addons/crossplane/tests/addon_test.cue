import "vela/test"

_xrd: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "ComponentDefinition"
	metadata: {name: "crossplane-xrd", namespace: "vela-system"}
}

"installs Crossplane 2 by default, on the hub only": test.#AddonRender & {
	addon: ".."
	expect: {
		components: crossplane: {
			type: "helmchart"
			properties: {
				chart: {source: "crossplane", repoURL: "https://charts.crossplane.io/stable", version: "2.5.0"}
				release: {name: "crossplane", namespace: "crossplane-system"}
			}
		}
		application: spec: {
			policies: [{type: "topology", properties: clusters: ["local"]}] @contains()
		}
		definitions: ComponentDefinition: {
			"crossplane-provider": kind:    "ComponentDefinition"
			"crossplane-function": kind:    "ComponentDefinition"
			"crossplane-composition": kind: "ComponentDefinition"
		}
	}
}

"ships the Crossplane 2 composite resource definition and activation policy": test.#AddonRender & {
	addon: ".."
	expect: {
		auxiliaries: [
			_xrd & {spec: schematic: cue: template: =~"apiextensions.crossplane.io/v2"},
			{kind: "ComponentDefinition", metadata: name: "crossplane-activation-policy"},
		] @contains()
	}
}

"a Crossplane 1 version installs it, with the v1 composite resource definition under the same name and no activation policy": test.#AddonRender & {
	addon: ".."
	parameter: version: "1.20.15"
	expect: {
		components: crossplane: properties: chart: version: "1.20.15"
		auxiliaries: [_xrd & {spec: schematic: cue: template: =~"apiextensions.crossplane.io/v1"}] @exact()
	}
}

"a range within Crossplane 1 picks its definitions too": test.#AddonRender & {
	addon: ".."
	parameter: version: "^1.20"
	expect: {
		components: crossplane: properties: chart: version: "^1.20"
		auxiliaries: [_xrd & {spec: schematic: cue: template: =~"apiextensions.crossplane.io/v1"}] @exact()
	}
}

"takes ^2, passed to the installer as written": test.#AddonRender & {
	addon: ".."
	parameter: version: "^2"
	expect: components: crossplane: properties: chart: version: "^2"
}

"takes ~2.5.0, passed to the installer as written": test.#AddonRender & {
	addon: ".."
	parameter: version: "~2.5.0"
	expect: components: crossplane: properties: chart: version: "~2.5.0"
}

"takes 2.x, passed to the installer as written": test.#AddonRender & {
	addon: ".."
	parameter: version: "2.x"
	expect: components: crossplane: properties: chart: version: "2.x"
}

"takes >=2.3 <3, passed to the installer as written": test.#AddonRender & {
	addon: ".."
	parameter: version: ">=2.3 <3"
	expect: components: crossplane: properties: chart: version: ">=2.3 <3"
}

"takes >= 2.3, < 3.0.0, passed to the installer as written": test.#AddonRender & {
	addon: ".."
	parameter: version: ">= 2.3, < 3.0.0"
	expect: components: crossplane: properties: chart: version: ">= 2.3, < 3.0.0"
}

"takes v2.6.0, passed to the installer as written": test.#AddonRender & {
	addon: ".."
	parameter: version: "v2.6.0"
	expect: components: crossplane: properties: chart: version: "v2.6.0"
}

"refuses a range spanning two majors": test.#AddonRender & {
	addon: ".."
	parameter: version: ">=1.20 <3"
	expect: error: =~"version >=1.20 <3 spans more than one major: keep it within one, such as \\^1"
}

"refuses a range with no lower bound": test.#AddonRender & {
	addon: ".."
	parameter: version: "<3"
	expect: error: =~"version <3 has no lower bound"
}

"refuses a chart older than its major's floor": test.#AddonRender & {
	addon: ".."
	parameter: version: "1.19.4"
	expect: error: =~"version 1.19.4 is older than 1.20.0, the oldest this addon supports"
}

"refuses a range starting below its major's floor": test.#AddonRender & {
	addon: ".."
	parameter: version: "~1.19.0"
	expect: error: =~"version ~1.19.0 starts below 1.20.0, the oldest this addon supports"
}

"refuses a major it has no definitions for": test.#AddonRender & {
	addon: ".."
	parameter: version: "3.0.0"
	expect: error: =~"version 3.0.0 is major 3: this addon has definitions for major 1 and 2"
}

"refuses hyphen ranges and alternatives, which it cannot check": test.#AddonRender & {
	addon: ".."
	parameter: version: "^1.20 || ^2"
	expect: error: =~"version \\^1.20 \\|\\| \\^2 is not a chart version or a range"
}

"refuses a range from an OCI repository on the vela installer, which takes the version exactly": test.#AddonRender & {
	addon: ".."
	parameter: {version: "^2", chart: repoURL: "oci://registry.example.com/charts"}
	expect: error: =~"version \\^2 is a range, and the vela installer pulls an OCI chart by its exact version"
}

"chartInstall false still ships the definitions for the version's major": test.#AddonRender & {
	addon: ".."
	parameter: {chartInstall: false, version: "1.20.15"}
	expect: {
		components: crossplane?: _|_
		auxiliaries: [_xrd & {spec: schematic: cue: template: =~"apiextensions.crossplane.io/v1"}] @exact()
	}
}

"replicas, monitoring and args go to the chart": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, monitoring: true, args: ["--debug"]}
	expect: components: crossplane: properties: values: {replicas: 2, metrics: enabled: true, args: ["--debug"]}
}

"resources set the Crossplane pod's": test.#AddonRender & {
	addon: ".."
	parameter: resources: requests: cpu: "200m"
	expect: components: crossplane: properties: values: resourcesCrossplane: requests: cpu: "200m"
}

"placement applies to Crossplane and its RBAC manager": test.#AddonRender & {
	addon: ".."
	parameter: {nodeSelector: pool: "system", tolerations: [{key: "dedicated", operator: "Exists"}]}
	expect: components: crossplane: properties: values: {
		nodeSelector: pool: "system"
		tolerations: [{key: "dedicated", operator: "Exists"}]
		rbacManager: {nodeSelector: pool: "system", tolerations: [{key: "dedicated", operator: "Exists"}]}
	}
}

"refuses a toleration operator Kubernetes does not have": test.#AddonRender & {
	addon: ".."
	parameter: tolerations: [{key: "dedicated", operator: "Equals"}]
	expect: error: =~"parameter.tolerations.0.operator: .*empty disjunction"
}

"pulls from a mirror, with pull secrets and its CA bundle": test.#AddonRender & {
	addon: ".."
	parameter: {
		imageRegistry: "registry.example.com"
		imagePullSecrets: ["mirror-creds"]
		registryCaBundle: {name: "mirror-ca", key: "ca.crt"}
		packageCacheSize: "1Gi"
	}
	expect: components: crossplane: properties: values: {
		image: repository: "registry.example.com/crossplane/crossplane"
		imagePullSecrets: ["mirror-creds"]
		registryCaBundleConfig: {name: "mirror-ca", key: "ca.crt"}
		packageCache: sizeLimit: "1Gi"
	}
}

"sends nothing for a parameter left unset, so the chart's own default applies": test.#AddonRender & {
	addon: ".."
	expect: components: crossplane: properties: values: {
		replicas:             1
		metrics?:             _|_
		resourcesCrossplane?: _|_
		image?:               _|_
	}
}

"values pass a setting the addon has no parameter for, and override a parameter": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, values: {replicas: 3, deploymentStrategy: "Recreate"}}
	expect: components: crossplane: properties: values: {replicas: 3, deploymentStrategy: "Recreate"}
}

"affinity is typed and reaches every pod": test.#AddonRender & {
	addon: ".."
	parameter: affinity: {
		nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{
			matchExpressions: [{key: "pool", operator: "In", values: ["system"]}]
		}]
		podAntiAffinity: preferredDuringSchedulingIgnoredDuringExecution: [{
			weight: 100
			podAffinityTerm: {topologyKey: "kubernetes.io/hostname", labelSelector: matchLabels: app: "crossplane"}
		}]
	}
	expect: components: "crossplane": properties: values: {
		affinity: {
			nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{
				matchExpressions: [{key: "pool", operator: "In", values: ["system"]}]
			}]
			podAntiAffinity: preferredDuringSchedulingIgnoredDuringExecution: [{
				weight: 100
				podAffinityTerm: {topologyKey: "kubernetes.io/hostname", labelSelector: matchLabels: app: "crossplane"}
			}]
		}
		rbacManager: affinity: {
			nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{
				matchExpressions: [{key: "pool", operator: "In", values: ["system"]}]
			}]
			podAntiAffinity: preferredDuringSchedulingIgnoredDuringExecution: [{
				weight: 100
				podAffinityTerm: {topologyKey: "kubernetes.io/hostname", labelSelector: matchLabels: app: "crossplane"}
			}]
		}
	}
}


"refuses an affinity operator Kubernetes does not have": test.#AddonRender & {
	addon: ".."
	parameter: affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{
		matchExpressions: [{key: "pool", operator: "Equals", values: ["system"]}]
	}]
	expect: error: =~"matchExpressions.0.operator: .*empty disjunction"
}

"accepts cpu and memory as Kubernetes quantities": test.#AddonRender & {
	addon: ".."
	parameter: resources: {requests: {cpu: 0.5, memory: "256Mi"}, limits: {cpu: "500m", memory: "1G"}}
	expect: components: "crossplane": type: "helmchart"
}

"refuses cpu that is not a quantity": test.#AddonRender & {
	addon: ".."
	parameter: resources: requests: cpu: "lots"
	expect: error: =~"parameter.resources.requests.cpu: .*empty disjunction"
}

"refuses memory that is not a quantity": test.#AddonRender & {
	addon: ".."
	parameter: resources: limits: memory: "1 GB"
	expect: error: =~"parameter.resources.limits.memory: invalid value \"1 GB\""
}

"installWith defaults to vela, and vela without chartInstall installs nothing": test.#AddonRender & {
	addon: ".."
	parameter: {chartInstall: false, installWith: "vela"}
	expect: components: "crossplane"?: _|_
}
