import "vela/test"

// No component installs the chart.
_noChart: spec: components: [{type: "helmchart"}] @contains() @not()

// The identity a crate install stamps on each of the volcano crate's v1alpha1 definitions, which Applications name as
// volcano/v1alpha1/<name>.
_crate: {
	kind:  string
	_name: string
	metadata: {
		name: "volcano-v1alpha1-\(_name)"
		labels: {
			"definition.oam.dev/crate":             "volcano"
			"definition.oam.dev/crate-api-version": "v1alpha1"
			"definition.oam.dev/name":              _name
		}
		annotations: "definition.oam.dev/crate-full-name": "volcano-v1alpha1-\(_name)"
	}
	spec: {crate: "volcano", apiVersion: "v1alpha1"}
}

// The crate's install: an Application holding the v1alpha1 line's definitions.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-volcano"
	spec: components: [{
		name: "volcano-v1alpha1-defs"
		properties: objects: [
			_crate & {kind: "ComponentDefinition", _name: "cron-job"},
			_crate & {kind: "ComponentDefinition", _name: "job"},
			_crate & {kind: "ComponentDefinition", _name: "queue"},
			_crate & {kind: "TraitDefinition", _name: "scheduling"},
		]
	}]
}]

"installs the pinned chart from its repository, one replica of each": test.#AddonRender & {
	addon: ".."
	expect: {
		components: volcano: {
			type: "helmchart"
			properties: {
				chart: {source: "volcano", repoURL: "https://volcano-sh.github.io/helm-charts", version: "1.16.1"}
				release: {name: "volcano", namespace: "volcano-system"}
				// The chart's CRDs are templates, which Helm upgrades: nothing is skipped.
				options?: _|_
				values: {
					custom: {
						scheduler_replicas:        1
						controller_replicas:       1
						admission_replicas:        1
						hypernode_controller_mode: "controller-manager"
						scheduler_name:            "volcano"
						leader_elect_enable?:      _|_
						colocation_enable?:        _|_
					}
					basic?: _|_
				}
			}
		}
		// The crate component is named for the crate Application it holds.
		components: "crate-volcano": _crateDefs
		// The shared install's check step, and 1.0.0's three definitions, kept as released.
		definitions: {
			WorkflowStepDefinition: "volcano-install-check": _
			ComponentDefinition: {"volcano-job": _, "volcano-pod-group": _, "volcano-queue": _}
		} @exact()
	}
}

"deploys to every cluster unless clusters are named, as 1.0.0 did": test.#AddonRender & {
	addon: ".."
	expect: application: spec: policies: [{type: "topology", name: "deploy-volcano", properties: clusterLabelSelector: {}}] @contains()
}

"deploys to the named clusters, as 1.0.0 did": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["local", "gpu-1"]
	expect: application: spec: policies: [{type: "topology", name: "deploy-volcano", properties: clusters: ["local", "gpu-1"]}] @contains()
}

"namespace is where the chart installs, as it was where 1.0.0 did": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "batch-system"
	expect: components: volcano: properties: release: namespace: "batch-system"
}

"chartInstall false installs no chart, but still ships the definitions": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		application: _noChart
		components: "crate-volcano": _crateDefs
	}
}

"refuses installWith without chartInstall": test.#AddonRender & {
	addon: ".."
	parameter: {chartInstall: false, installWith: "flux"}
	expect: error: =~"installWith has no effect with chartInstall false"
}

"installWith flux reads the chart from a HelmRepository, keeping the CRDs on uninstall": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: components: volcano: {
		type: "k8s-objects"
		properties: objects: [{
			apiVersion: "source.toolkit.fluxcd.io/v1"
			kind:       "HelmRepository"
			metadata: {name: "volcano", namespace: "vela-system"}
			spec: {url: "https://volcano-sh.github.io/helm-charts", type?: _|_}
		}, {
			apiVersion: "helm.toolkit.fluxcd.io/v2"
			kind:       "HelmRelease"
			spec: {
				releaseName:     "volcano"
				targetNamespace: "volcano-system"
				chart: spec: {chart: "volcano", version: "1.16.1"}
				values: custom: scheduler_replicas: 1
				// NamespaceQueue's CRD carries no keep policy of its own.
				postRenderers: [{kustomize: patches: [{
					target: kind: "CustomResourceDefinition"
					patch: =~"helm.sh/resource-policy: keep"
				}]}]
			}
		}]
	}
}

