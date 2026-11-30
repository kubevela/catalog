import "vela/test"

_kagent: addon: ".."

_noAgents: {
	"k8s-agent": enabled:            false
	"kgateway-agent": enabled:       false
	"istio-agent": enabled:          false
	"promql-agent": enabled:         false
	"observability-agent": enabled:  false
	"argo-rollouts-agent": enabled:  false
	"helm-agent": enabled:           false
	"cilium-policy-agent": enabled:  false
	"cilium-manager-agent": enabled: false
	"cilium-debug-agent": enabled:   false
	"grafana-mcp": enabled:          false
}

// Defaults and installers

// The identity a crate install stamps on each of the kagent crate's v1alpha1 definitions, which Applications name as
// kagent/v1alpha1/<name>.
_crate: {
	kind:  string
	_name: string
	metadata: {
		name: "kagent-v1alpha1-\(_name)"
		labels: {
			"definition.oam.dev/crate":             "kagent"
			"definition.oam.dev/crate-api-version": "v1alpha1"
			"definition.oam.dev/name":              _name
		}
		annotations: "definition.oam.dev/crate-full-name": "kagent-v1alpha1-\(_name)"
	}
	spec: {crate: "kagent", apiVersion: "v1alpha1"}
}

// The crate's install: an Application holding the v1alpha1 line's definitions.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-kagent"
	spec: components: [{
		name: "kagent-v1alpha1-defs"
		properties: objects: [
			_crate & {kind: "TraitDefinition", _name: "agent-runtime"},
			_crate & {kind: "ComponentDefinition", _name: "agent"},
			_crate & {kind: "ComponentDefinition", _name: "mcp-server"},
			_crate & {kind: "ComponentDefinition", _name: "model"},
			_crate & {kind: "ComponentDefinition", _name: "remote-mcp-server"},
			_crate & {kind: "TraitDefinition", _name: "tool-access"},
		]
	}]
}]

// No component installs the chart.
_noChart: spec: components: [{type: "helmchart"}] @contains() @not()

"installs the CRDs chart, then kagent, from the OCI repository at the pinned version": test.#AddonRender & _kagent & {
	expect: {
		components: {
			"kagent-crds": {
				type: "helmchart"
				properties: {
					chart: {source: "oci://ghcr.io/kagent-dev/kagent/helm/kagent-crds", version: "0.10.7", repoURL?: _|_}
					release: {name: "kagent-crds", namespace: "kagent"}
					values: {}
				}
				dependsOn?: _|_
			}
			kagent: {
				type: "helmchart"
				dependsOn: ["kagent-crds"]
				properties: {
					chart: {source: "oci://ghcr.io/kagent-dev/kagent/helm/kagent", version: "0.10.7", repoURL?: _|_}
					release: {name: "kagent", namespace: "kagent"}
					values: _noAgents & {
						providers: {default: "openAI", openAI?: _|_}
						"kagent-tools": {rbac: readOnly: true, tools: args: ["--read-only"]}
						controller: replicas: 1
						ui: replicas:         1
						database: postgres: bundled: storage: "500Mi"
					}
				}
			}
		}
		// The crate component is named for the crate Application it holds.
		components: "crate-kagent": _crateDefs
		definitions: {} @exact()
	}
}

"sends nothing the chart already defaults, beyond what the addon sets on purpose": test.#AddonRender & _kagent & {
	expect: components: kagent: properties: values: {
		controller: {metrics?: _|_, pdb?: _|_, resources?: _|_, nodeSelector?: _|_}
		ui: {pdb?: _|_, resources?: _|_}
		registry?:         _|_
		imagePullSecrets?: _|_
		rbac?:             _|_
		otel?:             _|_
		kmcp: image?: _|_
	}
}

"deploys to the hub alone unless clusters are named": test.#AddonRender & _kagent & {
	expect: application: spec: {
		policies: [{type: "topology", name: "deploy-kagent", properties: clusters: ["local"]}] @contains()
	}
}

"deploys to the named clusters": test.#AddonRender & _kagent & {
	parameter: clusters: ["local", "edge-1"]
	expect: application: spec: {
		policies: [{type: "topology", properties: clusters: ["local", "edge-1"]}] @contains()
	}
}

