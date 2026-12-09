import "vela/test"

// The identity a crate install stamps on each of the hami crate's v1alpha1 definitions, which Applications name as
// hami/v1alpha1/<name>.
_crate: {
	kind:  string
	_name: string
	metadata: {
		name: "hami-v1alpha1-\(_name)"
		labels: {
			"definition.oam.dev/crate":             "hami"
			"definition.oam.dev/crate-api-version": "v1alpha1"
			"definition.oam.dev/name":              _name
		}
		annotations: "definition.oam.dev/crate-full-name": "hami-v1alpha1-\(_name)"
	}
	spec: {crate: "hami", apiVersion: "v1alpha1"}
}

// The crate's install: an Application holding the v1alpha1 line's definitions.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-hami"
	spec: components: [{
		name: "hami-v1alpha1-defs"
		properties: objects: [
			_crate & {kind: "TraitDefinition", _name: "gpu-share"},
		]
	}]
}]

// No component installs the chart.
_noChart: spec: components: [{type: "helmchart"}] @contains() @not()

"installs the pinned chart": test.#AddonRender & {
	addon: ".."
	expect: {
		components: hami: {
			type: "helmchart"
			properties: {
				chart: {source: "hami", repoURL: "https://project-hami.github.io/HAMi", version: "2.11.0"}
				release: {name: "hami", namespace: "hami-system"}
				values: {
					schedulerName: "hami-scheduler"
					scheduler: {
						replicas: 1
						defaultSchedulerPolicy: {nodeSchedulerPolicy: "binpack", gpuSchedulerPolicy: "spread"}
					}
					devicePlugin: {enabled: true, nvidiaNodeSelector: {gpu: "on"} @exact()}
					devices: nvidia: {deviceSplitCount: 10, deviceMemoryScaling: 1, defaultMemory: 0, defaultCores: 0, gpuCorePolicy: "default"}
				}
			}
		}
		// The crate component is named for the crate Application it holds.
		components: "crate-hami": _crateDefs
		// The shared install's check step alone.
		definitions: {WorkflowStepDefinition: "hami-install-check": _} @exact()
	}
}

"deploys to every cluster unless clusters are named": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		policies: [{type: "topology", properties: clusterLabelSelector: {}}] @contains()
	}
}

"deploys to the named clusters": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["gpu-1"]
	expect: application: spec: {
		policies: [{type: "topology", properties: clusters: ["gpu-1"]}] @contains()
	}
}

"has no CRDs to keep": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		policies: [{type: "garbage-collect"}] @contains() @not()
	}
}

"chartInstall false installs no chart, but still ships the trait": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		application: _noChart
		components: "crate-hami": _crateDefs
	}
}

"refuses installWith without chartInstall": test.#AddonRender & {
	addon: ".."
	parameter: {chartInstall: false, installWith: "argo"}
	expect: error: =~"installWith has no effect with chartInstall false"
}

"installWith flux renders a HelmRepository and a HelmRelease": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: components: hami: {
		type: "k8s-objects"
		properties: objects: [{
			kind: "HelmRepository"
			spec: {url: "https://project-hami.github.io/HAMi", type?: _|_}
		}, {
			kind: "HelmRelease"
			spec: {
				releaseName:     "hami"
				targetNamespace: "hami-system"
				chart: spec: {chart: "hami", version: "2.11.0"}
				values: devicePlugin: nvidiaNodeSelector: gpu: "on"
			}
		}]
	}
}

"installWith argo renders an Argo CD Application": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: components: hami: properties: objects: [{
		kind: "Application"
		spec: {
			source: {repoURL: "https://project-hami.github.io/HAMi", chart: "hami", targetRevision: "2.11.0", helm: values: =~"deviceSplitCount: 10\n"}
			destination: namespace: "hami-system"
		}
	}]
}

"an exact version overrides the pin": test.#AddonRender & {
	addon: ".."
	parameter: version: "2.11.1"
	expect: components: hami: properties: chart: version: "2.11.1"
}

"takes a range within the minor on every installer": test.#AddonRender & {
	addon: ".."
	parameter: version: "~2.11.0"
	expect: components: hami: properties: chart: version: "~2.11.0"
}

"refuses a chart older than 2.11.0, whose values sit at other paths": test.#AddonRender & {
	addon: ".."
	parameter: version: "2.10.0"
	expect: error:      =~"version 2.10.0 is older than 2.11.0, the oldest this addon supports"
}

"refuses major 3, which the addon has no trait for yet": test.#AddonRender & {
	addon: ".."
	parameter: version: "3.0.0"
	expect: error:      =~"version 3.0.0 is major 3: this addon has definitions for major 2"
}

"refuses a range with no upper bound": test.#AddonRender & {
	addon: ".."
	parameter: version: ">=2.11.0"
	expect: error:      =~"has no upper bound"
}

"the release follows the namespace": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "kube-system"
	expect: components: hami: properties: release: namespace: "kube-system"
}

"replicas sets the scheduler's, which brings the chart's PodDisruptionBudget": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 2
	expect: components: hami: properties: values: scheduler: replicas: 2
}

