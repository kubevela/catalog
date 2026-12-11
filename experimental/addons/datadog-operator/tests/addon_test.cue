import "vela/test"

// The identity a crate install stamps on each of the datadog-operator crate's v1alpha1 definitions.
_crate: {
	kind:  string
	_name: string
	metadata: name: "datadog-operator-v1alpha1-\(_name)"
	spec: {crate: "datadog-operator", apiVersion: "v1alpha1"}
}

// The crate's install: an Application holding every v1alpha1 definition.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-datadog-operator"
	spec: components: [{
		properties: {
			objects: [
				for n in ["monitor", "slo", "dashboard", "metric", "agent-profile", "api-test", "browser-test", "catalog-entity", "downtime", "slo-correction", "notification-rule", "notebook"] {
					_crate & {kind: "ComponentDefinition", _name: n}
				},
				for n in ["autoscaler", "instrumentation", "service", "uptime-check", "catalog"] {
					_crate & {kind: "TraitDefinition", _name: n}
				},
			] @contains()
		}
	}]
}]

// The chart's values under the default parameters.
_defaultValues: {
	replicaCount:         1
	apiKeyExistingSecret: "datadog-secret"
	appKeyExistingSecret: "datadog-secret"
	site:                 "datadoghq.com"
	clusterName?:         _|_
	logLevel:             "info"
	watchNamespaces: [""]
	datadogMonitor: enabled:         false
	datadogSLO: enabled:             false
	datadogDashboard: enabled:       false
	datadogAgentProfile: enabled:    false
	datadogGenericResource: enabled: false
	datadogCRDs: {
		keepCrds: true
		crds: {
			datadogSLOs:             true
			datadogDashboards:       true
			datadogAgentProfiles:    true
			datadogGenericResources: true
		}
	}
	apiKey?:            _|_
	appKey?:            _|_
	resources?:         _|_
	nodeSelector?:      _|_
	tolerations?:       _|_
	affinity?:          _|_
	priorityClassName?: _|_
	image?:             _|_
	imagePullSecrets?:  _|_
}

// The DatadogAgent under the default parameters.
_defaultAgent: {
	apiVersion: "datadoghq.com/v2alpha1"
	kind:       "DatadogAgent"
	metadata: {name: "datadog", namespace: "datadog", finalizers: ["foregroundDeletion"]}
	spec: {
		global: {
			site: "datadoghq.com"
			credentials: {
				apiSecret: {secretName: "datadog-secret", keyName: "api-key"}
				appSecret: {secretName: "datadog-secret", keyName: "app-key"}
			} @exact()
			clusterName?: _|_
			registry?:    _|_
		}
		features: {
			apm: enabled: true
			logCollection: {enabled: true, containerCollectAll: true}
			liveProcessCollection: enabled: false
			npm: enabled:                   false
			usm: enabled:                   false
			admissionController: enabled:   true
			clusterChecks: enabled:         true
			externalMetricsServer: {enabled: false, useDatadogMetrics: false}
			autoscaling: workload: enabled: false
			prometheusScrape: enabled:      false
		} @exact()
	}
}

"installs the operator chart into datadog, its DatadogAgent after it, and every definition": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "datadog-operator": {
			type:       "helmchart"
			dependsOn?: _|_
			properties: {
				chart: {source: "datadog-operator", repoURL: "https://helm.datadoghq.com", version: "2.33.0"}
				release: {name: "datadog-operator", namespace: "datadog"}
				values:   _defaultValues
				options?: _|_
			}
		}
		components: "datadog-agent": {
			type: "k8s-objects"
			dependsOn: ["datadog-operator"]
			properties: objects: [_defaultAgent]
		}
		components: "crate-datadog-operator": _crateDefs
		// The shared install's check step alone.
		definitions: {WorkflowStepDefinition: "datadog-operator-install-check": _} @exact()
		plan: scenarios: {agent: true, flux: false, argo: false}
	}
}

"deploys to every cluster, keeps the CRDs, and deletes the DatadogAgent before the operator": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		policies: [
			{type: "topology", name: "deploy-datadog-operator", properties: {clusterLabelSelector: {}, clusters?: _|_}},
			{
				name: "datadog-operator-keep-crds"
				type: "garbage-collect"
				properties: rules: [{selector: {componentNames: ["datadog-operator"], resourceTypes: ["CustomResourceDefinition"]}, strategy: "never"}]
			},
			{type: "garbage-collect", name: "datadog-operator-delete-order", properties: order: "dependency"},
		] @contains()
	}
}