"installWith flux waits for the HelmRelease to be Ready": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: application: spec: workflow: steps: [{
		name: "install-ready"
		type: "volcano-install-check"
		properties: {check: "ready", installWith: "flux", namespace: "volcano-system", charts: [{name: "volcano", release: "volcano"}]}
	}] @contains()
}

"installWith argo renders an Argo CD Application with the values as YAML": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: components: volcano: {
		type: "k8s-objects"
		properties: objects: [{
			apiVersion: "argoproj.io/v1alpha1"
			kind:       "Application"
			spec: {
				source: {
					repoURL:        "https://volcano-sh.github.io/helm-charts"
					chart:          "volcano"
					targetRevision: "1.16.1"
					helm: {releaseName: "volcano", values: =~"\n  scheduler_replicas: 1\n"}
				}
				destination: namespace: "volcano-system"
			}
		}]
	}
}

"a fresh enable checks nothing else owns the release first": test.#AddonRender & {
	addon: ".."
	expect: application: spec: workflow: steps: [{
		name: "install-owners"
		type: "volcano-install-check"
		properties: {check: "owners", installWith: "vela", namespace: "volcano-system"}
	}, {name: "deploy-deploy-volcano", type: "deploy"}] @contains()
}

"an exact version overrides the pin": test.#AddonRender & {
	addon: ".."
	parameter: version: "1.15.4"
	expect: components: volcano: properties: chart: version: "1.15.4"
}

"takes a range within the major, which every installer resolves": test.#AddonRender & {
	addon: ".."
	parameter: version: "~1.16.0"
	expect: components: volcano: properties: chart: version: "~1.16.0"
}

"refuses a range with no upper bound": test.#AddonRender & {
	addon: ".."
	parameter: version: ">=1.16.0"
	expect: error:      =~"version >=1.16.0 has no upper bound, so it would move to the next major: bound it, such as \\^1"
}

"refuses a chart older than 1.14.0": test.#AddonRender & {
	addon: ".."
	parameter: version: "1.13.2"
	expect: error:      =~"version 1.13.2 is older than 1.14.0, the oldest this addon supports"
}

"refuses another major, which has no definitions here": test.#AddonRender & {
	addon: ".."
	parameter: version: "2.0.0"
	expect: error:      =~"version 2.0.0 is major 2: this addon has definitions for major 1"
}

"never garbage-collects the chart's CRDs, so disabling keeps every Job and Queue": test.#AddonRender & {
	addon: ".."
	expect: application: spec: policies: [{
		name: "volcano-keep-crds"
		type: "garbage-collect"
		properties: rules: [{
			selector: {componentNames: ["volcano"], resourceTypes: ["CustomResourceDefinition"]}
			strategy: "never"
		}]
	}] @contains()
}

"releaseName takes over an existing release": test.#AddonRender & {
	addon: ".."
	parameter: releaseName: "volcano-prod"
	expect: components: volcano: properties: release: name: "volcano-prod"
}

"replicas sets the scheduler's, the controllers' and the admission's, with leader election above one": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 2
	expect: components: volcano: properties: values: custom: {
		scheduler_replicas:            2
		controller_replicas:           2
		admission_replicas:            2
		hypernode_controller_replicas: 2
		leader_elect_enable:           true
	}
}

"refuses no replicas": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 0
	expect: error:       =~"replicas"
}

"schedulerName names the scheduler, and what the controllers and admission set": test.#AddonRender & {
	addon: ".."
	parameter: schedulerName: "batch"
	expect: components: volcano: properties: values: custom: scheduler_name: "batch"
}

"hyperNodes runs the HyperNode controller on its own": test.#AddonRender & {
	addon: ".."
	parameter: hyperNodes: "standalone"
	expect: components: volcano: properties: values: custom: hypernode_controller_mode: "standalone"
}

"refuses a HyperNode mode the chart doesn't have": test.#AddonRender & {
	addon: ".."
	parameter: hyperNodes: "agent"
	expect: error:         =~"hyperNodes"
}

"colocation runs the agent on every node": test.#AddonRender & {
	addon: ".."
	parameter: colocation: true
	expect: components: volcano: properties: values: custom: colocation_enable: true
}