"monitoring adds the chart's ServiceMonitors": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: hami: properties: values: prometheus: enabled: true
}

"gpuNodeLabels pick the nodes the device plugin runs on": test.#AddonRender & {
	addon: ".."
	parameter: gpuNodeLabels: {"nvidia.com/gpu.present": "true"}
	expect: components: hami: properties: values: devicePlugin: {
		nvidiaNodeSelector: {"nvidia.com/gpu.present": "true"} @exact()
	}
}

"splitCount, memoryScaling and the defaults reach the NVIDIA config": test.#AddonRender & {
	addon: ".."
	parameter: {splitCount: 4, memoryScaling: 1.5, defaultMemory: 4096, defaultCores: 25, corePolicy: "force"}
	expect: components: hami: properties: values: devices: nvidia: {
		deviceSplitCount:    4
		deviceMemoryScaling: 1.5
		defaultMemory:       4096
		defaultCores:        25
		gpuCorePolicy:       "force"
	}
}

"refuses a split count of 0": test.#AddonRender & {
	addon: ".."
	parameter: splitCount: 0
	expect: error:         =~"splitCount"
}

"refuses a core default over 100": test.#AddonRender & {
	addon: ".."
	parameter: defaultCores: 120
	expect: error:           =~"defaultCores"
}

"both scheduling policies": test.#AddonRender & {
	addon: ".."
	parameter: {nodePolicy: "spread", gpuPolicy: "topology-aware"}
	expect: components: hami: properties: values: scheduler: defaultSchedulerPolicy: {nodeSchedulerPolicy: "spread", gpuSchedulerPolicy: "topology-aware"}
}

"refuses a policy HAMi does not have": test.#AddonRender & {
	addon: ".."
	parameter: gpuPolicy: "random"
	expect: error:        =~"gpuPolicy"
}

"schedulerName renames the scheduler": test.#AddonRender & {
	addon: ".."
	parameter: schedulerName: "gpu-scheduler"
	expect: components: hami: properties: values: schedulerName: "gpu-scheduler"
}

"excludeNamespaces keep the webhook out of them": test.#AddonRender & {
	addon: ".."
	parameter: excludeNamespaces: ["monitoring"]
	expect: components: hami: properties: values: scheduler: admissionWebhook: whitelistNamespaces: ["monitoring"]
}

"devicePlugin false runs the scheduler alone": test.#AddonRender & {
	addon: ".."
	parameter: devicePlugin: false
	expect: components: hami: properties: values: devicePlugin: enabled: false
}

"scheduler placement and resources reach both its containers": test.#AddonRender & {
	addon: ".."
	parameter: {
		nodeSelector: pool: "system"
		tolerations: [{key: "dedicated", value: "system", effect: "NoSchedule"}]
		resources: requests: {cpu: "100m", memory: "128Mi"}
	}
	expect: components: hami: properties: values: scheduler: {
		nodeSelector: pool: "system"
		tolerations: [{key: "dedicated", operator: "Equal", value: "system", effect: "NoSchedule"}]
		kubeScheduler: resources: requests: {cpu: "100m", memory: "128Mi"}
		extender: resources: requests: {cpu: "100m", memory: "128Mi"}
	}
}

"devicePluginTolerations replace the chart's": test.#AddonRender & {
	addon: ".."
	parameter: devicePluginTolerations: [{key: "gpu", operator: "Exists"}]
	expect: components: hami: properties: values: devicePlugin: tolerations: [{key: "gpu", operator: "Exists"}]
}

"refuses a toleration effect Kubernetes does not have": test.#AddonRender & {
	addon: ".."
	parameter: tolerations: [{key: "dedicated", effect: "NoRun"}]
	expect: error: =~"parameter tolerations.0.effect: .*conflicting values"
}

"pulls every image from a mirror with pull secrets": test.#AddonRender & {
	addon: ".."
	parameter: {imageRegistry: "registry.example.com", imagePullSecrets: ["mirror-creds"]}
	expect: components: hami: properties: values: global: {imageRegistry: "registry.example.com", imagePullSecrets: ["mirror-creds"]}
}

"values override what the parameters set": test.#AddonRender & {
	addon: ".."
	parameter: {splitCount: 4, values: devices: nvidia: deviceSplitCount: 8}
	expect: components: hami: properties: values: devices: nvidia: deviceSplitCount: 8
}

"values replace the GPU node labels rather than adding to them": test.#AddonRender & {
	addon: ".."
	parameter: values: devicePlugin: nvidiaNodeSelector: gpu: "yes"
	expect: components: hami: properties: values: devicePlugin: {
		nvidiaNodeSelector: {gpu: "yes"} @exact()
	}
}

"sends nothing for a parameter left unset, so the chart's own default applies": test.#AddonRender & {
	addon: ".."
	expect: components: hami: properties: values: {
		prometheus?: _|_
		global?:     _|_
		scheduler: {
			nodeSelector?:     _|_
			tolerations?:      _|_
			kubeScheduler?:    _|_
			admissionWebhook?: _|_
		}
		devicePlugin: tolerations?: _|_
	}
}
