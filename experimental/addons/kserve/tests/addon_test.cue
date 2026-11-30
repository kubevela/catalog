import "vela/test"

_repo: "oci://ghcr.io/kserve/charts"

// The identity a crate install stamps on each of the kserve crate's v1alpha1 definitions, which Applications name as
// kserve/v1alpha1/<name>.
_crate: {
	kind:  string
	_name: string
	metadata: {
		name: "kserve-v1alpha1-\(_name)"
		labels: {
			"definition.oam.dev/crate":             "kserve"
			"definition.oam.dev/crate-api-version": "v1alpha1"
			"definition.oam.dev/name":              _name
		}
		annotations: "definition.oam.dev/crate-full-name": "kserve-v1alpha1-\(_name)"
	}
	spec: {crate: "kserve", apiVersion: "v1alpha1"}
}

// The crate's install: an Application holding the v1alpha1 line's definitions, the LLM one only in the llm scenario.
_crateDefs: {
	_llm: *false | bool
	properties: objects: [{
		kind: "Application"
		metadata: name: "crate-kserve"
		spec: components: [{
			name: "kserve-v1alpha1-defs"
			properties: objects: [
				_crate & {kind: "TraitDefinition", _name: "accelerator"},
				_crate & {kind: "TraitDefinition", _name: "autoscaling"},
				_crate & {kind: "ComponentDefinition", _name: "inference-service"},
				if _llm {_crate & {kind: "ComponentDefinition", _name: "llm-inference-service"}},
				_crate & {kind: "ComponentDefinition", _name: "serving-runtime"},
			]
		}]
	}]
}

// No component installs a chart.
_noChart: spec: components: [{type: "helmchart"}] @contains() @not()

// Install: the charts, in order, per installer.

"installs the minimal CRDs, the controller and the runtimes in kserve, each as a helmchart release named after its chart": test.#AddonRender & {
	addon: ".."
	expect: components: {
		"kserve-crd": {
			type: "helmchart"
			properties: {
				chart: {source: "\(_repo)/kserve-crd-minimal", repoURL?: _|_, version: "v0.21.0"}
				release: {name: "kserve-crd", namespace: "kserve"}
				values: {}
			}
			dependsOn?: _|_
		}
		"kserve-resources": {
			type: "helmchart"
			dependsOn: ["kserve-crd"]
			properties: {
				chart: {source: "\(_repo)/kserve-resources", repoURL?: _|_, version: "v0.21.0"}
				release: {name: "kserve-resources", namespace: "kserve"}
				healthStatus: [{resource: {kind: "Deployment", name: "kserve-controller-manager"}, condition: type: "Available"}]
			}
		}
		"kserve-runtime-configs": {
			type: "helmchart"
			dependsOn: ["kserve-resources"]
			properties: {
				chart: source: "\(_repo)/kserve-runtime-configs"
				release: {name: "kserve-runtime-configs", namespace: "kserve"}
				values: kserve: servingruntime: enabled: true
			}
		}
		"kserve-llmisvc-crd"?:       _|_
		"kserve-llmisvc-resources"?: _|_
	}
}

"runs models in Standard mode, reachable inside the cluster only, by default": test.#AddonRender & {
	addon: ".."
	expect: components: "kserve-resources": properties: values: kserve: controller: {
		deploymentMode: "Standard"
		gateway: {
			domain:                 "example.com"
			urlScheme:              "http"
			disableIngressCreation: true
			ingressGateway: enableGatewayApi: false
		}
	}
}

"sends nothing for a parameter left unset, so the chart's own default applies": test.#AddonRender & {
	addon: ".."
	expect: components: {
		"kserve-resources": properties: values: kserve: {
			controller: {
				resources?:        _|_
				nodeSelector?:     _|_
				tolerations?:      _|_
				affinity?:         _|_
				image?:            _|_
				imagePullSecrets?: _|_
				gateway: ingressGateway: {className?: _|_, kserveGateway?: _|_}
			}
			metricsaggregator?: _|_
			inferenceservice?:  _|_
			storage?:           _|_
			agent?:             _|_
		}
		"kserve-runtime-configs": properties: values: kserve: {
			llmisvcConfigs?: _|_
			servingruntime: sklearnserver?: _|_
		}
	}
}