"under Argo CD on named clusters, the DatadogAgent still goes in the foreground before the chart": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "argo", clusters: ["edge-1"]}
	expect: {
		components: "datadog-agent": {
			dependsOn: ["datadog-operator"]
			properties: objects: [{kind: "DatadogAgent", metadata: finalizers: ["foregroundDeletion"]}]
		}
		application: spec: policies: [{type: "garbage-collect", name: "datadog-operator-delete-order", properties: order: "dependency"}] @contains()
	}
}

"named clusters replace every cluster": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["local", "edge-1"]
	expect: application: spec: {
		policies: [{type: "topology", name: "deploy-datadog-operator", properties: {clusters: ["local", "edge-1"], clusterLabelSelector?: _|_}}] @contains()
	}
}

"chartInstall false ships the definitions alone, with no DatadogAgent": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		components: {
			"crate-datadog-operator": _crateDefs
			"datadog-operator"?:      _|_
			"datadog-agent"?:         _|_
		}
		plan: scenarios: agent: false
	}
}

"agent false installs the operator alone, for a DatadogAgent you write": test.#AddonRender & {
	addon: ".."
	parameter: agent: false
	expect: {
		components: "datadog-operator": type: "helmchart"
		components: "datadog-agent"?: _|_
		plan: scenarios: agent: false
	}
}

"installWith flux renders a HelmRelease, and the DatadogAgent waits on it": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		components: "datadog-operator": {
			type: "k8s-objects"
			properties: objects: [{
				kind: "HelmRepository"
				spec: url: "https://helm.datadoghq.com"
			}, {
				kind: "HelmRelease"
				metadata: name: "datadog-operator"
				spec: {
					targetNamespace: "datadog"
					chart: spec: {chart: "datadog-operator", version: "2.33.0"}
					values: {apiKeyExistingSecret: "datadog-secret", datadogCRDs: keepCrds: true}
				}
			}]
		}
		components: "datadog-agent": dependsOn: ["datadog-operator"]
		plan: {
			dependencies: [{name: "fluxcd", version: ">=4.0.0"}] @contains()
		}
	}
}

"installWith argo renders an Argo CD Application": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		components: "datadog-operator": properties: objects: [{
			kind: "Application"
			spec: {
				source: {repoURL: "https://helm.datadoghq.com", chart: "datadog-operator", targetRevision: "2.33.0", helm: values: =~"apiKeyExistingSecret: datadog-secret"}
				destination: namespace: "datadog"
			}
		}]
		plan: {
			dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
		}
	}
}

"a version and a mirror override the pinned ones": test.#AddonRender & {
	addon: ".."
	parameter: {version: "2.33.1", chart: repoURL: "https://charts.example.com/datadog"}
	expect: components: "datadog-operator": properties: chart: {source: "datadog-operator", repoURL: "https://charts.example.com/datadog", version: "2.33.1"}
}

"takes a range within the major, from the oldest chart it knows": test.#AddonRender & {
	addon: ".."
	parameter: version: "^2.28.0"
	expect: components: "datadog-operator": properties: chart: version: "^2.28.0"
}

// 2.28.0 (operator 1.31.0) is the oldest chart whose CRDs take every field and type the definitions write.
"takes the oldest chart whose CRDs take everything the definitions write": test.#AddonRender & {
	addon: ".."
	parameter: version: "2.28.0"
	expect: components: "datadog-operator": properties: chart: version: "2.28.0"
}

"refuses a chart older than that": test.#AddonRender & {
	addon: ".."
	parameter: version: "2.27.0"
	expect: error:      =~"version 2.27.0 is older than 2.28.0, the oldest this addon supports"
}

"refuses a range starting below that chart": test.#AddonRender & {
	addon: ".."
	parameter: version: "^2"
	expect: error:      =~"version \\^2 starts below 2.28.0"
}

"refuses a range spanning majors": test.#AddonRender & {
	addon: ".."
	parameter: version: ">=2.33.0 <4"
	expect: error:      =~"spans more than one major"
}

"refuses a version it cannot read": test.#AddonRender & {
	addon: ".."
	parameter: version: "latest"
	expect: error:      =~"parameter.version: \"latest\" is not a version or a version range"
}

"credentialsSecret names the Secret both the operator and the DatadogAgent read": test.#AddonRender & {
	addon: ".."
	parameter: credentialsSecret: "dd-keys"
	expect: {
		components: "datadog-operator": properties: values: {apiKeyExistingSecret: "dd-keys", appKeyExistingSecret: "dd-keys"}
		components: "datadog-agent": properties: objects: [{spec: global: credentials: {
			apiSecret: {secretName: "dd-keys", keyName: "api-key"}
			appSecret: {secretName: "dd-keys", keyName: "app-key"}
		}}]
	}
}

"refuses a credentialsSecret that is not a Secret name": test.#AddonRender & {
	addon: ".."
	parameter: credentialsSecret: "Datadog_Secret"
	expect: error:                =~#"invalid value "Datadog_Secret""#
}

