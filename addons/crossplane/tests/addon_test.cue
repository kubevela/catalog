import "vela/test"

// A definition of the crossplane crate, with the identity a crate install stamps on it.
_crate: {
	_line: string
	_name: string
	apiVersion: "core.oam.dev/v1beta1"
	kind:       *"ComponentDefinition" | "TraitDefinition"
	metadata: {
		name:      "crossplane-\(_line)-\(_name)"
		namespace: "vela-system"
		labels: {
			"definition.oam.dev/crate":             "crossplane"
			"definition.oam.dev/crate-api-version": _line
			"definition.oam.dev/name":              _name
		}
		annotations: "definition.oam.dev/crate-full-name": "crossplane-\(_line)-\(_name)"
	}
	spec: {crate: "crossplane", apiVersion: _line}
}

// Each workload kind is named, since a definition the addon adds waits for its kind to be served.
_workload: {
	_type: string
	spec: workload: type: _type
}

// Each line whole, in the order the crate renders them: every definition a user needs, and on v2alpha1 the
// activation policy.
_lines: {
	v1alpha1: [
		_crate & _workload & {_line: "v1alpha1", _name: "composition", _type: "compositions.apiextensions.crossplane.io"},
		_crate & _workload & {_line: "v1alpha1", _name: "function", _type: "functions.pkg.crossplane.io"},
		_crate & _workload & {_line: "v1alpha1", _name: "provider", _type: "providers.pkg.crossplane.io"},
		_crate & {_line: "v1alpha1", _name: "runtime-config", kind: "TraitDefinition", spec: appliesToWorkloads: ["providers.pkg.crossplane.io", "functions.pkg.crossplane.io"]},
		_crate & _workload & {_line: "v1alpha1", _name: "xrd", _type: "compositeresourcedefinitions.apiextensions.crossplane.io", spec: schematic: cue: template: =~"apiextensions.crossplane.io/v1"},
	]
	v2alpha1: [
		_crate & _workload & {_line: "v2alpha1", _name: "activation-policy", _type: "managedresourceactivationpolicies.apiextensions.crossplane.io"},
		_crate & _workload & {_line: "v2alpha1", _name: "composition", _type: "compositions.apiextensions.crossplane.io"},
		_crate & _workload & {_line: "v2alpha1", _name: "function", _type: "functions.pkg.crossplane.io"},
		_crate & _workload & {_line: "v2alpha1", _name: "provider", _type: "providers.pkg.crossplane.io"},
		_crate & {_line: "v2alpha1", _name: "runtime-config", kind: "TraitDefinition", spec: appliesToWorkloads: ["providers.pkg.crossplane.io", "functions.pkg.crossplane.io"]},
		_crate & _workload & {_line: "v2alpha1", _name: "xrd", _type: "compositeresourcedefinitions.apiextensions.crossplane.io", spec: schematic: cue: template: =~"apiextensions.crossplane.io/v2"},
	]
}

// The crate's install, an Application holding one line's definitions and nothing else.
_crateApp: {
	_line: string
	properties: objects: [{
		kind: "Application"
		metadata: name: "crate-crossplane"
		spec: components: [{
			name: "crossplane-\(_line)-defs"
			properties: objects: _lines[_line]
		}]
	}]
}

// No component installs the chart.
_noChart: spec: components: [{type: "helmchart"}] @contains() @not()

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
		// Every definition is in a line, and the version picks the line.
		definitions: {} @exact()
	}
}

"Crossplane 2 ships the crossplane/v2alpha1 line alone, with the activation policy": test.#AddonRender & {
	addon: ".."
	expect: {
		plan: {
			scenarios: {"crossplane-1": false, "crossplane-2": true, "crossplane-2-chart": true}
			crates: crossplane: lines: {v1alpha1: false, v2alpha1: true}
		}
		// The crate component is named for the crate Application it holds.
		components: "crate-crossplane": _crateApp & {_line: "v2alpha1"}
	}
}

"a Crossplane 1 version installs it, with the crossplane/v1alpha1 line and no activation policy": test.#AddonRender & {
	addon: ".."
	parameter: version: "1.20.15"
	expect: {
		components: crossplane: properties: chart: version: "1.20.15"
		plan: {
			scenarios: {"crossplane-1": true, "crossplane-2": false, "crossplane-2-chart": false}
			crates: crossplane: lines: {v1alpha1: true, v2alpha1: false}
		}
		components: "crate-crossplane": _crateApp & {_line: "v1alpha1"}
	}
}