"ships the definitions, and not the LLM one unless llm is set": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "crate-kserve": _crateDefs
		definitions: {} @exact()
		plan: definitions: "kserve/v1alpha1/llm-inference-service": false
	}
}

"keeps the CRDs of every chart when the vela installer uninstalls": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		policies: [{
			name: "kserve-keep-crds"
			type: "garbage-collect"
			properties: rules: [{
				selector: {componentNames: ["kserve-crd", "kserve-resources", "kserve-runtime-configs"], resourceTypes: ["CustomResourceDefinition"]}
				strategy: "never"
			}]
		}] @contains()
	}
}

"keepCRDs false drops the keep rule": test.#AddonRender & {
	addon: ".."
	parameter: keepCRDs: false
	expect: application: spec: {
		policies: [{name: "kserve-keep-crds"}] @contains() @not()
	}
}

"deploys the charts to every cluster, and the resource tree rules to the hub": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		policies: [{
			name: "deploy-kserve"
			type: "topology"
			properties: clusterLabelSelector: {}
		}, {
			name: "deploy-kserve-hub"
			type: "topology"
			properties: clusters: ["local"]
		}, {
			name: "kserve-charts"
			type: "override"
			properties: selector: ["kserve-crd", "kserve-resources", "kserve-runtime-configs"]
		}, {
			name: "kserve-hub"
			type: "override"
			properties: selector: ["kserve-topology"]
		}] @contains()
		workflow: steps: [{
			name: "deploy"
			type: "deploy"
			properties: policies: ["deploy-kserve", "kserve-charts"]
		}, {
			name: "deploy-hub"
			type: "deploy"
			properties: policies: ["deploy-kserve-hub", "kserve-hub"]
		}, {
			// The crate's definitions, on the hub after the charts.
			name: "crate-kserve"
			type: "apply-component"
		}]
	}
}

"clusters names where the charts go, and the tree rules stay on the hub": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["gpu-east", "gpu-west"]
	expect: application: spec: {
		policies: [{
			name: "deploy-kserve"
			properties: {clusters: ["gpu-east", "gpu-west"], clusterLabelSelector?: _|_}
		}, {
			name: "deploy-kserve-hub"
			properties: clusters: ["local"]
		}] @contains()
	}
}

"the resource tree rules show what KServe makes for each model": test.#AddonRender & {
	addon: ".."
	expect: components: "kserve-topology": {
		type: "k8s-objects"
		properties: objects: [{
			apiVersion: "v1"
			kind:       "ConfigMap"
			metadata: {
				name:      "kserve-topology"
				namespace: "vela-system"
				labels: {"rules.oam.dev/resources": "true", "rules.oam.dev/resource-format": "json"}
			}
			data: rules: =~#"\{"parentResourceType":\{"group":"serving.kserve.io","kind":"InferenceService"\},"childrenResourceType":\[\{"apiVersion":"apps/v1","kind":"Deployment"\}"#
		}]
	}
}

"the resource tree rules cover the LLM service and its pool": test.#AddonRender & {
	addon: ".."
	expect: components: "kserve-topology": properties: objects: [{
		data: rules: =~#""kind":"LLMInferenceService"\},"childrenResourceType":\[.*"kind":"LeaderWorkerSet".*"kind":"InferencePool""#
	}]
}

"chartInstall false installs no chart, and keeps the definitions and tree rules": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		application: _noChart
		components: {
			"kserve-topology": type: "k8s-objects"
			"crate-kserve": _crateDefs
		}
		application: spec: workflow: steps: [{name: "deploy-hub"}, {name: "crate-kserve", type: "apply-component"}]
	}
}

"chartInstall false with llm ships the LLM definition beside your own install": test.#AddonRender & {
	addon: ".."
	parameter: {chartInstall: false, llm: true}
	expect: {
		components: "crate-kserve": _crateDefs & {_llm: true}
	}
}