"resources reach every Volcano component": test.#AddonRender & {
	addon: ".."
	parameter: resources: {requests: {cpu: "250m", memory: "256Mi"}, limits: memory: "1Gi"}
	expect: components: volcano: properties: values: custom: {
		scheduler_resources: {requests: {cpu: "250m", memory: "256Mi"}, limits: memory: "1Gi"}
		controller_resources: {requests: {cpu: "250m", memory: "256Mi"}, limits: memory: "1Gi"}
		admission_resources: {requests: {cpu: "250m", memory: "256Mi"}, limits: memory: "1Gi"}
		hypernode_controller_resources: {requests: {cpu: "250m", memory: "256Mi"}, limits: memory: "1Gi"}
		agent_resources?: _|_
	}
}

"refuses memory that isn't a quantity": test.#AddonRender & {
	addon: ".."
	parameter: resources: requests: memory: "lots"
	expect: error: =~"memory"
}

"placement reaches every Volcano component but the colocation agent, which runs on every node": test.#AddonRender & {
	addon: ".."
	parameter: {
		nodeSelector: pool: "system"
		tolerations: [{key: "dedicated", value: "system", effect: "NoSchedule"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{
			matchExpressions: [{key: "pool", operator: "In", values: ["system"]}]
		}]
	}
	expect: components: volcano: properties: values: custom: {
		for c in ["scheduler", "controller", "admission", "hypernode_controller"] {
			"\(c)_ns": pool: "system"
			"\(c)_tolerations": [{key: "dedicated", operator: "Equal", value: "system", effect: "NoSchedule"}]
			"\(c)_affinity": nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{
				matchExpressions: [{key: "pool", operator: "In", values: ["system"]}]
			}]
		}
		default_ns?:          _|_
		default_tolerations?: _|_
		default_affinity?:    _|_
		agent_ns?:            _|_
	}
}

"refuses a toleration effect Kubernetes does not have": test.#AddonRender & {
	addon: ".."
	parameter: tolerations: [{key: "dedicated", effect: "NoRun"}]
	expect: error: =~"parameter tolerations.0.effect: .*conflicting values"
}

"pulls every image from a mirror with a pull secret": test.#AddonRender & {
	addon: ".."
	parameter: {imageRegistry: "registry.example.com/", imagePullSecret: "mirror-creds"}
	expect: components: volcano: properties: values: basic: {
		image_registry:    "registry.example.com"
		image_pull_secret: "mirror-creds"
	}
}

"values override what the parameters set": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, values: custom: scheduler_replicas: 3}
	expect: components: volcano: properties: values: custom: {
		scheduler_replicas:  3
		controller_replicas: 2
	}
}

"values pass a setting the addon has no parameter for": test.#AddonRender & {
	addon: ".."
	parameter: values: custom: scheduler_config_override: "actions: \"enqueue, allocate, backfill\"\n"
	expect: components: volcano: properties: values: custom: {
		scheduler_config_override: "actions: \"enqueue, allocate, backfill\"\n"
		scheduler_replicas:        1
	}
}

"sends nothing for a parameter left unset, so the chart's own default applies": test.#AddonRender & {
	addon: ".."
	expect: components: volcano: properties: values: {
		basic?: _|_
		custom: {
			leader_elect_enable?:            _|_
			colocation_enable?:              _|_
			scheduler_resources?:            _|_
			controller_resources?:           _|_
			admission_resources?:            _|_
			hypernode_controller_resources?: _|_
			scheduler_ns?:                   _|_
			scheduler_tolerations?:          _|_
			scheduler_affinity?:             _|_
		}
	}
}

"installed with Flux, it needs fluxcd 4.0.0 or later, the first with HelmRelease v2": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: plan: {
		scenarios: {flux: true, argo: false, "volcano-chart": true}
		dependencies: [{name: "fluxcd", version: ">=4.0.0", scenarios: ["flux"]}]
	}
}

"installed with Argo CD, it needs argocd 1.0.0 or later": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: plan: {
		scenarios: {flux: false, argo: true}
		dependencies: [{name: "argocd", version: ">=1.0.0", scenarios: ["argo"]}]
	}
}

"by default it needs no other addon": test.#AddonRender & {
	addon: ".."
	expect: plan: dependencies?: _|_
}

"definitions alone carry no Kubernetes floor of the chart's": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: plan: scenarios: "volcano-chart": false
}