"the release follows the namespace": test.#AddonRender & _kagent & {
	parameter: namespace: "agents"
	expect: components: {
		"kagent-crds": properties: release: namespace: "agents"
		kagent: properties: release: namespace:        "agents"
	}
}

"keeps the CRDs, and every agent and model, when the addon is disabled": test.#AddonRender & _kagent & {
	expect: application: spec: {
		policies: [{
			name: "kagent-keep-crds"
			type: "garbage-collect"
			properties: rules: [{
				selector: {componentNames: ["kagent-crds", "kagent"], resourceTypes: ["CustomResourceDefinition"]}
				strategy: "never"
			}]
		}] @contains()
	}
}

"keepCRDs false drops the keep rule": test.#AddonRender & _kagent & {
	parameter: keepCRDs: false
	expect: application: spec: {
		policies: [{name: "kagent-keep-crds"}] @contains() @not()
	}
}

"keepCRDs false leaves both Flux charts without the keep post-renderer": test.#AddonRender & _kagent & {
	parameter: {installWith: "flux", keepCRDs: false}
	expect: components: kagent: properties: objects: [_, {
		metadata: name:       "kagent-crds"
		spec: postRenderers?: _|_
	}, {
		metadata: name:       "kagent"
		spec: postRenderers?: _|_
	}]
}

"ships the resource topology, so the resource tree shows each agent's and MCP server's pods": test.#AddonRender & _kagent & {
	expect: components: "kagent-resource-topology": {
		type: "k8s-objects"
		properties: objects: [{
			kind: "ConfigMap"
			metadata: {
				name:      "kagent-topology"
				namespace: "vela-system"
				labels: {"rules.oam.dev/resources": "true", "rules.oam.dev/resource-format": "json"}
			}
			data: rules: =~#""kind":"Agent""#
		}]
	}
}

"the topology rules name Agent and MCPServer, each over its Deployment and Service": test.#AddonRender & _kagent & {
	expect: components: "kagent-resource-topology": properties: objects: [{
		data: rules: =~#"^\[\{"parentResourceType":\{"group":"kagent.dev","kind":"Agent"\},"childrenResourceType":\[\{"apiVersion":"apps/v1","kind":"Deployment"\},\{"apiVersion":"v1","kind":"Service"\}\]\},\{"parentResourceType":\{"group":"kagent.dev","kind":"MCPServer"\}"#
	}]
}

"chartInstall false installs no chart, but still ships the definitions and the topology": test.#AddonRender & _kagent & {
	parameter: chartInstall: false
	expect: {
		application: _noChart
		components: {
			"kagent-resource-topology": type: "k8s-objects"
			"crate-kagent": _crateDefs
		}
	}
}

"installWith flux renders an OCI repository and a HelmRelease per chart, the CRDs kept on uninstall": test.#AddonRender & _kagent & {
	parameter: installWith: "flux"
	expect: components: kagent: {
		type: "k8s-objects"
		properties: objects: [{
			kind: "HelmRepository"
			metadata: {name: "kagent", namespace: "vela-system"}
			spec: {url: "oci://ghcr.io/kagent-dev/kagent/helm", type: "oci"}
		}, {
			kind: "HelmRelease"
			metadata: name: "kagent-crds"
			spec: {
				releaseName:     "kagent-crds"
				targetNamespace: "kagent"
				chart: spec: {chart: "kagent-crds", version: "0.10.7"}
				dependsOn?: _|_
				postRenderers: [{kustomize: patches: [{target: kind: "CustomResourceDefinition", patch: =~"helm.sh/resource-policy: keep"}]}]
			}
		}, {
			kind: "HelmRelease"
			metadata: name: "kagent"
			spec: {
				releaseName: "kagent"
				chart: spec: {chart: "kagent", version: "0.10.7"}
				dependsOn: [{name: "kagent-crds", namespace: "vela-system"}]
				values: providers: default: "openAI"
				postRenderers: [{kustomize: patches: [{target: kind: "CustomResourceDefinition", patch: =~"helm.sh/resource-policy: keep"}]}]
			}
		}]
	}
}