// Serving parameters.

"deploymentMode Knative reaches the controller's default": test.#AddonRender & {
	addon: ".."
	parameter: deploymentMode: "Knative"
	expect: components: "kserve-resources": properties: values: kserve: controller: deploymentMode: "Knative"
}

"refuses a deployment mode KServe does not have": test.#AddonRender & {
	addon: ".."
	parameter: deploymentMode: "Serverless"
	expect: error:             =~"parameter deploymentMode: .*conflicting values"
}

"runtimes false leaves out the runtime chart": test.#AddonRender & {
	addon: ".."
	parameter: runtimes: false
	expect: {
		components: "kserve-runtime-configs"?: _|_
		application: spec: {
			policies: [{
				name: "kserve-keep-crds"
				properties: rules: [{selector: componentNames: ["kserve-crd", "kserve-resources"]}]
			}] @contains()
		}
	}
}

"monitoring turns on Prometheus scraping of model pods": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: "kserve-resources": properties: values: kserve: metricsaggregator: {
		enableMetricAggregation:  "true"
		enablePrometheusScraping: "true"
	}
}

// LLM.

"refuses llm on the vela installer, whose apply cannot take the LLM CRDs yet": test.#AddonRender & {
	addon: ".."
	parameter: llm: true
	expect: error:  =~"llm needs installWith flux or argo: the LLMInferenceService CRDs are over the 256 KiB annotation limit the vela installer hits \\(kubevela#7782\\)"
}

"llm with Flux adds the LLM charts, sharing the controller's resources, and the presets": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", llm: true}
	expect: components: kserve: properties: objects: [{kind: "HelmRepository"}, {
		metadata: name: "kserve-crd"
		spec: chart: spec: chart: "kserve-crd"
	}, {
		metadata: name: "kserve-llmisvc-crd"
		spec: {
			chart: spec: chart: "kserve-llmisvc-crd"
			dependsOn: [{name: "kserve-crd", namespace: "vela-system"}]
			postRenderers: [{kustomize: patches: [{target: kind: "CustomResourceDefinition"}]}]
		}
	}, {
		metadata: name: "kserve-resources"
		spec: dependsOn: [{name: "kserve-crd"}]
	}, {
		metadata: name: "kserve-llmisvc-resources"
		spec: {
			dependsOn: [{name: "kserve-llmisvc-crd"}, {name: "kserve-resources"}]
			values: kserve: createSharedResources: false
			// Every chart carries it: the patch touches only CRDs.
			postRenderers: [{kustomize: patches: [{target: kind: "CustomResourceDefinition"}]}]
		}
	}, {
		metadata: name: "kserve-runtime-configs"
		spec: {
			dependsOn: [{name: "kserve-resources"}, {name: "kserve-llmisvc-resources"}]
			values: kserve: {servingruntime: enabled: true, llmisvcConfigs: enabled: true}
		}
	}]
}

"llm ships the LLM definition": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", llm: true}
	expect: {
		components: "crate-kserve": _crateDefs & {_llm: true}
		plan: definitions: "kserve/v1alpha1/llm-inference-service": true
	}
}

"llm without runtimes still installs the LLM presets, and no runtimes": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", llm: true, runtimes: false}
	expect: components: kserve: properties: objects: [_, _, _, _, _, {
		metadata: name: "kserve-runtime-configs"
		spec: values: kserve: {servingruntime: enabled: false, llmisvcConfigs: enabled: true}
	}]
}

"the LLM controller takes the pod settings too": test.#AddonRender & {
	addon: ".."
	parameter: {
		installWith: "flux"
		llm:         true
		resources: requests: cpu: "200m"
		nodeSelector: pool: "system"
		imagePullSecrets: ["mirror-creds"]
	}
	expect: components: kserve: properties: objects: [_, _, _, {
		metadata: name: "kserve-resources"
		spec: values: kserve: controller: {
			resources: requests: cpu: "200m"
			nodeSelector: pool: "system"
			imagePullSecrets: [{name: "mirror-creds"}]
		}
	}, {
		metadata: name: "kserve-llmisvc-resources"
		spec: values: kserve: llmisvc: controller: {
			resources: requests: cpu: "200m"
			nodeSelector: pool: "system"
			imagePullSecrets: ["mirror-creds"]
		}
	}, _]
}

