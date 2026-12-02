import "vela/test"

// No component installs the chart.
_noChart: spec: components: [{type: "helmchart"}] @contains() @not()

// The identity a crate install stamps on each of the fluxcd crate's v1alpha1 definitions, which Applications name
// as fluxcd/v1alpha1/<name>.
_crate: {
	kind:  string
	_name: string
	metadata: {
		name: "fluxcd-v1alpha1-\(_name)"
		labels: {
			"definition.oam.dev/crate":             "fluxcd"
			"definition.oam.dev/crate-api-version": "v1alpha1"
			"definition.oam.dev/name":              _name
		}
	}
	spec: {crate: "fluxcd", apiVersion: "v1alpha1"}
}

// The crate's install: an Application holding the v1alpha1 line's definitions.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-fluxcd"
	spec: components: [{
		name: "fluxcd-v1alpha1-defs"
		properties: objects: [
			_crate & {kind: "ComponentDefinition", _name: "alert"},
			_crate & {kind: "ComponentDefinition", _name: "bucket"},
			_crate & {kind: "ComponentDefinition", _name: "git-repository"},
			_crate & {kind: "ComponentDefinition", _name: "helm-release"},
			_crate & {kind: "ComponentDefinition", _name: "helm-repository"},
			_crate & {kind: "ComponentDefinition", _name: "image-policy"},
			_crate & {kind: "ComponentDefinition", _name: "image-repository"},
			_crate & {kind: "ComponentDefinition", _name: "image-update-automation"},
			_crate & {kind: "ComponentDefinition", _name: "kustomization"},
			_crate & {kind: "ComponentDefinition", _name: "oci-repository"},
			_crate & {kind: "ComponentDefinition", _name: "provider"},
			_crate & {kind: "ComponentDefinition", _name: "receiver"},
		]
	}]
}]

// Every controller the chart can run, by its values key.
_all: ["sourceController", "helmController", "kustomizeController", "notificationController", "imageReflectionController", "imageAutomationController"]

"installs the pinned flux2 chart, every controller on, CRDs kept": test.#AddonRender & {
	addon: ".."
	expect: {
		components: fluxcd: {
			type: "helmchart"
			properties: {
				chart: {source: "flux2", repoURL: "https://fluxcd-community.github.io/helm-charts", version: "2.20.0"}
				release: {name: "fluxcd", namespace: "flux-system"}
				values: {
					crds: annotations: "helm.sh/resource-policy": "keep"
					for c in _all {(c): create: true}
					sourceWatcher?:    _|_
					imagePullSecrets?: _|_
					prometheus?:       _|_
					cli?:              _|_
				}
			}
		}
		components: "crate-fluxcd": _crateDefs
		application: spec: policies: [
			{type: "garbage-collect", name: "fluxcd-keep-crds", properties: rules: [{selector: {componentNames: ["fluxcd"], resourceTypes: ["CustomResourceDefinition"]}, strategy: "never"}]},
			{type: "topology", name: "deploy-fluxcd", properties: clusterLabelSelector: {}},
		] @contains()
	}
}

"ships fluxcd 3.x's definitions, config template and UI schemas, beside the crate": test.#AddonRender & {
	addon: ".."
	expect: {
		plan: definitions: {
			"fluxcd/v1alpha1/kustomization":           true
			"fluxcd/v1alpha1/image-repository":        true
			"fluxcd/v1alpha1/image-policy":            true
			"fluxcd/v1alpha1/image-update-automation": true
			"fluxcd/v1alpha1/provider":                true
			"fluxcd/v1alpha1/alert":                   true
			"fluxcd/v1alpha1/receiver":                true
			kustomize:                                 true
			"kustomize-patch":                         true
			"kustomize-json-patch":                    true
			"kustomize-strategy-merge":                true
		}
		definitions: {
			ComponentDefinition: {
				helm: spec: workload: type:      "autodetects.core.oam.dev"
				kustomize: spec: workload: type: "autodetects.core.oam.dev"
			}
			TraitDefinition: {
				"helm-labels": {}
				"kustomize-patch": {}
				"kustomize-json-patch": {}
				"kustomize-strategy-merge": {}
			}
		}
	}
}