"installWith argo renders an Application per chart, the CRDs one without the finalizer": test.#AddonRender & _kagent & {
	parameter: installWith: "argo"
	expect: components: kagent: {
		type: "k8s-objects"
		properties: objects: [{
			kind: "Application"
			metadata: {name: "kagent-crds", finalizers: []}
			spec: source: {repoURL: "oci://ghcr.io/kagent-dev/kagent/helm/kagent-crds", path: ".", chart?: _|_, targetRevision: "0.10.7"}
		}, {
			kind: "Application"
			metadata: {name: "kagent", finalizers: ["resources-finalizer.argocd.argoproj.io"]}
			spec: {
				source: {repoURL: "oci://ghcr.io/kagent-dev/kagent/helm/kagent", path: ".", chart?: _|_, helm: {releaseName: "kagent", values: =~"default: openAI"}}
				syncPolicy: retry: limit: -1
			}
		}]
	}
}

"a mirror replaces the repository for both charts": test.#AddonRender & _kagent & {
	parameter: chart: repoURL: "oci://registry.example.com/kagent"
	expect: components: {
		"kagent-crds": properties: chart: source: "oci://registry.example.com/kagent/kagent-crds"
		kagent: properties: chart: source:        "oci://registry.example.com/kagent/kagent"
	}
}

"the vela installer replaces both charts' CRDs rather than patching them": test.#AddonRender & _kagent & {
	expect: application: spec: {
		policies: [{
			name: "kagent-replace-crds"
			type: "resource-update"
			properties: rules: [{
				selector: {componentNames: ["kagent-crds", "kagent"], resourceTypes: ["CustomResourceDefinition"]}
				strategy: op: "replace"
			}]
		}] @contains()
	}
}

"Flux and Argo CD apply the CRDs themselves, so get no replace policy": test.#AddonRender & _kagent & {
	parameter: installWith: "argo"
	expect: application: spec: {
		policies: [{name: "kagent-replace-crds"}] @contains() @not()
	}
}

// Versions

"an exact version reaches both charts": test.#AddonRender & _kagent & {
	parameter: version: "0.10.6"
	expect: components: {
		"kagent-crds": properties: chart: version: "0.10.6"
		kagent: properties: chart: version:        "0.10.6"
	}
}

"refuses a range on the vela installer, which pulls an OCI chart by exact version": test.#AddonRender & _kagent & {
	parameter: version: "~0.10.7"
	expect: error:      =~"version ~0.10.7 is a range, and the vela installer pulls an OCI chart by its exact version: give one"
}

"takes a range with Flux": test.#AddonRender & _kagent & {
	parameter: {installWith: "flux", version: "~0.10.7"}
	expect: components: kagent: properties: objects: [_, {spec: chart: spec: version: "~0.10.7"}, {spec: chart: spec: version: "~0.10.7"}]
}

"refuses a range that crosses a 0.x minor, even with Flux": test.#AddonRender & _kagent & {
	parameter: {installWith: "flux", version: ">=0.10 <1"}
	expect: error: =~"version >=0.10 <1 spans more than one 0.x minor"
}

"refuses kagent 1.x, a different product this addon has no definitions for": test.#AddonRender & _kagent & {
	parameter: version: "1.0.1"
	expect: error:      =~"version 1.0.1 is major 1: this addon has definitions for major 0"
}

"refuses a version below 0.10.0": test.#AddonRender & _kagent & {
	parameter: version: "0.9.12"
	expect: error:      =~"version 0.9.12 is older than 0.10.0, the oldest this addon supports"
}

// Values and releaseName

"values are keyed by chart, and win over what the parameters set": test.#AddonRender & _kagent & {
	parameter: values: kagent: {controller: replicas: 3, providers: default: "anthropic", "k8s-agent": enabled: true}
	expect: components: kagent: properties: values: {
		controller: replicas: 3
		ui: replicas:         1
		providers: default:   "anthropic"
		"k8s-agent": enabled: true
	}
}

"values reach the CRDs chart by its name": test.#AddonRender & _kagent & {
	parameter: values: "kagent-crds": kmcp: enabled: false
	expect: components: "kagent-crds": properties: values: kmcp: enabled: false
}

"refuses values not keyed by chart": test.#AddonRender & _kagent & {
	parameter: values: controller: replicas: 3
	expect: error: =~"values is keyed by chart on this addon: controller is not one of kagent-crds, kagent"
}

