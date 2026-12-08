import "vela/test"

// The identity a crate install stamps on each of the keda crate's v1alpha1 definitions.
_crate: {
	kind:  string
	_name: string
	metadata: {
		name: "keda-v1alpha1-\(_name)"
		labels: {
			"definition.oam.dev/crate":             "keda"
			"definition.oam.dev/crate-api-version": "v1alpha1"
			"definition.oam.dev/name":              _name
		}
	}
	spec: {crate: "keda", apiVersion: "v1alpha1"}
}

// The crate's install: an Application holding the v1alpha1 line's definitions.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-keda"
	spec: components: [{
		name: "keda-v1alpha1-defs"
		properties: objects: [
			_crate & {kind: "TraitDefinition", _name: "autoscaler"},
			_crate & {kind: "TraitDefinition", _name: "http-autoscaler"},
			_crate & {kind: "WorkflowStepDefinition", _name: "pause-autoscaling"},
			_crate & {kind: "ComponentDefinition", _name: "scaled-job"},
			_crate & {kind: "ComponentDefinition", _name: "trigger-auth"},
		] @contains()
	}]
}]

// No component installs a chart.
_noChart: spec: components: [{type: "helmchart"}] @contains() @not()

_keep: "helm.sh/resource-policy": "keep"

"installs the pinned KEDA chart into keda, its CRDs kept": test.#AddonRender & {
	addon: ".."
	expect: {
		components: keda: {
			type: "helmchart"
			properties: {
				chart: {source: "keda", repoURL: "https://kedacore.github.io/charts", version: "2.21.1"}
				release: {name: "keda", namespace: "keda"}
				values: {
					crds: additionalAnnotations: _keep
					operator: replicaCount: 1
					webhooks: replicaCount: 1
					logging: {operator: level: "info", webhooks: level: "info", metricServer: zapLevel: "info"}
				} @exact()
			}
			inputs?: _|_
		}
		components: "keda-add-ons-http"?: _|_
		components: "crate-keda":         _crateDefs
		// The released trait ships unchanged, as a plain definition.
		definitions: TraitDefinition: "keda-auto-scaler": spec: appliesToWorkloads: ["deployments.apps", "statefulsets.apps"]
	}
}

"deploys to every cluster unless clusters are named, as 2.x did": test.#AddonRender & {
	addon: ".."
	expect: application: spec: policies: [{name: "deploy-keda", type: "topology", properties: {clusterLabelSelector: {}, clusters?: _|_}}] @contains()
}

"deploys to the named clusters": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["local", "edge-1"]
	expect: application: spec: policies: [{name: "deploy-keda", type: "topology", properties: {clusters: ["local", "edge-1"], clusterLabelSelector?: _|_}}] @contains()
}

"the release follows the namespace": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "kube-system"
	expect: components: keda: properties: release: {name: "keda", namespace: "kube-system"}
}

"needs no fluxcd unless installed with Flux": test.#AddonRender & {
	addon: ".."
	expect: plan: {
		scenarios: {flux: false, argo: false, "http-addon": false, "keda-2-21": true, "keda-2-20": false}
		dependencies?: _|_
	}
}

"installed with Flux, it needs fluxcd 4.0.0 or later": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: plan: dependencies: [{name: "fluxcd", version: ">=4.0.0", scenarios: ["flux"]}]
}

"installed with Argo CD, it needs argocd 1.0.0 or later": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: plan: dependencies: [{name: "argocd", version: ">=1.0.0", scenarios: ["argo"]}]
}

"chartInstall false ships the definitions and the config template alone": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		application: _noChart
		components: {
			"crate-keda": _crateDefs
			keda?:        _|_
		}
		definitions: TraitDefinition: "keda-auto-scaler": _
		configTemplates: "config-template-keda-credentials": _
		plan: scenarios: {"keda-2-21": false, "keda-2-20": false}
	}
}

"installWith flux renders a HelmRelease that keeps the CRDs": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: components: keda: {
		type: "k8s-objects"
		properties: objects: [{
			kind: "HelmRepository"
			metadata: {name: "keda", namespace: "vela-system"}
			spec: url: "https://kedacore.github.io/charts"
		}, {
			kind: "HelmRelease"
			metadata: {name: "keda", namespace: "vela-system"}
			spec: {
				releaseName:     "keda"
				targetNamespace: "keda"
				chart: spec: {chart: "keda", version: "2.21.1"}
				values: crds: additionalAnnotations: _keep
			}
		}]
	}
}

"installWith argo renders an Argo CD Application whose values keep the CRDs": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: components: keda: properties: objects: [{
		kind: "Application"
		metadata: {name: "keda", namespace: "argocd", finalizers: ["resources-finalizer.argocd.argoproj.io"]}
		spec: {
			source: {repoURL: "https://kedacore.github.io/charts", chart: "keda", targetRevision: "2.21.1", helm: values: =~"helm.sh/resource-policy: keep"}
			destination: namespace: "keda"
		}
	}]
}