// Exposure.

"ingress through an Ingress class": test.#AddonRender & {
	addon: ".."
	parameter: {ingress: "ingress", ingressClassName: "traefik", domain: "127.0.0.1.sslip.io"}
	expect: components: "kserve-resources": properties: values: kserve: controller: gateway: {
		domain:                 "127.0.0.1.sslip.io"
		disableIngressCreation: false
		ingressGateway: {enableGatewayApi: false, className: "traefik"}
	}
}

"ingress through a Gateway API gateway": test.#AddonRender & {
	addon: ".."
	parameter: {ingress: "gateway", gateway: "envoy-gateway-system/kserve", urlScheme: "https"}
	expect: components: "kserve-resources": properties: values: kserve: controller: gateway: {
		urlScheme:              "https"
		disableIngressCreation: false
		ingressGateway: {enableGatewayApi: true, kserveGateway: "envoy-gateway-system/kserve"}
	}
}

"refuses a gateway without ingress gateway": test.#AddonRender & {
	addon: ".."
	parameter: gateway: "envoy-gateway-system/kserve"
	expect: error:      =~"gateway is used only with ingress=gateway: set that, or drop gateway"
}

"refuses ingress gateway without a gateway": test.#AddonRender & {
	addon: ".."
	parameter: ingress: "gateway"
	expect: error:      =~"ingress=gateway needs a gateway: name it as namespace/name"
}

"refuses a gateway that is not namespace/name": test.#AddonRender & {
	addon: ".."
	parameter: {ingress: "gateway", gateway: "kserve-gateway"}
	expect: error: =~#"invalid value "kserve-gateway""#
}

"refuses an ingress class without ingress ingress": test.#AddonRender & {
	addon: ".."
	parameter: ingressClassName: "traefik"
	expect: error:               =~"ingressClassName is used only with ingress=ingress: set that, or drop ingressClassName"
}

"refuses a URL scheme other than http or https": test.#AddonRender & {
	addon: ".."
	parameter: urlScheme: "grpc"
	expect: error:        =~"parameter urlScheme: .*conflicting values"
}

// Models and storage.

"defaultResources set what a model gets when it names none": test.#AddonRender & {
	addon: ".."
	parameter: defaultResources: {requests: {cpu: "500m", memory: "1Gi"}, limits: {cpu: 2, memory: "4Gi"}}
	expect: components: "kserve-resources": properties: values: kserve: inferenceservice: resources: {
		requests: {cpu: "500m", memory: "1Gi"}
		limits: {cpu: 2, memory: "4Gi"}
	}
}

"refuses default memory that is not a quantity": test.#AddonRender & {
	addon: ".."
	parameter: defaultResources: limits: memory: "4 GB"
	expect: error: =~"parameter.defaultResources.limits.memory: invalid value \"4 GB\""
}

"s3 settings go to the storage initializer as the strings the chart wants": test.#AddonRender & {
	addon: ".."
	parameter: s3: {
		endpoint:               "minio.minio.svc:9000"
		region:                 "eu-west-1"
		useHttps:               false
		verifySSL:              false
		useVirtualBucket:       false
		useAnonymousCredential: true
	}
	expect: components: "kserve-resources": properties: values: kserve: storage: s3: {
		endpoint:               "minio.minio.svc:9000"
		region:                 "eu-west-1"
		useHttps:               "0"
		verifySSL:              "0"
		useVirtualBucket:       "false"
		useAnonymousCredential: "true"
	}
}

"s3 true values are written the same way": test.#AddonRender & {
	addon: ".."
	parameter: s3: {useHttps: true, verifySSL: true, useVirtualBucket: true, useAnonymousCredential: false}
	expect: components: "kserve-resources": properties: values: kserve: storage: s3: {
		useHttps:               "1"
		verifySSL:              "1"
		useVirtualBucket:       "true"
		useAnonymousCredential: "false"
		endpoint?:              _|_
	}
}