"refuses releaseName, since the two releases keep their charts' names": test.#AddonRender & _kagent & {
	parameter: releaseName: "mine"
	expect: error:          =~#"releaseName names one release, and this addon installs 2 charts \(kagent-crds, kagent\): leave it unset"#
}

// Credentials in values

"refuses a provider's API key in values": test.#AddonRender & _kagent & {
	parameter: values: kagent: providers: openAI: apiKey: "sk-not-a-real-key"
	expect: error: {
		message: =~"values.kagent.providers.openAI.apiKey holds a credential in plain text"
		message: !~"sk-not-a-real-key"
	}
}

"refuses an Azure AD token in values": test.#AddonRender & _kagent & {
	parameter: values: kagent: providers: azureOpenAI: config: azureAdToken: "token"
	expect: error: =~"values.kagent.providers.azureOpenAI.config.azureAdToken holds a credential in plain text"
}

"takes the chart's empty Azure AD token in values": test.#AddonRender & _kagent & {
	parameter: values: kagent: providers: azureOpenAI: config: azureAdToken: ""
	expect: components: kagent: properties: values: providers: azureOpenAI: config: azureAdToken: ""
}

"refuses a database URL in values": test.#AddonRender & _kagent & {
	parameter: values: kagent: database: postgres: url: "postgres://kagent:pw@db:5432/kagent"
	expect: error: =~"values.kagent.database.postgres.url holds a credential in plain text"
}

"refuses the Grafana MCP token in values": test.#AddonRender & _kagent & {
	parameter: values: kagent: "grafana-mcp": grafana: serviceAccountToken: "glsa_x"
	expect: error: =~"values.kagent.grafana-mcp.grafana.serviceAccountToken holds a credential in plain text"
}

"refuses the oauth2-proxy client secret in values": test.#AddonRender & _kagent & {
	parameter: values: kagent: "oauth2-proxy": config: clientSecret: "x"
	expect: error: =~"values.kagent.oauth2-proxy.config.clientSecret holds a credential in plain text"
}

"refuses the oauth2-proxy cookie secret in values": test.#AddonRender & _kagent & {
	parameter: values: kagent: "oauth2-proxy": config: cookieSecret: "x"
	expect: error: =~"values.kagent.oauth2-proxy.config.cookieSecret holds a credential in plain text"
}

"refuses the tool server's Prometheus password in values": test.#AddonRender & _kagent & {
	parameter: values: kagent: "kagent-tools": tools: prometheus: password: "x"
	expect: error: =~"values.kagent.kagent-tools.tools.prometheus.password holds a credential in plain text"
}

"refuses the tool server's Grafana API key in values": test.#AddonRender & _kagent & {
	parameter: values: kagent: "kagent-tools": tools: grafana: apiKey: "x"
	expect: error: =~"values.kagent.kagent-tools.tools.grafana.apiKey holds a credential in plain text"
}

// Default model

"the default model is OpenAI with the chart's Secret unless set": test.#AddonRender & _kagent & {
	expect: components: kagent: properties: values: providers: {default: "openAI", openAI?: _|_}
}

"a default model's provider, model and Secret map onto the chart's provider block": test.#AddonRender & _kagent & {
	parameter: defaultModel: {provider: "Anthropic", model: "claude-sonnet-4-5", secret: {name: "anthropic", key: "API_KEY"}}
	expect: components: kagent: properties: values: providers: {
		default: "anthropic"
		anthropic: {model: "claude-sonnet-4-5", apiKeySecretRef: "anthropic", apiKeySecretKey: "API_KEY"}
	}
}

"each provider maps to its chart key": test.#AddonRender & _kagent & {
	parameter: defaultModel: provider: "Gemini"
	expect: components: kagent: properties: values: providers: default: "gemini"
}

"an Ollama default model takes its host": test.#AddonRender & _kagent & {
	parameter: defaultModel: {provider: "Ollama", model: "llama3.2", ollamaHost: "http://host.k3d.internal:11434"}
	expect: components: kagent: properties: values: providers: {
		default: "ollama"
		ollama: {model: "llama3.2", config: host: "http://host.k3d.internal:11434"}
	}
}

