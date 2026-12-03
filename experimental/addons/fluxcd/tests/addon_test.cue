import (
	"encoding/json"
	"vela/test"
)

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

"the default installs with vela and needs no other addon": test.#AddonRender & {
	addon: ".."
	expect: plan: {
		scenarios: argo: false
		dependencies: [{name: "argocd"}] @contains() @not()
	}
}

"installWith argo has Argo CD install the flux2 chart, and needs the argocd addon 1.0.0 or later": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		application: _noChart
		components: fluxcd: {
			type: "k8s-objects"
			properties: objects: [{
				apiVersion: "argoproj.io/v1alpha1"
				kind:       "Application"
				metadata: {name: "fluxcd", namespace: "argocd", finalizers: ["resources-finalizer.argocd.argoproj.io"]}
				spec: {
					source: {
						repoURL:        "https://fluxcd-community.github.io/helm-charts"
						chart:          "flux2"
						targetRevision: "2.20.0"
						helm: {releaseName: "fluxcd", values: =~"helm.sh/resource-policy: keep"}
					}
					destination: namespace: "flux-system"
				}
			}]
		}
		components: "crate-fluxcd": _crateDefs
		// Argo CD keeps the CRDs by their annotation; the keep policy is the vela installer's.
		application: spec: policies: [{name: "fluxcd-keep-crds"}] @contains() @not()
		plan: {
			scenarios: argo: true
			dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
		}
	}
}

"refuses Flux installing itself, naming the installers it takes": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: error: =~"parameter installWith: conflicting values .*\"flux\""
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

// The Flux Operator route: the flux-operator chart, and the FluxInstance it installs Flux from.
_operator: {
	addon: ".."
	parameter: operator: true
}

// The FluxInstance's controllers when every one runs, as the chart route runs them.
_allComponents: ["source-controller", "helm-controller", "kustomize-controller", "notification-controller", "image-reflector-controller", "image-automation-controller"]

// keepCRDs' patch: the operator leaves the CRDs when the FluxInstance is deleted.
_keepCRDsPatch: {
	target: kind: "CustomResourceDefinition"
	patch: json.Marshal({
		apiVersion: "apiextensions.k8s.io/v1"
		kind:       "CustomResourceDefinition"
		metadata: {name: "all", annotations: "fluxcd.controlplane.io/prune": "disabled"}
	})
}

// The FluxInstance, the first object of the fluxcd-instance component.
_instance: {
	_spec: {...}
	components: "fluxcd-instance": properties: objects: [{kind: "FluxInstance", spec: _spec}, ...]
}

"operator installs the flux-operator chart from its OCI repository, then a FluxInstance with every controller": _operator & test.#AddonRender & {
	expect: {
		components: fluxcd: {
			type: "helmchart"
			properties: {
				chart: {source: "oci://ghcr.io/controlplaneio-fluxcd/charts/flux-operator", version: "0.64.0", repoURL?: _|_}
				release: {name: "fluxcd", namespace: "flux-system"}
				values: {
					for c in _all {(c)?: _|_}
					crds?:             _|_
					image?:            _|_
					serviceMonitor?:   _|_
					imagePullSecrets?: _|_
				}
			}
		}
		components: "fluxcd-instance": {
			type: "k8s-objects"
			dependsOn: ["fluxcd"]
			properties: {
				objects: [{
					apiVersion: "fluxcd.controlplane.io/v1"
					kind:       "FluxInstance"
					metadata: {name: "flux", namespace: "flux-system"}
					spec: {
						distribution: {version: "2.10.1", registry: "ghcr.io/fluxcd"}
						components: _allComponents
						kustomize: patches: [_keepCRDsPatch]
					}
				}]
				kstatus: {enabled: true, strict: true}
			}
		}
		components: "crate-fluxcd": _crateDefs
		application: spec: policies: [
			{type: "garbage-collect", name: "fluxcd-keep-crds", properties: rules: [{selector: {componentNames: ["fluxcd"], resourceTypes: ["CustomResourceDefinition"]}, strategy: "never"}]},
			{type: "garbage-collect", name: "fluxcd-instance-first", properties: order: "dependency"},
		] @contains()
	}
}

"the chart route has no FluxInstance and no dependency order": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "fluxcd-instance"?: _|_
		application: spec: policies: [{name: "fluxcd-instance-first"}] @contains() @not()
	}
}