// Pods.

"resources, placement and pull secrets reach the controller": test.#AddonRender & {
	addon: ".."
	parameter: {
		resources: {requests: {cpu: "200m", memory: "512Mi"}, limits: memory: "1Gi"}
		nodeSelector: pool: "system"
		tolerations: [{key: "dedicated", operator: "Exists"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{
			matchExpressions: [{key: "pool", operator: "In", values: ["system"]}]
		}]
		imagePullSecrets: ["mirror-creds"]
	}
	expect: components: "kserve-resources": properties: values: kserve: controller: {
		resources: {requests: {cpu: "200m", memory: "512Mi"}, limits: memory: "1Gi"}
		nodeSelector: pool: "system"
		tolerations: [{key: "dedicated", operator: "Exists"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{
			matchExpressions: [{key: "pool", operator: "In", values: ["system"]}]
		}]
		imagePullSecrets: [{name: "mirror-creds"}]
	}
}

"imageRegistry prefixes KServe's own images, and leaves third-party runtimes as they are": test.#AddonRender & {
	addon: ".."
	parameter: imageRegistry: "registry.example.com"
	expect: components: {
		"kserve-resources": properties: values: kserve: {
			controller: image: "registry.example.com/kserve/kserve-controller"
			agent: image:      "registry.example.com/kserve/agent"
			router: image:     "registry.example.com/kserve/router"
			storage: image:    "registry.example.com/kserve/storage-initializer"
			servingruntime: art: image: "registry.example.com/kserve/art-explainer"
		}
		"kserve-runtime-configs": properties: values: kserve: servingruntime: {
			sklearnserver: image:     "registry.example.com/kserve/sklearnserver"
			xgbserver: image:         "registry.example.com/kserve/xgbserver"
			lgbserver: image:         "registry.example.com/kserve/lgbserver"
			huggingfaceserver: image: "registry.example.com/kserve/huggingfaceserver"
			pmmlserver: image:        "registry.example.com/kserve/pmmlserver"
			paddleserver: image:      "registry.example.com/kserve/paddleserver"
			predictiveserver: image:  "registry.example.com/kserve/predictiveserver"
			autogluonserver: image:   "registry.example.com/kserve/autogluonserver"
			tensorflow?:   _|_
			tritonserver?: _|_
			mlserver?:     _|_
			vllmserver?:   _|_
			torchserve?:   _|_
		}
	}
}

"imageRegistry reaches the LLM controller": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", llm: true, imageRegistry: "registry.example.com"}
	expect: components: kserve: properties: objects: [_, _, _, _, {
		metadata: name: "kserve-llmisvc-resources"
		spec: values: kserve: llmisvc: controller: image: "registry.example.com/kserve/llmisvc-controller"
	}, _]
}

"refuses a toleration operator Kubernetes does not have": test.#AddonRender & {
	addon: ".."
	parameter: tolerations: [{key: "dedicated", operator: "Equals"}]
	expect: error: =~"parameter tolerations.0.operator: .*conflicting values"
}

"refuses cpu that is not a quantity": test.#AddonRender & {
	addon: ".."
	parameter: resources: requests: cpu: "lots"
	expect: error: =~"parameter resources.requests.cpu: .*conflicting values"
}

// values.

"values are keyed by chart, and win over a parameter": test.#AddonRender & {
	addon: ".."
	parameter: {
		domain: "models.example.com"
		values: "kserve-resources": kserve: controller: gateway: {domain: "override.example.com", domainTemplate: "{{ .Name }}.{{ .IngressDomain }}"}
	}
	expect: components: {
		"kserve-resources": properties: values: kserve: controller: gateway: {
			domain:         "override.example.com"
			domainTemplate: "{{ .Name }}.{{ .IngressDomain }}"
			urlScheme:      "http"
		}
		"kserve-crd": properties: values: {}
	}
}