"an Azure OpenAI default model takes its endpoint, deployment and API version": test.#AddonRender & _kagent & {
	parameter: defaultModel: {
		provider: "AzureOpenAI"
		secret: {name: "azure", key: "AZURE_KEY"}
		azure: {endpoint: "https://shop.openai.azure.com", deployment: "gpt-4-1-mini", apiVersion: "2024-10-21"}
	}
	expect: components: kagent: properties: values: providers: {
		default: "azureOpenAI"
		azureOpenAI: {
			apiKeySecretRef: "azure"
			apiKeySecretKey: "AZURE_KEY"
			config: {azureEndpoint: "https://shop.openai.azure.com", azureDeployment: "gpt-4-1-mini", apiVersion: "2024-10-21"}
		}
	}
}

"refuses Azure OpenAI without its endpoint": test.#AddonRender & _kagent & {
	parameter: defaultModel: provider: "AzureOpenAI"
	expect: error: =~"defaultModel.provider AzureOpenAI needs defaultModel.azure.endpoint"
}

"refuses azure for another provider": test.#AddonRender & _kagent & {
	parameter: defaultModel: azure: endpoint: "https://shop.openai.azure.com"
	expect: error: =~"defaultModel.azure applies to provider AzureOpenAI, and the provider is OpenAI"
}

"refuses ollamaHost for another provider": test.#AddonRender & _kagent & {
	parameter: defaultModel: ollamaHost: "http://ollama:11434"
	expect: error: =~"defaultModel.ollamaHost applies to provider Ollama, and the provider is OpenAI"
}

"refuses a Secret for Ollama, which takes no key": test.#AddonRender & _kagent & {
	parameter: defaultModel: {provider: "Ollama", secret: {name: "x", key: "y"}}
	expect: error: =~"defaultModel.secret: Ollama takes no API key"
}

"refuses a provider the chart has no block for": test.#AddonRender & _kagent & {
	parameter: defaultModel: provider: "Bedrock"
	expect: error: =~"defaultModel.provider"
}

// Built-in agents

"no built-in agent runs unless named": test.#AddonRender & _kagent & {
	expect: components: kagent: properties: values: _noAgents
}

"named built-in agents run, the rest stay off": test.#AddonRender & _kagent & {
	parameter: builtinAgents: ["k8s", "helm"]
	expect: components: kagent: properties: values: {
		"k8s-agent": enabled:           true
		"helm-agent": enabled:          true
		"istio-agent": enabled:         false
		"grafana-mcp": enabled:         false
		"observability-agent": enabled: false
	}
}

"the observability agent brings its Grafana MCP server": test.#AddonRender & _kagent & {
	parameter: builtinAgents: ["observability"]
	expect: components: kagent: properties: values: {
		"observability-agent": enabled: true
		"grafana-mcp": enabled:         true
	}
}

"refuses a built-in agent the chart has not": test.#AddonRender & _kagent & {
	parameter: builtinAgents: ["shell"]
	expect: error: =~"builtinAgents"
}

// Tool server

"the built-in tool server is read-only unless asked": test.#AddonRender & _kagent & {
	expect: components: kagent: properties: values: "kagent-tools": {
		enabled?: _|_
		rbac: {readOnly: true, allowSecrets?: _|_}
		tools: {args: ["--read-only"], enabledTools?: _|_}
	}
}

"admin access is the chart's own tool server": test.#AddonRender & _kagent & {
	parameter: toolServer: access: "admin"
	expect: components: kagent: properties: values: "kagent-tools": {enabled?: _|_, rbac?: _|_, tools?: _|_}
}

"off removes the tool server": test.#AddonRender & _kagent & {
	parameter: toolServer: access: "off"
	expect: components: kagent: properties: values: "kagent-tools": {enabled: false, rbac?: _|_}
}

"refuses the tool server off while built-in agents use it": test.#AddonRender & _kagent & {
	parameter: {toolServer: access: "off", builtinAgents: ["k8s"]}
	expect: error: =~"toolServer.access off removes the tool server the built-in agents use"
}