"onlyHelmComponents runs the source and helm controllers alone, and drops the definitions that need the rest": test.#AddonRender & {
	addon: ".."
	parameter: onlyHelmComponents: true
	expect: {
		plan: {
			scenarios: {gitops: false, notifications: false}
			definitions: {
				"fluxcd/v1alpha1/kustomization":           false
				"fluxcd/v1alpha1/image-repository":        false
				"fluxcd/v1alpha1/image-policy":            false
				"fluxcd/v1alpha1/image-update-automation": false
				"fluxcd/v1alpha1/provider":                false
				"fluxcd/v1alpha1/alert":                   false
				"fluxcd/v1alpha1/receiver":                false
				kustomize:                                 false
				"kustomize-patch":                         false
				"kustomize-json-patch":                    false
				"kustomize-strategy-merge":                false
			}
		}
		components: fluxcd: properties: values: {
			sourceController: create:          true
			helmController: create:            true
			kustomizeController: create:       false
			notificationController: create:    false
			imageReflectionController: create: false
			imageAutomationController: create: false
		}
		components: "crate-fluxcd": properties: objects: [{spec: components: [{properties: objects: [
			_crate & {kind: "ComponentDefinition", _name: "bucket"},
			_crate & {kind: "ComponentDefinition", _name: "git-repository"},
			_crate & {kind: "ComponentDefinition", _name: "helm-release"},
			_crate & {kind: "ComponentDefinition", _name: "helm-repository"},
			_crate & {kind: "ComponentDefinition", _name: "oci-repository"},
		]}]}]
		definitions: {
			ComponentDefinition: {helm: {}, kustomize?: _|_}
			TraitDefinition: {"helm-labels": {}, "kustomize-patch"?: _|_, "kustomize-json-patch"?: _|_, "kustomize-strategy-merge"?: _|_}
		}
	}
}

"notifications false leaves the notification controller and its definitions out, and nothing else": test.#AddonRender & {
	addon: ".."
	parameter: notifications: false
	expect: {
		plan: {
			scenarios: {gitops: true, notifications: false}
			definitions: {
				"fluxcd/v1alpha1/provider":      false
				"fluxcd/v1alpha1/alert":         false
				"fluxcd/v1alpha1/receiver":      false
				"fluxcd/v1alpha1/kustomization": true
			}
		}
		components: fluxcd: properties: values: {
			notificationController: create: false
			kustomizeController: create:    true
			helmController: create:         true
		}
	}
}

"imageRegistry moves every image, the CLI's too": test.#AddonRender & {
	addon: ".."
	parameter: imageRegistry: "registry.example.com/"
	expect: components: fluxcd: properties: values: {
		sourceController: image:          "registry.example.com/fluxcd/source-controller"
		helmController: image:            "registry.example.com/fluxcd/helm-controller"
		kustomizeController: image:       "registry.example.com/fluxcd/kustomize-controller"
		notificationController: image:    "registry.example.com/fluxcd/notification-controller"
		imageReflectionController: image: "registry.example.com/fluxcd/image-reflector-controller"
		imageAutomationController: image: "registry.example.com/fluxcd/image-automation-controller"
		cli: image:                       "registry.example.com/fluxcd/flux-cli"
	}
}

"fluxcd 3.x's registry is used as imageRegistry": test.#AddonRender & {
	addon: ".."
	parameter: registry: "mirror.example.com"
	expect: components: fluxcd: properties: values: helmController: image: "mirror.example.com/fluxcd/helm-controller"
}

"imageRegistry wins over fluxcd 3.x's registry": test.#AddonRender & {
	addon: ".."
	parameter: {registry: "old.example.com", imageRegistry: "new.example.com"}
	expect: components: fluxcd: properties: values: helmController: image: "new.example.com/fluxcd/helm-controller"
}