"the operator route plans the same scenarios and definitions as the chart route": _operator & test.#AddonRender & {
	parameter: onlyHelmComponents: true
	expect: {
		plan: {
			scenarios: {gitops: false, notifications: false, "source-watcher": false}
			definitions: {
				"fluxcd/v1alpha1/kustomization": false
				"fluxcd/v1alpha1/provider":      false
				kustomize:                       false
			}
		}
		definitions: ComponentDefinition: {helm: {}, kustomize?: _|_}
	}
}

"onlyHelmComponents leaves the FluxInstance the source and helm controllers, as the chart": _operator & test.#AddonRender & {
	parameter: onlyHelmComponents: true
	expect: _instance & {_spec: components: ["source-controller", "helm-controller"]}
}

"notifications false leaves the notification controller out of the FluxInstance": _operator & test.#AddonRender & {
	parameter: notifications: false
	expect: _instance & {_spec: components: ["source-controller", "helm-controller", "kustomize-controller", "image-reflector-controller", "image-automation-controller"]}
}

"sourceWatcher adds the source watcher to the FluxInstance, with onlyHelmComponents too": _operator & test.#AddonRender & {
	parameter: {sourceWatcher: true, onlyHelmComponents: true}
	expect: {
		plan: definitions: "fluxcd/v1alpha1/artifact-generator": true
		_instance & {_spec: components: ["source-controller", "helm-controller", "source-watcher"]}
	}
}

"imageRegistry moves the FluxInstance's registry and the operator's image": _operator & test.#AddonRender & {
	parameter: imageRegistry: "registry.example.com/"
	expect: {
		_instance & {_spec: distribution: registry: "registry.example.com/fluxcd"}
		components: fluxcd: properties: values: image: repository: "registry.example.com/controlplaneio-fluxcd/flux-operator"
	}
}

"fluxcd 3.x's registry moves the FluxInstance's registry too": _operator & test.#AddonRender & {
	parameter: registry: "mirror.example.com"
	expect: _instance & {_spec: distribution: registry: "mirror.example.com/fluxcd"}
}

"fluxVersion takes a range, for the operator to follow patches": _operator & test.#AddonRender & {
	parameter: fluxVersion: "2.10.x"
	expect: _instance & {_spec: distribution: version: "2.10.x"}
}

"operatorVersion moves the operator's chart": _operator & test.#AddonRender & {
	parameter: operatorVersion: "0.65.0"
	expect: components: fluxcd: properties: chart: version: "0.65.0"
}

"refuses a range for operatorVersion, which the vela installer can't pull from an OCI repository": _operator & test.#AddonRender & {
	parameter: operatorVersion: "~0.64.0"
	expect: error: =~"version ~0.64.0 is a range, and the vela installer pulls an OCI chart by its exact version: give one"
}

"the pod settings patch every controller the FluxInstance runs, and place the operator": _operator & test.#AddonRender & {
	parameter: {
		resources: requests: {cpu: "50m", memory: "64Mi"}
		nodeSelector: pool: "system"
		tolerations: [{key: "dedicated", value: "system", effect: "NoSchedule"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool", operator: "In", values: ["system"]}]}]
		priorityClassName: "system-cluster-critical"
		imagePullSecrets: ["mirror-creds"]
	}
	expect: {
		_instance & {_spec: kustomize: patches: [{
			target: kind: "Deployment"
			patch: json.Marshal({
				apiVersion: "apps/v1"
				kind:       "Deployment"
				metadata: name: "all"
				spec: template: spec: {
					nodeSelector: pool: "system"
					tolerations: [{key: "dedicated", operator: "Equal", value: "system", effect: "NoSchedule"}]
					affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool", operator: "In", values: ["system"]}]}]
					priorityClassName: "system-cluster-critical"
					imagePullSecrets: [{name: "mirror-creds"}]
					containers: [{name: "manager", resources: requests: {cpu: "50m", memory: "64Mi"}}]
				}
			})
		}, _keepCRDsPatch]}
		components: fluxcd: properties: values: {
			nodeSelector: pool: "system"
			tolerations: [{key: "dedicated", operator: "Equal", value: "system", effect: "NoSchedule"}]
			affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool"}]}]
			priorityClassName: "system-cluster-critical"
			image: pullSecrets: [{name: "mirror-creds"}]
			resources?: _|_
		}
	}
}

"the controller options become each controller's extra arguments on the FluxInstance": _operator & test.#AddonRender & {
	parameter: {
		helmControllerOptions: ["--concurrent=10", "--requeue-dependency=5s"]
		imageAutomationControllerOptions: ["--log-level=debug"]
	}
	expect: _instance & {_spec: kustomize: patches: [{
		target: {kind: "Deployment", name: "helm-controller"}
		patch: json.Marshal([
			{op: "add", path: "/spec/template/spec/containers/0/args/-", value: "--concurrent=10"},
			{op: "add", path: "/spec/template/spec/containers/0/args/-", value: "--requeue-dependency=5s"},
		])
	}, {
		target: {kind: "Deployment", name: "image-automation-controller"}
		patch: json.Marshal([{op: "add", path: "/spec/template/spec/containers/0/args/-", value: "--log-level=debug"}])
	}, _keepCRDsPatch]}
}