"tool groups limit what the tool server offers": test.#AddonRender & _kagent & {
	parameter: toolServer: groups: ["k8s", "helm"]
	expect: components: kagent: properties: values: "kagent-tools": tools: enabledTools: ["k8s", "helm"]
}

"refuses a tool group the tool server has not": test.#AddonRender & _kagent & {
	parameter: toolServer: groups: ["shell"]
	expect: error: =~"groups"
}

"readSecrets lets the read-only tool server read Secrets": test.#AddonRender & _kagent & {
	parameter: toolServer: readSecrets: true
	expect: components: kagent: properties: values: "kagent-tools": rbac: {readOnly: true, allowSecrets: true}
}

"refuses readSecrets with admin access": test.#AddonRender & _kagent & {
	parameter: toolServer: {access: "admin", readSecrets: true}
	expect: error: =~"toolServer.readSecrets applies to read access"
}

"the tool server is kagent's own unless shared": test.#AddonRender & _kagent & {
	expect: components: "kagent-shared-tool-server"?: _|_
}

"shareWith shares the tool server with labelled namespaces, through its own RemoteMCPServer": test.#AddonRender & _kagent & {
	parameter: toolServer: shareWith: namespaceLabels: "kagent.dev/tools": "shared"
	expect: components: "kagent-shared-tool-server": {
		type: "k8s-objects"
		dependsOn: ["kagent"]
		properties: objects: [{
			apiVersion: "kagent.dev/v1alpha2"
			kind:       "RemoteMCPServer"
			metadata: {name: "kagent-shared-tool-server", namespace: "kagent"}
			spec: {
				url:      "http://kagent-tools.kagent:8084/mcp"
				protocol: "STREAMABLE_HTTP"
				allowedNamespaces: {from: "Selector", selector: matchLabels: "kagent.dev/tools": "shared"}
			}
		}]
	}
}

"shareWith All shares the tool server with every namespace": test.#AddonRender & _kagent & {
	parameter: {namespace: "agents", toolServer: shareWith: from: "All"}
	expect: components: "kagent-shared-tool-server": properties: objects: [{
		metadata: namespace: "agents"
		spec: {
			url: "http://kagent-tools.agents:8084/mcp"
			allowedNamespaces: {from: "All", selector?: _|_}
		}
	}]
}

"refuses a Selector share with no labels": test.#AddonRender & _kagent & {
	parameter: toolServer: shareWith: from: "Selector"
	expect: error: =~"toolServer.shareWith from Selector needs namespaceLabels"
}

"refuses labels with an All share": test.#AddonRender & _kagent & {
	parameter: toolServer: shareWith: {from: "All", namespaceLabels: team: "a"}
	expect: error: =~"toolServer.shareWith from All shares with every namespace: drop namespaceLabels"
}

"refuses sharing a tool server that is off": test.#AddonRender & _kagent & {
	parameter: toolServer: {access: "off", shareWith: from: "All"}
	expect: error: =~"toolServer.shareWith shares the built-in tool server, and toolServer.access is off"
}

"refuses sharing without the chart": test.#AddonRender & _kagent & {
	parameter: {chartInstall: false, toolServer: shareWith: from: "All"}
	expect: error: =~"toolServer.shareWith shares the tool server the chart installs, and chartInstall is false"
}

// Namespaces and the database

"watchNamespaces limits kagent to those namespaces and its own": test.#AddonRender & _kagent & {
	parameter: watchNamespaces: ["team-a", "kagent", "team-b"]
	expect: components: kagent: properties: values: rbac: namespaces: ["kagent", "team-a", "team-b"]
}

"an external database is read from a Secret, and the bundled one is off": test.#AddonRender & _kagent & {
	parameter: database: external: {secretName: "kagent-db", key: "url"}
	expect: components: kagent: properties: values: {
		database: postgres: {
			bundled: {enabled: false, storage?: _|_}
			urlFile: "/etc/kagent/database/url"
		}
		controller: {
			volumes: [{name: "kagent-database", secret: secretName: "kagent-db"}]
			volumeMounts: [{name: "kagent-database", mountPath: "/etc/kagent/database", readOnly: true}]
		}
	}
}

"the bundled database takes its size and storage class": test.#AddonRender & _kagent & {
	parameter: database: {storage: "2Gi", storageClassName: "fast"}
	expect: components: kagent: properties: values: database: postgres: bundled: {storage: "2Gi", storageClassName: "fast"}
}