"refuses installWith without chartInstall": test.#AddonRender & {
	addon: ".."
	parameter: {chartInstall: false, installWith: "flux"}
	expect: error: =~"installWith has no effect with chartInstall false"
}

"never garbage-collects the CRDs, so disabling keeps every ScaledObject": test.#AddonRender & {
	addon: ".."
	expect: application: spec: policies: [{
		name: "keda-keep-crds"
		type: "garbage-collect"
		properties: rules: [{selector: {componentNames: ["keda"], resourceTypes: ["CustomResourceDefinition"]}, strategy: "never"}]
	}] @contains()
}

"keepCRDs false drops the keep annotation and the keep rule": test.#AddonRender & {
	addon: ".."
	parameter: keepCRDs: false
	expect: {
		components: keda: properties: values: crds?: _|_
		application: spec: policies: [{name: "keda-keep-crds"}] @contains() @not()
	}
}

// Versions.

"a version within 2.x overrides the pin": test.#AddonRender & {
	addon: ".."
	parameter: version: "2.20.2"
	expect: components: keda: properties: chart: version: "2.20.2"
}

"takes a range within the major, passed to the installer as written": test.#AddonRender & {
	addon: ".."
	parameter: version: "~2.21.0"
	expect: components: keda: properties: chart: version: "~2.21.0"
}

"refuses a version below 2.20.0, the oldest this addon supports": test.#AddonRender & {
	addon: ".."
	parameter: version: "2.19.0"
	expect: error: =~"version 2.19.0 is older than 2.20.0, the oldest this addon supports"
}

"refuses a range starting below 2.20.0": test.#AddonRender & {
	addon: ".."
	parameter: version: "^2.18"
	expect: error: =~"version \\^2.18 starts below 2.20.0"
}

"refuses another major, which has no definitions here": test.#AddonRender & {
	addon: ".."
	parameter: version: "3.0.0"
	expect: error: =~"version 3.0.0 is major 3: this addon has definitions for major 2"
}

"refuses a version it cannot read": test.#AddonRender & {
	addon: ".."
	parameter: version: "latest"
	expect: error: =~"\"latest\" is not a version or a version range"
}

"KEDA 2.21 needs Kubernetes 1.34, as KEDA's support matrix says": test.#AddonRender & {
	addon: ".."
	facts: {vela: "v1.12.0", kubernetes: "v1.33.4"}
	expect: error: =~"1\\.34"
}

"KEDA 2.20 runs on Kubernetes 1.33": test.#AddonRender & {
	addon: ".."
	parameter: version: "2.20.2"
	facts: {vela: "v1.12.0", kubernetes: "v1.33.4"}
	expect: {
		plan: scenarios: {"keda-2-20": true, "keda-2-21": false}
		components: keda: properties: chart: version: "2.20.2"
	}
}

"KEDA 2.20 refuses Kubernetes 1.32": test.#AddonRender & {
	addon: ".."
	parameter: version: "2.20.2"
	facts: {vela: "v1.12.0", kubernetes: "v1.32.9"}
	expect: error: =~"1\\.33"
}

"the definitions alone have no Kubernetes floor": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	facts: {vela: "v1.12.0", kubernetes: "v1.30.0"}
	expect: components: "crate-keda": _
}

// Each parameter's mapping onto the chart.

"replicas reach the operator and the webhooks, not the metrics server": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 2
	expect: components: keda: properties: values: {
		operator: replicaCount: 2
		webhooks: replicaCount: 2
		metricsServer?: _|_
	}
}

"highAvailability puts a PodDisruptionBudget on the operator and the webhooks": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, highAvailability: true}
	expect: components: keda: properties: values: podDisruptionBudget: {
		operator: minAvailable: 1
		webhooks: minAvailable: 1
		metricServer?: _|_
	}
}

"refuses highAvailability with one replica": test.#AddonRender & {
	addon: ".."
	parameter: highAvailability: true
	expect: error: =~"highAvailability needs replicas of 2 or more"
}

"monitoring exposes each pod's metrics with a ServiceMonitor": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: keda: properties: values: prometheus: {
		operator: {enabled: true, serviceMonitor: enabled: true}
		metricServer: {enabled: true, serviceMonitor: enabled: true}
		webhooks: {enabled: true, serviceMonitor: enabled: true}
	}
}

"watchNamespace limits what KEDA watches": test.#AddonRender & {
	addon: ".."
	parameter: watchNamespace: "shop,orders"
	expect: components: keda: properties: values: watchNamespace: "shop,orders"
}