"a controller the FluxInstance doesn't run takes no arguments": _operator & test.#AddonRender & {
	parameter: {onlyHelmComponents: true, kustomizeControllerOptions: ["--concurrent=8"]}
	expect: _instance & {_spec: kustomize: patches: [_keepCRDsPatch]}
}

"keepCRDs false leaves the CRDs to the FluxInstance and to KubeVela's clean-up": _operator & test.#AddonRender & {
	parameter: keepCRDs: false
	expect: {
		_instance & {_spec: kustomize?: _|_}
		application: spec: policies: [{name: "fluxcd-keep-crds"}] @contains() @not()
	}
}

"monitoring adds the operator's ServiceMonitor and a PodMonitor for the controllers": _operator & test.#AddonRender & {
	parameter: {monitoring: true, onlyHelmComponents: true}
	expect: {
		components: fluxcd: properties: values: serviceMonitor: create: true
		components: "fluxcd-instance": properties: {
			objects: [{kind: "FluxInstance"}, {
				apiVersion: "monitoring.coreos.com/v1"
				kind:       "PodMonitor"
				metadata: {name: "flux", namespace: "flux-system"}
				spec: {
					namespaceSelector: matchNames: ["flux-system"]
					selector: matchExpressions: [{key: "app", operator: "In", values: ["source-controller", "helm-controller"]}]
					podMetricsEndpoints: [{port: "http-prom", relabelings: [{sourceLabels: ["__meta_kubernetes_pod_phase"], action: "keep", regex: "Running"}]}]
				}
			}]
			// A PodMonitor has no status for kstatus to read.
			kstatus: exclude: [{kind: "PodMonitor"}]
		}
	}
}

"values win over the operator chart's mapping": _operator & test.#AddonRender & {
	parameter: {
		monitoring: true
		nodeSelector: pool: "system"
		values: {serviceMonitor: create: false, nodeSelector: pool: "ops", logLevel: "debug"}
	}
	expect: components: fluxcd: properties: values: {
		serviceMonitor: create: false
		nodeSelector: pool: "ops"
		logLevel: "debug"
	}
}

"fluxInstance wins over the FluxInstance fields the parameters set": _operator & test.#AddonRender & {
	parameter: fluxInstance: {
		distribution: version: "2.9.x"
		cluster: multitenant: true
		kustomize: patches: [{target: kind: "Deployment", patch: "[]"}]
	}
	expect: _instance & {_spec: {
		distribution: {version: "2.9.x", registry: "ghcr.io/fluxcd"}
		cluster: multitenant: true
		components: _allComponents
		kustomize: patches: [{target: kind: "Deployment", patch: "[]"}]
	}}
}

"the namespace moves the operator's release and the FluxInstance": _operator & test.#AddonRender & {
	parameter: namespace: "gitops"
	expect: {
		components: fluxcd: properties: release: {name: "fluxcd", namespace: "gitops"}
		components: "fluxcd-instance": properties: objects: [{metadata: {name: "flux", namespace: "gitops"}}]
	}
}

"chartInstall false installs neither the operator nor a FluxInstance": _operator & test.#AddonRender & {
	parameter: chartInstall: false
	expect: {
		application: _noChart
		components: "fluxcd-instance"?: _|_
		components: "crate-fluxcd": _crateDefs
	}
}

"the operator route refuses Flux installing itself, as the chart route does": _operator & test.#AddonRender & {
	parameter: installWith: "flux"
	expect: error: =~"parameter installWith: conflicting values .*\"flux\""
}

"the operator route with installWith argo has Argo CD install the operator's chart, then the FluxInstance": _operator & test.#AddonRender & {
	parameter: installWith: "argo"
	expect: {
		application: _noChart
		components: fluxcd: properties: objects: [{
			kind: "Application"
			metadata: {name: "fluxcd", namespace: "argocd"}
			spec: {
				source: {repoURL: "oci://ghcr.io/controlplaneio-fluxcd/charts/flux-operator", path: ".", chart?: _|_}
				destination: namespace: "flux-system"
			}
		}]
		components: "fluxcd-instance": dependsOn: ["fluxcd"]
		plan: dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
	}
}