"memory turns on pgvector in the external database": test.#AddonRender & _kagent & {
	parameter: {memory: true, database: external: secretName: "kagent-db"}
	expect: components: kagent: properties: values: database: postgres: {vectorEnabled: true, urlFile: "/etc/kagent/database/url"}
}

"refuses memory on the bundled database": test.#AddonRender & _kagent & {
	parameter: memory: true
	expect: error:     =~"memory needs database.external"
}

// Pods

"replicas reach every kagent Deployment": test.#AddonRender & _kagent & {
	parameter: replicas: 2
	expect: components: kagent: properties: values: {
		controller: replicas:         2
		ui: replicas:                 2
		"kagent-tools": replicaCount: 2
		kmcp: controller: replicaCount: 2
	}
}

"highAvailability adds a PodDisruptionBudget to each": test.#AddonRender & _kagent & {
	parameter: {replicas: 2, highAvailability: true}
	expect: components: kagent: properties: values: {
		controller: pdb: enabled:                     true
		ui: pdb: enabled:                             true
		"kagent-tools": podDisruptionBudget: enabled: true
	}
}

"refuses highAvailability with one replica": test.#AddonRender & _kagent & {
	parameter: highAvailability: true
	expect: error:               =~"highAvailability needs replicas of 2 or more"
}

"monitoring turns on the controller's metrics": test.#AddonRender & _kagent & {
	parameter: monitoring: true
	expect: components: kagent: properties: values: controller: metrics: enabled: true
}

"tracing exports traces to the OTLP endpoint": test.#AddonRender & _kagent & {
	parameter: tracing: endpoint: "http://otel-collector.observability:4317"
	expect: components: kagent: properties: values: otel: tracing: {enabled: true, exporter: otlp: endpoint: "http://otel-collector.observability:4317"}
}

"resources reach the controller and the UI": test.#AddonRender & _kagent & {
	parameter: resources: {requests: {cpu: "200m", memory: "256Mi"}, limits: memory: "1Gi"}
	expect: components: kagent: properties: values: {
		controller: resources: {requests: {cpu: "200m", memory: "256Mi"}, limits: memory: "1Gi"}
		ui: resources: {requests: {cpu: "200m", memory: "256Mi"}, limits: memory: "1Gi"}
	}
}

"refuses a memory request with no unit it knows": test.#AddonRender & _kagent & {
	parameter: resources: requests: memory: "lots"
	expect: error: =~"memory"
}

"node placement reaches every kagent pod": test.#AddonRender & _kagent & {
	parameter: {
		nodeSelector: pool: "system"
		tolerations: [{key: "dedicated", value: "system", effect: "NoSchedule"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool", operator: "In", values: ["system"]}]}]
	}
	expect: components: kagent: properties: values: {
		controller: {nodeSelector: pool: "system", tolerations: [{key: "dedicated", operator: "Equal", value: "system", effect: "NoSchedule"}], affinity: nodeAffinity: _}
		ui: {nodeSelector: pool: "system", tolerations: [_], affinity: nodeAffinity: _}
		"kagent-tools": {nodeSelector: pool: "system", tolerations: [_], affinity: nodeAffinity: _}
		kmcp: {nodeSelector: pool: "system", tolerations: [_], affinity: nodeAffinity: _}
	}
}

"an image registry moves every image kagent pulls": test.#AddonRender & _kagent & {
	parameter: imageRegistry: "registry.example.com"
	expect: components: kagent: properties: values: {
		registry: "registry.example.com"
		"kagent-tools": tools: image: registry: "registry.example.com"
		kmcp: image: repository: "registry.example.com/kagent-dev/kmcp/controller"
		database: postgres: bundled: image: registry: "registry.example.com"
	}
}

"image pull secrets reach every kagent pod": test.#AddonRender & _kagent & {
	parameter: imagePullSecrets: ["regcred"]
	expect: components: kagent: properties: values: {
		imagePullSecrets: [{name: "regcred"}]
		global: imagePullSecrets: [{name: "regcred"}]
		kmcp: imagePullSecrets: [{name: "regcred"}]
	}
}