"restrictSecretAccess keeps the operator and the metrics server to Secrets in KEDA's namespace": test.#AddonRender & {
	addon: ".."
	parameter: restrictSecretAccess: true
	expect: components: keda: properties: values: permissions: {
		operator: restrict: secret: true
		metricServer: restrict: secret: true
	}
}

"tokenAudiences lets KEDA mint each ServiceAccount's token for its one audience": test.#AddonRender & {
	addon: ".."
	parameter: {
		restrictSecretAccess: true
		tokenAudiences: [{name: "vault-login", namespace: "shop", audience: "vault"}]
	}
	expect: components: keda: properties: values: permissions: operator: restrict: {
		secret: true
		serviceAccountTokenCreationRoles: [{name: "vault-login", namespace: "shop", audience: "vault"}] @exact()
	}
}

"podIdentity aws turns on IRSA with the role": test.#AddonRender & {
	addon: ".."
	parameter: podIdentity: aws: roleArn: "arn:aws:iam::111122223333:role/keda"
	expect: components: keda: properties: values: podIdentity: {
		aws: irsa: {enabled: true, roleArn: "arn:aws:iam::111122223333:role/keda"}
		azureWorkload?: _|_
		gcp?:           _|_
	}
}

"podIdentity azureWorkload turns on Azure Workload Identity with the client and tenant": test.#AddonRender & {
	addon: ".."
	parameter: podIdentity: azureWorkload: {clientId: "00000000-0000-0000-0000-000000000001", tenantId: "00000000-0000-0000-0000-000000000002"}
	expect: components: keda: properties: values: podIdentity: azureWorkload: {enabled: true, clientId: "00000000-0000-0000-0000-000000000001", tenantId: "00000000-0000-0000-0000-000000000002"}
}

"podIdentity gcp turns on GCP Workload Identity with the service account": test.#AddonRender & {
	addon: ".."
	parameter: podIdentity: gcp: serviceAccount: "keda@shop-prod.iam.gserviceaccount.com"
	expect: components: keda: properties: values: podIdentity: gcp: {enabled: true, gcpIAMServiceAccount: "keda@shop-prod.iam.gserviceaccount.com"}
}

"logLevel reaches each pod's logging": test.#AddonRender & {
	addon: ".."
	parameter: logLevel: "debug"
	expect: components: keda: properties: values: logging: {operator: level: "debug", webhooks: level: "debug", metricServer: zapLevel: "debug"}
}

"refuses a log level KEDA doesn't take": test.#AddonRender & {
	addon: ".."
	parameter: logLevel: "trace"
	expect: error: =~"trace"
}

"the pod settings reach all three pods": test.#AddonRender & {
	addon: ".."
	parameter: {
		resources: requests: {cpu: "50m", memory: "64Mi"}
		nodeSelector: pool: "system"
		tolerations: [{key: "dedicated", operator: "Equal", value: "system", effect: "NoSchedule"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool", operator: "In", values: ["system"]}]}]
		priorityClassName: "system-cluster-critical"
		imageRegistry:     "registry.example.com"
		imagePullSecrets: ["mirror-creds"]
	}
	expect: components: keda: properties: values: {
		resources: {
			operator: requests: {cpu: "50m", memory: "64Mi"}
			metricServer: requests: {cpu: "50m", memory: "64Mi"}
			webhooks: requests: {cpu: "50m", memory: "64Mi"}
		}
		nodeSelector: pool: "system"
		tolerations: [{key: "dedicated", operator: "Equal", value: "system", effect: "NoSchedule"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool"}]}]
		priorityClassName: "system-cluster-critical"
		global: image: registry: "registry.example.com"
		imagePullSecrets: [{name: "mirror-creds"}]
	}
}

"refuses a CPU request that isn't a quantity": test.#AddonRender & {
	addon: ".."
	parameter: resources: requests: cpu: "lots"
	expect: error: =~"lots"
}

"values win over what the parameters set, keyed by chart": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, values: keda: {operator: replicaCount: 3, metricsServer: replicaCount: 2, crds: additionalAnnotations: "helm.sh/resource-policy": "delete"}}
	expect: components: keda: properties: values: {
		operator: replicaCount: 3
		webhooks: replicaCount: 2
		metricsServer: replicaCount: 2
		crds: additionalAnnotations: "helm.sh/resource-policy": "delete"
	}
}

"refuses values not keyed by chart": test.#AddonRender & {
	addon: ".."
	parameter: values: operator: replicaCount: 3
	expect: error: =~"values is keyed by chart on this addon: operator is not one of keda"
}

// The HTTP add-on.