"refuses an API key in values, which the ResourceTracker would record": test.#AddonRender & {
	addon: ".."
	parameter: values: apiKey: "0123456789abcdef"
	expect: error: =~"values.apiKey would be recorded in plain text in the ResourceTracker: put the key in the Secret credentialsSecret names"
}

"refuses an application key in values": test.#AddonRender & {
	addon: ".."
	parameter: values: appKey: "0123456789abcdef"
	expect: error: =~"values.appKey would be recorded in plain text in the ResourceTracker: put the key in the Secret credentialsSecret names"
}

"refuses an API key in agentSpec": test.#AddonRender & {
	addon: ".."
	parameter: agentSpec: global: credentials: apiKey: "0123456789abcdef"
	expect: error: =~"agentSpec.global.credentials.apiKey would be recorded in plain text in the ResourceTracker: put the key in the Secret credentialsSecret names"
}

"site sends the operator and the agent to another Datadog site": test.#AddonRender & {
	addon: ".."
	parameter: site: "datadoghq.eu"
	expect: {
		components: "datadog-operator": properties: values: site: "datadoghq.eu"
		components: "datadog-agent": properties: objects: [{spec: global: site: "datadoghq.eu"}]
	}
}

"uk1.datadoghq.com is a Datadog site": test.#AddonRender & {
	addon: ".."
	parameter: site: "uk1.datadoghq.com"
	expect: components: "datadog-agent": properties: objects: [{spec: global: site: "uk1.datadoghq.com"}]
}

"us2.ddog-gov.com is a Datadog site": test.#AddonRender & {
	addon: ".."
	parameter: site: "us2.ddog-gov.com"
	expect: components: "datadog-operator": properties: values: site: "us2.ddog-gov.com"
}

"refuses a site Datadog doesn't run": test.#AddonRender & {
	addon: ".."
	parameter: site: "datadoghq.io"
	expect: error:   =~"datadoghq.io"
}

"clusterName names the cluster to both": test.#AddonRender & {
	addon: ".."
	parameter: clusterName: "shop-prod"
	expect: {
		components: "datadog-operator": properties: values: clusterName: "shop-prod"
		components: "datadog-agent": properties: objects: [{spec: global: clusterName: "shop-prod"}]
	}
}

"refuses a cluster name Datadog can't take": test.#AddonRender & {
	addon: ".."
	parameter: clusterName: "Shop_Prod"
	expect: error:          =~#"invalid value "Shop_Prod""#
}

"features turn the agent's products on and off": test.#AddonRender & {
	addon: ".."
	parameter: features: {
		apm:                 false
		logs:                false
		processes:           true
		networkMonitoring:   true
		serviceMonitoring:   true
		admissionController: false
		clusterChecks:       false
		externalMetrics:     true
	}
	expect: components: "datadog-agent": properties: objects: [{spec: features: {
		apm: enabled: false
		logCollection: {enabled: false, containerCollectAll: false}
		liveProcessCollection: enabled: true
		npm: enabled:                   true
		usm: enabled:                   true
		admissionController: enabled:   false
		clusterChecks: enabled:         false
		externalMetricsServer: {enabled: true, useDatadogMetrics: true}
		autoscaling: workload: enabled: false
		prometheusScrape: enabled:      false
	}}]
}

"autoscaling turns on workload autoscaling and the admission controller it needs": test.#AddonRender & {
	addon: ".."
	parameter: features: {autoscaling: true, admissionController: false}
	expect: components: "datadog-agent": properties: objects: [{spec: features: {
		autoscaling: workload: enabled: true
		admissionController: enabled: true
	}}]
}

"prometheusScrape has the agent scrape whatever carries prometheus.io annotations": test.#AddonRender & {
	addon: ".."
	parameter: features: prometheusScrape: true
	expect: components: "datadog-agent": properties: objects: [{spec: features: prometheusScrape: {enabled: true} @exact()}]
}

"prometheusScrape is off by default": test.#AddonRender & {
	addon: ".."
	expect: components: "datadog-agent": properties: objects: [{spec: features: prometheusScrape: {enabled: false} @exact()}]
}

"agentSpec is merged over what the parameters set, and wins": test.#AddonRender & {
	addon: ".."
	parameter: agentSpec: {
		features: {
			apm: enabled:     false
			oomKill: enabled: true
		}
		override: nodeAgent: tolerations: [{operator: "Exists"}]
	}
	expect: components: "datadog-agent": properties: objects: [{spec: {
		features: {
			apm: enabled:           false
			oomKill: enabled:       true
			logCollection: enabled: true
		}
		override: nodeAgent: tolerations: [{operator: "Exists"}]
		global: site: "datadoghq.com"
	}}]
}

