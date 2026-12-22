package main

import "list"

// The chart's built-in agents, each a subchart <name>-agent.
_builtinAgents: ["k8s", "kgateway", "istio", "promql", "observability", "argo-rollouts", "helm", "cilium-policy", "cilium-manager", "cilium-debug"]

// builtinAgents is optional: a list's default doesn't reach the parameter schema, and VelaUX's form requires any field the schema lists as required.
_agents: [if parameter.builtinAgents != _|_ {parameter.builtinAgents}, []][0]

// The chart's key under providers for each defaultModel.provider.
_providerKeys: {OpenAI: "openAI", Anthropic: "anthropic", AzureOpenAI: "azureOpenAI", Gemini: "gemini", Ollama: "ollama"}

_model:    parameter.defaultModel
_provider: _providerKeys[_model.provider]
_tools:    parameter.toolServer
_db:       parameter.database

// The user's values for the kagent chart, read for the credentials refused below.
_userValues: [if parameter.values != _|_ if parameter.values.kagent != _|_ {parameter.values.kagent}, {}][0]
_userProviders: [if _userValues.providers != _|_ {_userValues.providers}, {}][0]

// Chart values that take a credential as plain text, which would sit in the addon's Application and the Helm release.
_plainCredentials: [
	for k, p in _userProviders if (p & {...}) != _|_ if p.apiKey != _|_ {
		path: "providers.\(k).apiKey"
		fix:  "create a Secret and name it in defaultModel.secret"
	},
	if _userProviders.azureOpenAI.config.azureAdToken != _|_ if _userProviders.azureOpenAI.config.azureAdToken != "" {
		path: "providers.azureOpenAI.config.azureAdToken"
		fix:  "give an API key in a Secret instead, named in defaultModel.secret"
	},
	if _userValues.database.postgres.url != _|_ if _userValues.database.postgres.url != "" {
		path: "database.postgres.url"
		fix:  "put the URL in a Secret and name it in database.external"
	},
	if _userValues["grafana-mcp"].grafana.serviceAccountToken != _|_ if _userValues["grafana-mcp"].grafana.serviceAccountToken != "" {
		path: "grafana-mcp.grafana.serviceAccountToken"
		fix:  "leave it unset"
	},
	for f in ["clientSecret", "cookieSecret"] if _userValues["oauth2-proxy"].config[f] != _|_ if _userValues["oauth2-proxy"].config[f] != "" {
		path: "oauth2-proxy.config.\(f)"
		fix:  "put it in a Secret and name the Secret in oauth2-proxy.config.existingSecret"
	},
	if _userValues["kagent-tools"].tools.prometheus.password != _|_ if _userValues["kagent-tools"].tools.prometheus.password != "" {
		path: "kagent-tools.tools.prometheus.password"
		fix:  "leave it unset"
	},
	if _userValues["kagent-tools"].tools.grafana.apiKey != _|_ if _userValues["kagent-tools"].tools.grafana.apiKey != "" {
		path: "kagent-tools.tools.grafana.apiKey"
		fix:  "leave it unset"
	},
]

_problems: [
	for c in _plainCredentials {"values.kagent.\(c.path) holds a credential in plain text, which would sit in the addon's Application and Helm release: \(c.fix)"},
	if parameter.highAvailability && parameter.replicas < 2 {
		"highAvailability needs replicas of 2 or more: a PodDisruptionBudget over one pod blocks every drain"
	},
	if parameter.memory && _db.external == _|_ {
		"memory needs database.external: agent memory needs the pgvector extension, which the bundled PostgreSQL has not"
	},
	if _tools.access == "off" && len(_agents) > 0 {
		"toolServer.access off removes the tool server the built-in agents use: turn them off, or keep the tool server"
	},
	if _tools.readSecrets && _tools.access != "read" {
		"toolServer.readSecrets applies to read access: admin reads every Secret already, and off runs no tool server"
	},
	if _tools.shareWith != _|_ && _tools.access == "off" {
		"toolServer.shareWith shares the built-in tool server, and toolServer.access is off"
	},
	if _tools.shareWith != _|_ && !parameter.chartInstall {
		"toolServer.shareWith shares the tool server the chart installs, and chartInstall is false"
	},
	if _tools.shareWith != _|_ if _tools.shareWith.from == "Selector" && _tools.shareWith.namespaceLabels == _|_ {
		"toolServer.shareWith from Selector needs namespaceLabels, the labels a namespace must carry"
	},
	if _tools.shareWith != _|_ if _tools.shareWith.from == "All" && _tools.shareWith.namespaceLabels != _|_ {
		"toolServer.shareWith from All shares with every namespace: drop namespaceLabels"
	},
	if _model.provider == "AzureOpenAI" && _model.azure == _|_ {
		"defaultModel.provider AzureOpenAI needs defaultModel.azure.endpoint"
	},
	if _model.provider != "AzureOpenAI" && _model.azure != _|_ {
		"defaultModel.azure applies to provider AzureOpenAI, and the provider is \(_model.provider)"
	},
	if _model.provider != "Ollama" && _model.ollamaHost != _|_ {
		"defaultModel.ollamaHost applies to provider Ollama, and the provider is \(_model.provider)"
	},
	if _model.provider == "Ollama" && _model.secret != _|_ {
		"defaultModel.secret: Ollama takes no API key"
	},
]