"refuses a values key that is not one of the charts": test.#AddonRender & {
	addon: ".."
	parameter: values: kserve: controller: deploymentMode: "Knative"
	expect: error: =~"values is keyed by chart on this addon: kserve is not one of kserve-crd, kserve-resources, kserve-runtime-configs"
}

"refuses releaseName, since each chart keeps its own release": test.#AddonRender & {
	addon: ".."
	parameter: releaseName: "kserve"
	expect: error:          =~#"releaseName names one release, and this addon installs 3 charts \(kserve-crd, kserve-resources, kserve-runtime-configs\): leave it unset"#
}

// Installers.

"installs with Flux from the OCI repository, a HelmRelease per chart with the full CRDs, kept": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: components: {
		kserve: {
			type: "k8s-objects"
			properties: objects: [{
				kind: "HelmRepository"
				metadata: {name: "kserve", namespace: "vela-system"}
				spec: {url: _repo, type: "oci"}
			}, {
				kind: "HelmRelease"
				metadata: name: "kserve-crd"
				spec: {
					releaseName:     "kserve-crd"
					targetNamespace: "kserve"
					chart: spec: {chart: "kserve-crd", version: "v0.21.0", sourceRef: name: "kserve"}
					postRenderers: [{kustomize: patches: [{
						target: kind: "CustomResourceDefinition"
						patch: =~"helm.sh/resource-policy: keep"
					}]}]
				}
			}, {
				kind: "HelmRelease"
				metadata: name: "kserve-resources"
				spec: {
					dependsOn: [{name: "kserve-crd", namespace: "vela-system"}]
					values: kserve: controller: deploymentMode: "Standard"
					// Every chart carries it: the patch touches only CRDs.
					postRenderers: [{kustomize: patches: [{target: kind: "CustomResourceDefinition"}]}]
				}
			}, {
				kind: "HelmRelease"
				metadata: name: "kserve-runtime-configs"
				spec: dependsOn: [{name: "kserve-resources", namespace: "vela-system"}]
			}]
		}
		"kserve-crd"?: _|_
	}
}

"installs with Argo CD as an Application per chart, the CRDs one without the finalizer": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: components: kserve: {
		type: "k8s-objects"
		properties: objects: [{
			kind: "Application"
			metadata: {name: "kserve-crd", namespace: "argocd", finalizers: []}
			spec: source: {repoURL: "\(_repo)/kserve-crd", path: ".", chart?: _|_, targetRevision: "v0.21.0", helm: releaseName: "kserve-crd"}
		}, {
			kind: "Application"
			metadata: {name: "kserve-resources", finalizers: ["resources-finalizer.argocd.argoproj.io"]}
			spec: {
				source: helm: values:     =~"deploymentMode: Standard"
				syncPolicy: retry: limit: -1
			}
		}, {
			kind: "Application"
			metadata: name: "kserve-runtime-configs"
			spec: syncPolicy: retry: limit: -1
		}]
	}
}

"keepCRDs false installs every Flux chart without the keep post-renderer": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", keepCRDs: false}
	expect: components: kserve: properties: objects: [_, {
		metadata: name:       "kserve-crd"
		spec: postRenderers?: _|_
	}, {
		metadata: name:       "kserve-resources"
		spec: postRenderers?: _|_
	}, _]
}

"installWith has no effect without the chart": test.#AddonRender & {
	addon: ".."
	parameter: {chartInstall: false, installWith: "flux"}
	expect: error: =~"installWith has no effect with chartInstall false"
}

// Version.

"an exact version reaches every chart": test.#AddonRender & {
	addon: ".."
	parameter: version: "v0.21.1"
	expect: components: {
		"kserve-crd": properties: chart: version:             "v0.21.1"
		"kserve-resources": properties: chart: version:       "v0.21.1"
		"kserve-runtime-configs": properties: chart: version: "v0.21.1"
	}
}

"refuses a range on the vela installer, which pulls OCI charts by exact version": test.#AddonRender & {
	addon: ".."
	parameter: version: "~v0.21.0"
	expect: error:      =~"version ~v0.21.0 is a range, and the vela installer pulls an OCI chart by its exact version"
}