"apiResources switch on the operator's controllers for monitors, SLOs, dashboards, profiles and generic resources": test.#AddonRender & {
	addon: ".."
	parameter: apiResources: {monitors: true, slos: true, dashboards: true, agentProfiles: true, genericResources: true}
	expect: components: "datadog-operator": properties: values: {
		datadogMonitor: enabled:         true
		datadogSLO: enabled:             true
		datadogDashboard: enabled:       true
		datadogAgentProfile: enabled:    true
		datadogGenericResource: enabled: true
	}
}

"watchNamespaces limits the operator to the namespaces named": test.#AddonRender & {
	addon: ".."
	parameter: watchNamespaces: ["datadog", "shop"]
	expect: components: "datadog-operator": properties: values: watchNamespaces: ["datadog", "shop"]
}

"replicas scale the operator": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 2
	expect: components: "datadog-operator": properties: values: replicaCount: 2
}

"refuses no replicas": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 0
	expect: error:       =~"replicas"
}

"keepCRDs false lets disabling remove the CRDs": test.#AddonRender & {
	addon: ".."
	parameter: keepCRDs: false
	expect: {
		components: "datadog-operator": properties: values: datadogCRDs: keepCrds: false
		application: spec: {
			policies: [{name: "datadog-operator-keep-crds"}] @contains() @not()
		}
	}
}

"values.datadogCRDs.keepCrds false does the same": test.#AddonRender & {
	addon: ".."
	parameter: values: datadogCRDs: keepCrds: false
	expect: application: spec: {
		policies: [{name: "datadog-operator-keep-crds"}] @contains() @not()
	}
}

"logLevel reaches the operator": test.#AddonRender & {
	addon: ".."
	parameter: logLevel: "debug"
	expect: components: "datadog-operator": properties: values: logLevel: "debug"
}

"pod settings reach the operator": test.#AddonRender & {
	addon: ".."
	parameter: {
		resources: requests: {cpu: "100m", memory: "128Mi"}
		nodeSelector: pool: "platform"
		tolerations: [{key: "platform", operator: "Exists"}]
		affinity: podAntiAffinity: preferredDuringSchedulingIgnoredDuringExecution: [{weight: 100, podAffinityTerm: topologyKey: "kubernetes.io/hostname"}]
		priorityClassName: "system-cluster-critical"
	}
	expect: components: "datadog-operator": properties: values: {
		resources: requests: {cpu: "100m", memory: "128Mi"}
		nodeSelector: pool: "platform"
		tolerations: [{key: "platform", operator: "Exists"}]
		affinity: podAntiAffinity: preferredDuringSchedulingIgnoredDuringExecution: [{weight: 100}]
		priorityClassName: "system-cluster-critical"
	}
}

"refuses memory that is not a quantity": test.#AddonRender & {
	addon: ".."
	parameter: resources: limits: memory: "1 GB"
	expect: error: =~#"invalid value "1 GB""#
}

"imageRegistry moves the operator and the agent to a mirror; pull secrets reach the operator": test.#AddonRender & {
	addon: ".."
	parameter: {imageRegistry: "registry.example.com/datadog/", imagePullSecrets: ["mirror-creds"]}
	expect: {
		components: "datadog-operator": properties: values: {
			image: repository: "registry.example.com/datadog/operator"
			imagePullSecrets: [{name: "mirror-creds"}]
		}
		components: "datadog-agent": properties: objects: [{spec: global: registry: "registry.example.com/datadog"}]
	}
}

"values win over a parameter's mapping": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, values: {replicaCount: 3, watchNamespaces: ["datadog"]}}
	expect: components: "datadog-operator": properties: values: {replicaCount: 3, watchNamespaces: ["datadog"]}
}

"refuses installWith without chartInstall": test.#AddonRender & {
	addon: ".."
	parameter: {chartInstall: false, installWith: "flux"}
	expect: error: =~"installWith has no effect with chartInstall false"
}

"the chart needs Kubernetes 1.20 or later": test.#AddonRender & {
	addon: ".."
	facts: kubernetes: "v1.19.16"
	expect: error:     =~"1.20"
}

"the definitions alone have no Kubernetes floor of their own": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	facts: kubernetes:       "v1.19.16"
	expect: components: "crate-datadog-operator": _crateDefs
}

// The installed chart version is recorded only by a real install, so the upgrade rules are proved on k3d, not here.
"an upgrade from an earlier 1.x renders as a fresh install does": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	expect: {
		components: "datadog-operator": properties: chart: version: "2.33.0"
		components: "datadog-agent": properties: objects: [_defaultAgent]
	}
}