// Each parameter becomes a default, so the same key in parameter.values.kagent wins.
_values: {
	providers: {
		default: *_provider | _
		if _model.model != _|_ {
			(_provider): model: *_model.model | _
		}
		if _model.secret != _|_ {
			(_provider): {
				apiKeySecretRef: *_model.secret.name | _
				apiKeySecretKey: *_model.secret.key | _
			}
		}
		if _model.ollamaHost != _|_ {
			ollama: config: host: *_model.ollamaHost | _
		}
		if _model.azure != _|_ {
			azureOpenAI: config: {
				azureEndpoint: *_model.azure.endpoint | _
				if _model.azure.deployment != _|_ {azureDeployment: *_model.azure.deployment | _}
				if _model.azure.apiVersion != _|_ {apiVersion: *_model.azure.apiVersion | _}
			}
		}
	}

	// Upstream runs every built-in agent; the addon runs those named.
	for a in _builtinAgents {
		"\(a)-agent": enabled: *list.Contains(_agents, a) | _
	}
	"grafana-mcp": enabled: *list.Contains(_agents, "observability") | _

	"kagent-tools": {
		replicaCount: *parameter.replicas | _
		// Upstream's default is admin: a ClusterRole of every verb on every resource, and the shell tool.
		if _tools.access == "read" {
			rbac: readOnly: *true | _
			tools: args: *["--read-only"] | _
		}
		if _tools.access == "off" {
			enabled: *false | _
		}
		if _tools.groups != _|_ {
			tools: enabledTools: *_tools.groups | _
		}
		if _tools.readSecrets {
			rbac: allowSecrets: *true | _
		}
		if parameter.highAvailability {
			podDisruptionBudget: enabled: *true | _
		}
		if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
		if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
		if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
		if parameter.imageRegistry != _|_ {
			tools: image: registry: *parameter.imageRegistry | _
		}
	}

	kmcp: {
		controller: replicaCount: *parameter.replicas | _
		if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
		if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
		if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
		if parameter.imageRegistry != _|_ {
			image: repository: *"\(parameter.imageRegistry)/kagent-dev/kmcp/controller" | _
		}
		if parameter.imagePullSecrets != _|_ {
			imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _
		}
	}

	controller: {
		replicas: *parameter.replicas | _
		if parameter.highAvailability {pdb: enabled: *true | _}
		if parameter.monitoring {metrics: enabled: *true | _}
		if parameter.resources != _|_ {resources: *parameter.resources | _}
		if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
		if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
		if parameter.affinity != _|_ {affinity: *parameter.affinity | _}

		// The URL is read from the Secret's file, so it never passes through values.
		if _db.external != _|_ {
			volumes: *[{name: "kagent-database", secret: secretName: _db.external.secretName}] | _
			volumeMounts: *[{name: "kagent-database", mountPath: "/etc/kagent/database", readOnly: true}] | _
		}
	}

	ui: {
		replicas: *parameter.replicas | _
		if parameter.highAvailability {pdb: enabled: *true | _}
		if parameter.resources != _|_ {resources: *parameter.resources | _}
		if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
		if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
		if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
	}

	database: postgres: {
		if _db.external != _|_ {
			bundled: enabled: *false | _
			urlFile: *"/etc/kagent/database/\(_db.external.key)" | _
		}
		if _db.external == _|_ {
			bundled: {
				storage: *_db.storage | _
				if _db.storageClassName != _|_ {storageClassName: *_db.storageClassName | _}
				if parameter.imageRegistry != _|_ {image: registry: *parameter.imageRegistry | _}
			}
		}
		if parameter.memory {vectorEnabled: *true | _}
	}

	if parameter.watchNamespaces != _|_ {
		// The chart refuses namespaced RBAC that leaves out its own namespace.
		rbac: namespaces: *[parameter.namespace, for n in parameter.watchNamespaces if n != parameter.namespace {n}] | _
	}
	if parameter.tracing != _|_ {
		otel: tracing: {
			enabled: *true | _
			exporter: otlp: endpoint: *parameter.tracing.endpoint | _
		}
	}
	if parameter.imageRegistry != _|_ {
		registry: *parameter.imageRegistry | _
	}
	if parameter.imagePullSecrets != _|_ {
		// The controller and UI read imagePullSecrets, the bundled PostgreSQL and the tool server global's.
		imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _
		global: imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _
	}
}

_install: {
	name:      "kagent"
	namespace: parameter.namespace
	chart: {
		source:     "kagent"
		repoURL:    "oci://ghcr.io/kagent-dev/kagent/helm"
		version:    parameter.version
		minVersion: "0.10.0"
		// kagent 1.x is a different product (Agent Substrate, a new API group): definitions for it would be a new set.
		majors: [0]
	}
	keepCRDs: parameter.keepCRDs
	// kagent's CRDs come in a chart of their own, which must be installed first.
	charts: [{
		name: "kagent-crds"
		crds: true
	}, {
		name: "kagent"
		after: ["kagent-crds"]
		values: _values
	}]

	if len(_problems) > 0 {
		_refuseKagent: "\(_problems[0])": true & false
	}
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [
			for c in _install.components {c},
			_resourceTopology,
			if _tools.shareWith != _|_ {_sharedToolServer},
		]
		// The hub alone unless clusters are named: each cluster needs its own model Secret.
		policies: [for p in _install.policies {p}, {
			type: "topology"
			name: "deploy-kagent"
			properties: clusters: [if parameter.clusters != _|_ {parameter.clusters}, ["local"]][0]
		}]
	}
}