"fluxcd 3.x's empty registry leaves the images where they are": test.#AddonRender & {
	addon: ".."
	parameter: registry: ""
	expect: components: fluxcd: properties: values: helmController: image?: _|_
}

"resources, node selector, tolerations, affinity and priority class reach every controller": test.#AddonRender & {
	addon: ".."
	parameter: {
		resources: requests: {cpu: "50m", memory: "64Mi"}
		nodeSelector: pool: "system"
		tolerations: [{key: "dedicated", value: "system", effect: "NoSchedule"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool", operator: "In", values: ["system"]}]}]
		priorityClassName: "system-cluster-critical"
	}
	expect: components: fluxcd: properties: values: {
		for c in _all {
			(c): {
				resources: requests: {cpu: "50m", memory: "64Mi"}
				nodeSelector: pool: "system"
				tolerations: [{key: "dedicated", operator: "Equal", value: "system", effect: "NoSchedule"}]
				affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool", operator: "In", values: ["system"]}]}]
				priorityClassName: "system-cluster-critical"
			}
		}
		cli: {nodeSelector: pool: "system", tolerations: [{key: "dedicated"}]}
	}
}

"imagePullSecrets become the chart's list": test.#AddonRender & {
	addon: ".."
	parameter: imagePullSecrets: ["mirror-creds"]
	expect: components: fluxcd: properties: values: imagePullSecrets: [{name: "mirror-creds"}]
}

"monitoring adds the chart's PodMonitor": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: fluxcd: properties: values: prometheus: podMonitor: create: true
}

"keepCRDs false neither annotates the CRDs nor keeps them from KubeVela's clean-up": test.#AddonRender & {
	addon: ".."
	parameter: keepCRDs: false
	expect: {
		components: fluxcd: properties: values: crds?: _|_
		application: spec: policies: [{name: "fluxcd-keep-crds"}] @contains() @not()
	}
}

"fluxcd 3.x's controller options become each controller's extra arguments": test.#AddonRender & {
	addon: ".."
	parameter: {
		helmControllerOptions: ["--concurrent=10"]
		sourceControllerOptions: ["--storage-adv-addr=source.flux-system.svc"]
		kustomizeControllerOptions: ["--concurrent=8"]
		imageReflectorControllerOptions: ["--aws-autologin-for-ecr"]
		imageAutomationControllerOptions: ["--log-level=debug"]
	}
	expect: components: fluxcd: properties: values: {
		helmController: container: additionalArgs: ["--concurrent=10"]
		sourceController: container: additionalArgs: ["--storage-adv-addr=source.flux-system.svc"]
		kustomizeController: container: additionalArgs: ["--concurrent=8"]
		imageReflectionController: container: additionalArgs: ["--aws-autologin-for-ecr"]
		imageAutomationController: container: additionalArgs: ["--log-level=debug"]
		notificationController: container?: _|_
	}
}

"the namespace moves the release": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "gitops"
	expect: components: fluxcd: properties: release: {name: "fluxcd", namespace: "gitops"}
}

"values win over a parameter's mapping": test.#AddonRender & {
	addon: ".."
	parameter: {
		monitoring: true
		values: {prometheus: podMonitor: create: false, helmController: create: true, watchAllNamespaces: false}
	}
	expect: components: fluxcd: properties: values: {
		prometheus: podMonitor: create: false
		watchAllNamespaces: false
	}
}

"named clusters replace every cluster": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["local", "edge"]
	expect: application: spec: policies: [{type: "topology", name: "deploy-fluxcd", properties: {clusters: ["local", "edge"], clusterLabelSelector?: _|_}}] @contains()
}

"chartInstall false installs no chart, but still ships the definitions": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		application: _noChart
		components: "crate-fluxcd": _crateDefs
		definitions: ComponentDefinition: helm: {}
	}
}

"refuses Flux installing itself": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: error: =~"the fluxcd addon installs Flux with the vela installer only, not flux: set installWith vela"
}