"a range within Crossplane 1 picks its definitions too": test.#AddonRender & {
	addon: ".."
	parameter: version: "^1.20"
	expect: {
		components: crossplane: properties: chart: version: "^1.20"
		components: "crate-crossplane": _crateApp & {_line: "v1alpha1"}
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
	expect: error:      =~"version >=1.20 <3 spans more than one major: keep it within one, such as \\^1"
}

"refuses a range with no lower bound": test.#AddonRender & {
	addon: ".."
	parameter: version: "<3"
	expect: error:      =~"version <3 has no lower bound"
}

"refuses a chart older than its major's floor": test.#AddonRender & {
	addon: ".."
	parameter: version: "1.19.4"
	expect: error:      =~"version 1.19.4 is older than 1.20.0, the oldest this addon supports"
}

"refuses a range starting below its major's floor": test.#AddonRender & {
	addon: ".."
	parameter: version: "~1.19.0"
	expect: error:      =~"version ~1.19.0 starts below 1.20.0, the oldest this addon supports"
}

"refuses a major it has no definitions for": test.#AddonRender & {
	addon: ".."
	parameter: version: "3.0.0"
	expect: error:      =~"version 3.0.0 is major 3: this addon has definitions for major 1 and 2"
}

"refuses hyphen ranges and alternatives, which it cannot check": test.#AddonRender & {
	addon: ".."
	parameter: version: "^1.20 || ^2"
	expect: error:      =~"version \\^1.20 \\|\\| \\^2 is not a chart version or a range"
}

"refuses a range from an OCI repository on the vela installer, which takes the version exactly": test.#AddonRender & {
	addon: ".."
	parameter: {version: "^2", chart: repoURL: "oci://registry.example.com/charts"}
	expect: error: =~"version \\^2 is a range, and the vela installer pulls an OCI chart by its exact version"
}

"chartInstall false still ships the line for the version's major": test.#AddonRender & {
	addon: ".."
	parameter: {chartInstall: false, version: "1.20.15"}
	expect: {
		application: _noChart
		components: {
			"crate-crossplane": _crateApp & {_line: "v1alpha1"}
			crossplane?:        _|_
		}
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
	expect: error: =~"tolerations.0.operator: conflicting values .*\"Equals\""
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
	expect: error: =~"matchExpressions.0.operator: conflicting values .*\"Equals\""
}

"accepts cpu and memory as Kubernetes quantities": test.#AddonRender & {
	addon: ".."
	parameter: resources: {requests: {cpu: 0.5, memory: "256Mi"}, limits: {cpu: "500m", memory: "1G"}}
	expect: components: "crossplane": type: "helmchart"
}

"refuses cpu that is not a quantity": test.#AddonRender & {
	addon: ".."
	parameter: resources: requests: cpu: "lots"
	expect: error: =~"resources.requests.cpu: conflicting values \"lots\""
}

"refuses memory that is not a quantity": test.#AddonRender & {
	addon: ".."
	parameter: resources: limits: memory: "1 GB"
	expect: error: =~"parameter.resources.limits.memory: invalid value \"1 GB\""
}

"installWith defaults to vela, and vela without chartInstall installs nothing": test.#AddonRender & {
	addon: ".."
	parameter: {chartInstall: false, installWith: "vela"}
	expect: application: _noChart
}

"the vela installer replaces the chart's CRDs rather than patching them, since a patch records a last-applied annotation": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		policies: [{
			name: "crossplane-replace-crds"
			type: "resource-update"
			properties: rules: [{
				selector: {componentNames: ["crossplane"], resourceTypes: ["CustomResourceDefinition"]}
				strategy: op: "replace"
			}]
		}] @contains()
	}
}

"Flux gets no replace policy, and the keep post-renderer, which matches nothing in a chart with no CRDs": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		application: spec: {
			policies: [{name: "crossplane-replace-crds"}] @contains() @not()
		}
		components: crossplane: properties: objects: [_, {
			spec: postRenderers: [{kustomize: patches: [{target: kind: "CustomResourceDefinition"}]}]
		}]
	}
}