"httpAddon installs the HTTP add-on's chart at its own version, after KEDA": test.#AddonRender & {
	addon: ".."
	parameter: httpAddon: true
	expect: {
		plan: scenarios: "http-addon": true
		components: "keda-add-ons-http": {
			type: "helmchart"
			dependsOn: ["keda"]
			properties: {
				chart: {source: "keda-add-ons-http", repoURL: "https://kedacore.github.io/charts", version: "0.16.0"}
				release: {name: "keda-add-ons-http", namespace: "keda"}
			}
		}
		components: keda: properties: chart: version: "2.21.1"
		application: spec: policies: [{name: "keda-keep-crds", properties: rules: [{selector: componentNames: ["keda", "keda-add-ons-http"]}]}] @contains()
	}
}

"httpAddonVersion picks the HTTP add-on's release": test.#AddonRender & {
	addon: ".."
	parameter: {httpAddon: true, httpAddonVersion: "0.15.0"}
	expect: components: "keda-add-ons-http": properties: chart: version: "0.15.0"
}

"refuses an HTTP add-on before 0.14.0, which has no InterceptorRoute": test.#AddonRender & {
	addon: ".."
	parameter: {httpAddon: true, httpAddonVersion: "0.13.0"}
	expect: error: =~"0.13.0"
}

"with Flux the HTTP add-on is a second HelmRelease at its own version, waiting for KEDA": test.#AddonRender & {
	addon: ".."
	parameter: {httpAddon: true, installWith: "flux"}
	expect: components: keda: properties: objects: [_, {metadata: name: "keda"}, {
		kind: "HelmRelease"
		metadata: name: "keda-add-ons-http"
		spec: {
			chart: spec: {chart: "keda-add-ons-http", version: "0.16.0"}
			dependsOn: [{name: "keda", namespace: "vela-system"}]
		}
	}]
}

"with Argo CD the HTTP add-on is a second Application at its own version": test.#AddonRender & {
	addon: ".."
	parameter: {httpAddon: true, installWith: "argo"}
	expect: components: keda: properties: objects: [{metadata: name: "keda"}, {
		metadata: name: "keda-add-ons-http"
		spec: source: {chart: "keda-add-ons-http", targetRevision: "0.16.0"}
	}]
}

"values reach the HTTP add-on under its chart's name": test.#AddonRender & {
	addon: ".."
	parameter: {httpAddon: true, values: "keda-add-ons-http": interceptor: replicas: min: 1}
	expect: components: "keda-add-ons-http": properties: values: interceptor: replicas: min: 1
}

// What 2.x released: vela addon upgrade carries stored parameters forward and cannot unset one.

"accepts upgradeCRD from 2.x and ignores it, either way": test.#AddonRender & {
	addon: ".."
	parameter: {upgradeCRD: true, clusters: ["local"]}
	expect: {
		components: keda: properties: values: {
			crds: additionalAnnotations: _keep
			operator: replicaCount: 1
			webhooks: replicaCount: 1
			logging: _
		} @exact()
		application: spec: policies: [{name: "deploy-keda", properties: clusters: ["local"]}] @contains()
	}
}

"upgradeCRD false is ignored too": test.#AddonRender & {
	addon: ".."
	parameter: upgradeCRD: false
	expect: components: keda: properties: values: {
		crds: _
		operator: _
		webhooks: _
		logging: _
	} @exact()
}

// The scaler credentials ConfigTemplate.

"ships the scaler credentials config template, one per project and sensitive": test.#AddonRender & {
	addon: ".."
	expect: configTemplates: "config-template-keda-credentials": {
		metadata: {
			labels: "config.oam.dev/scope":          "project"
			annotations: "config.oam.dev/sensitive": "true"
		}
	}
}

// What a Config of each type writes is proven on a cluster; here, that the template offers the vendor types.
"the scaler credentials template offers the Azure types, and a Cosmos DB lease account defaulting to the first": test.#AddonRender & {
	addon: ".."
	expect: configTemplates: "config-template-keda-credentials": data: {
		schema:   =~"- azure-storage\\s+- azure-eventhub\\s+- azure-cosmosdb\\s+- azure-service-principal\\s+- azure-pipelines\\s"
		template: =~"leaseConnection: parameter.connection"
	}
}

"with the HTTP add-on, its release is uninstalled before KEDA's, while KEDA still clears the interceptor's ScaledObject": test.#AddonRender & {
	addon: ".."
	parameter: httpAddon: true
	expect: application: spec: policies: [{
		name: "keda-keep-crds"
		properties: {
			order: "dependency"
			rules: [{selector: componentNames: ["keda", "keda-add-ons-http"], strategy: "never"}]
		}
	}] @contains()
}

"without the HTTP add-on, the uninstall has no order": test.#AddonRender & {
	addon: ".."
	expect: application: spec: policies: [{type: "garbage-collect", properties: order: _}] @contains() @not()
}