"refuses Argo CD as the installer too": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: error: =~"installs Flux with the vela installer only, not argo"
}

"a range within the major is accepted": test.#AddonRender & {
	addon: ".."
	parameter: version: "^2.20.0"
	expect: components: fluxcd: properties: chart: version: "^2.20.0"
}

"refuses a chart older than 2.17.0 (Flux 2.7), whose APIs the definitions don't match": test.#AddonRender & {
	addon: ".."
	parameter: version: "2.16.4"
	expect: error: =~"version 2.16.4 is older than 2.17.0, the oldest this addon supports"
}

"refuses a range starting below 2.17.0": test.#AddonRender & {
	addon: ".."
	parameter: version: ">=2.13 <3"
	expect: error: =~"version >=2.13 <3 starts below 2.17.0"
}

"refuses a version it cannot read": test.#AddonRender & {
	addon: ".."
	parameter: version: "latest"
	expect: error: =~"parameter.version: \"latest\" is not a version or a version range"
}

"the source watcher is off by default, with its definition": test.#AddonRender & {
	addon: ".."
	expect: {
		plan: {
			scenarios: "source-watcher": false
			definitions: "fluxcd/v1alpha1/artifact-generator": false
		}
		components: fluxcd: properties: values: sourceWatcher?: _|_
	}
}

"sourceWatcher runs the source watcher, with the pod settings, and installs artifact-generator": test.#AddonRender & {
	addon: ".."
	parameter: {sourceWatcher: true, imageRegistry: "registry.example.com", nodeSelector: pool: "system", sourceControllerOptions: ["--concurrent=4"]}
	expect: {
		plan: {
			scenarios: "source-watcher": true
			definitions: "fluxcd/v1alpha1/artifact-generator": true
		}
		components: fluxcd: properties: values: sourceWatcher: {
			create: true
			image:  "registry.example.com/fluxcd/source-watcher"
			nodeSelector: pool: "system"
			container?: _|_
		}
		components: "crate-fluxcd": properties: objects: [{spec: components: [{properties: objects: [
			_crate & {kind: "ComponentDefinition", _name: "alert"},
			_crate & {kind: "ComponentDefinition", _name: "artifact-generator"},
			_crate & {kind: "ComponentDefinition", _name: "bucket"},
			_crate & {kind: "ComponentDefinition", _name: "git-repository"},
			_crate & {kind: "ComponentDefinition", _name: "helm-release"},
			_crate & {kind: "ComponentDefinition", _name: "helm-repository"},
			_crate & {kind: "ComponentDefinition", _name: "image-policy"},
			_crate & {kind: "ComponentDefinition", _name: "image-repository"},
			_crate & {kind: "ComponentDefinition", _name: "image-update-automation"},
			_crate & {kind: "ComponentDefinition", _name: "kustomization"},
			_crate & {kind: "ComponentDefinition", _name: "oci-repository"},
			_crate & {kind: "ComponentDefinition", _name: "provider"},
			_crate & {kind: "ComponentDefinition", _name: "receiver"},
		]}]}]
	}
}

"sourceWatcher stays on with onlyHelmComponents, for HelmReleases to take its artifacts": test.#AddonRender & {
	addon: ".."
	parameter: {sourceWatcher: true, onlyHelmComponents: true}
	expect: {
		plan: definitions: "fluxcd/v1alpha1/artifact-generator": true
		components: fluxcd: properties: values: sourceWatcher: create: true
	}
}

"values win over sourceWatcher, either way": test.#AddonRender & {
	addon: ".."
	parameter: {sourceWatcher: true, values: sourceWatcher: create: false}
	expect: components: fluxcd: properties: values: sourceWatcher: create: false
}

"values can run the source watcher with sourceWatcher off, leaving its definition out": test.#AddonRender & {
	addon: ".."
	parameter: values: sourceWatcher: create: true
	expect: {
		plan: definitions: "fluxcd/v1alpha1/artifact-generator": false
		components: fluxcd: properties: values: sourceWatcher: create: true
	}
}