"takes a range within one minor with Flux, passed as written": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", version: "~v0.21.0"}
	expect: components: kserve: properties: objects: [_, {spec: chart: spec: version: "~v0.21.0"}, _, _]
}

"takes >=v0.21.0 <v0.22.0 with Argo CD": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "argo", version: ">=v0.21.0 <v0.22.0"}
	expect: components: kserve: properties: objects: [{spec: source: targetRevision: ">=v0.21.0 <v0.22.0"}, _, _]
}

"takes 0.21.x and ^0.21.1 with Flux": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", version: "0.21.x"}
	expect: components: kserve: type: "k8s-objects"
}

"takes ^v0.21.1, which stays within the minor on a 0.x version": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", version: "^v0.21.1"}
	expect: components: kserve: type: "k8s-objects"
}

"refuses a range spanning KServe minors": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", version: ">=v0.21.0 <v0.23.0"}
	expect: error: =~"version >=v0.21.0 <v0.23.0 spans more than one 0.x minor: keep it within one, such as"
}

"refuses a range up to the next major, which takes every 0.x minor after the first": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", version: ">=v0.21.0 <v1"}
	expect: error: =~"version >=v0.21.0 <v1 spans more than one 0.x minor: keep it within one, such as"
}

"refuses a range ending in the next minor": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "argo", version: ">= v0.21.0, <= v0.22.1"}
	expect: error: =~"version >= v0.21.0, <= v0.22.1 spans more than one 0.x minor: keep it within one, such as"
}

"refuses ^0, which takes every 0.x minor": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", version: "^0"}
	expect: error: =~"version \\^0 spans more than one 0.x minor: keep it within one, such as"
}

"refuses a version older than the addon's floor": test.#AddonRender & {
	addon: ".."
	parameter: version: "v0.20.0"
	expect: error:      =~"version v0.20.0 is older than v0.21.0, the oldest this addon supports"
}

"refuses KServe 1, which it has no definitions for": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", version: "v1.0.0"}
	expect: error: =~"version v1.0.0 is major 1: this addon has definitions for major 0"
}

"a mirror replaces the repository for every chart": test.#AddonRender & {
	addon: ".."
	parameter: chart: repoURL: "oci://registry.example.com/kserve"
	expect: components: {
		"kserve-crd": properties: chart: source:             "oci://registry.example.com/kserve/kserve-crd-minimal"
		"kserve-resources": properties: chart: source:       "oci://registry.example.com/kserve/kserve-resources"
		"kserve-runtime-configs": properties: chart: source: "oci://registry.example.com/kserve/kserve-runtime-configs"
	}
}

// CRDs on the vela installer: replaced, not patched.

"the vela installer replaces the CRDs of every kserve chart rather than patching them": test.#AddonRender & {
	addon: ".."
	expect: application: spec: policies: [{
		name: "kserve-replace-crds"
		type: "resource-update"
		properties: rules: [{
			selector: {
				componentNames: ["kserve-crd", "kserve-resources", "kserve-runtime-configs"]
				resourceTypes: ["CustomResourceDefinition"]
			}
			strategy: op: "replace"
		}]
	}] @contains()
}

"the replace policy covers only the charts installed, without runtime-configs when runtimes is off": test.#AddonRender & {
	addon: ".."
	parameter: runtimes: false
	expect: application: spec: policies: [{
		name: "kserve-replace-crds"
		properties: rules: [{selector: componentNames: ["kserve-crd", "kserve-resources"]}]
	}] @contains()
}

"Flux applies the CRDs itself, so gets no replace policy": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", llm: true}
	expect: application: spec: policies: [{name: "kserve-replace-crds"}] @contains() @not()
}

"Argo CD applies the CRDs itself, so gets no replace policy": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: application: spec: policies: [{name: "kserve-replace-crds"}] @contains() @not()
}

"no chart install, no replace policy": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: application: spec: policies: [{name: "kserve-replace-crds"}] @contains() @not()
}
