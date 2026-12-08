import "vela/test"

_backend: {
	definition: "../crates/agent-router/v1alpha1/definitions/backend"
	context: {name: *"openai" | string, namespace: "ai"}
}

// _tls is the BackendTLSPolicy for a public endpoint, checked against the system's CAs.
_tls: {
	#host:      string
	apiVersion: "gateway.networking.k8s.io/v1"
	kind:       "BackendTLSPolicy"
	metadata: name: "openai"
	spec: {
		targetRefs: [{group: "gateway.envoyproxy.io", kind: "Backend", name: "openai"}] @exact()
		validation: {wellKnownCACertificates: "System", hostname: #host}
	}
}

"openai: the public endpoint over TLS, its API key from a Secret by name": test.#ComponentRender & _backend & {
	parameter: {provider: "openai", credentialsSecret: "openai-key"}
	expect: {
		output: {
			apiVersion: "aigateway.envoyproxy.io/v1beta1"
			kind:       "AIServiceBackend"
			metadata: name: "openai"
			spec: {
				schema: {name: "OpenAI", version?: _|_}
				backendRef: {name: "openai", kind: "Backend", group: "gateway.envoyproxy.io"}
			}
		}
		outputs: {
			backend: {
				apiVersion: "gateway.envoyproxy.io/v1alpha1"
				kind:       "Backend"
				metadata: name: "openai"
				spec: {
					endpoints: [{fqdn: {hostname: "api.openai.com", port: 443}}] @exact()
				}
			}
			tls: _tls & {#host: "api.openai.com"}
			security: {
				apiVersion: "aigateway.envoyproxy.io/v1beta1"
				kind:       "BackendSecurityPolicy"
				metadata: name: "openai"
				spec: {
					targetRefs: [{group: "aigateway.envoyproxy.io", kind: "AIServiceBackend", name: "openai"}] @exact()
					type: "APIKey"
					apiKey: secretRef: name: "openai-key"
				}
			}
		}
	}
}

"anthropic: Anthropic's own schema and key header": test.#ComponentRender & _backend & {
	parameter: {provider: "anthropic", credentialsSecret: "anthropic-key"}
	expect: {
		output: spec: schema: name: "Anthropic"
		outputs: backend: spec: endpoints: [{fqdn: hostname: "api.anthropic.com"}]
		outputs: security: spec: {type: "AnthropicAPIKey", anthropicAPIKey: secretRef: name: "anthropic-key", apiKey?: _|_}
	}
}

"cohere: the v2 API": test.#ComponentRender & _backend & {
	parameter: {provider: "cohere", credentialsSecret: "cohere-key"}
	expect: {
		output: spec: schema: {name: "Cohere", version: "v2"}
		outputs: backend: spec: endpoints: [{fqdn: hostname: "api.cohere.com"}]
		outputs: security: spec: {type: "APIKey", apiKey: secretRef: name: "cohere-key"}
	}
}

"aws-bedrock: the region's endpoint, and the Envoy proxies' own identity without a Secret": test.#ComponentRender & _backend & {
	parameter: {provider: "aws-bedrock", region: "eu-west-1"}
	expect: {
		output: spec: schema: name: "AWSBedrock"
		outputs: backend: spec: endpoints: [{fqdn: hostname: "bedrock-runtime.eu-west-1.amazonaws.com"}]
		outputs: tls: _tls & {#host: "bedrock-runtime.eu-west-1.amazonaws.com"}
		outputs: security: spec: {type: "AWSCredentials", awsCredentials: {region: "eu-west-1", credentialsFile?: _|_}}
	}
}

"aws-anthropic: Claude on Bedrock, a credentials file from a Secret": test.#ComponentRender & _backend & {
	parameter: {provider: "aws-anthropic", region: "us-east-1", credentialsSecret: "aws-creds"}
	expect: {
		output: spec: schema: {name: "AWSAnthropic", version: "bedrock-2023-05-31"}
		outputs: security: spec: awsCredentials: {region: "us-east-1", credentialsFile: secretRef: name: "aws-creds"}
	}
}

"azure-openai: the resource's host and an API key": test.#ComponentRender & _backend & {
	parameter: {provider: "azure-openai", host: "shop.openai.azure.com", credentialsSecret: "azure-key"}
	expect: {
		output: spec: schema: {name: "AzureOpenAI", version: "2025-01-01-preview"}
		outputs: backend: spec: endpoints: [{fqdn: {hostname: "shop.openai.azure.com", port: 443}}]
		outputs: security: spec: {type: "AzureAPIKey", azureAPIKey: secretRef: name: "azure-key"}
	}
}

"azure-openai with azureIdentity: an Entra ID application's client secret": test.#ComponentRender & _backend & {
	parameter: {
		provider:          "azure-openai"
		host:              "shop.openai.azure.com"
		apiVersion:        "2024-10-21"
		credentialsSecret: "azure-app"
		azureIdentity: {clientID: "client", tenantID: "tenant"}
	}
	expect: {
		output: spec: schema: version: "2024-10-21"
		outputs: security: spec: {
			type: "AzureCredentials"
			azureCredentials: {clientID: "client", tenantID: "tenant", clientSecretRef: name: "azure-app"}
			azureAPIKey?: _|_
		}
	}
}

"gcp-vertex: the region's endpoint, the project, and a service account key": test.#ComponentRender & _backend & {
	parameter: {provider: "gcp-vertex", region: "us-central1", project: "shop-ai", credentialsSecret: "gcp-key"}
	expect: {
		output: spec: schema: name: "GCPVertexAI"
		outputs: backend: spec: endpoints: [{fqdn: hostname: "us-central1-aiplatform.googleapis.com"}]
		outputs: security: spec: {type: "GCPCredentials", gcpCredentials: {projectName: "shop-ai", region: "us-central1", credentialsFile: secretRef: name: "gcp-key"}}
	}
}

"gcp-anthropic: Claude on Vertex AI": test.#ComponentRender & _backend & {
	parameter: {provider: "gcp-anthropic", region: "us-east5", project: "shop-ai", credentialsSecret: "gcp-key"}
	expect: output: spec: schema: {name: "GCPAnthropic", version: "vertex-2023-10-16"}
}

"openai-compatible: a server in the cluster, plain HTTP, no key and no policy": test.#ComponentRender & _backend & {
	context: name: "local"
	parameter: {provider: "openai-compatible", host: "vllm.models.svc.cluster.local", port: 8000}
	expect: {
		output: spec: {schema: name: "OpenAI", backendRef: name: "local"}
		outputs: backend: spec: endpoints: [{fqdn: {hostname: "vllm.models.svc.cluster.local", port: 8000}}]
		outputs: tls?:      _|_
		outputs: security?: _|_
	}
}

"openai-compatible over TLS with a key, on 443 by default": test.#ComponentRender & _backend & {
	parameter: {provider: "openai-compatible", host: "llm.example.com", tls: true, credentialsSecret: "llm-key"}
	expect: {
		outputs: backend: spec: endpoints: [{fqdn: {hostname: "llm.example.com", port: 443}}]
		outputs: tls: _tls & {#host: "llm.example.com"}
		outputs: security: spec: {type: "APIKey", apiKey: secretRef: name: "llm-key"}
	}
}

"host overrides a provider's endpoint, such as a regional or private one": test.#ComponentRender & _backend & {
	parameter: {provider: "openai", host: "eu.api.openai.com", credentialsSecret: "openai-key"}
	expect: outputs: backend: spec: endpoints: [{fqdn: hostname: "eu.api.openai.com"}]
}

"refuses a hosted provider without its credentials": test.#ComponentRender & _backend & {
	parameter: provider: "openai"
	expect: error:       =~"provider openai needs credentialsSecret"
}

"refuses azure-openai without its resource's host": test.#ComponentRender & _backend & {
	parameter: {provider: "azure-openai", credentialsSecret: "azure-key"}
	expect: error: =~"provider azure-openai needs host"
}

"refuses openai-compatible without a host": test.#ComponentRender & _backend & {
	parameter: provider: "openai-compatible"
	expect: error:       =~"provider openai-compatible needs host"
}

"refuses aws-bedrock without a region": test.#ComponentRender & _backend & {
	parameter: provider: "aws-bedrock"
	expect: error:       =~"provider aws-bedrock needs region"
}

"refuses gcp-vertex without a project": test.#ComponentRender & _backend & {
	parameter: {provider: "gcp-vertex", region: "us-central1", credentialsSecret: "gcp-key"}
	expect: error: =~"provider gcp-vertex needs project"
}

"healthy once Agent Router accepts the backend and its credentials": test.#ComponentStatus & _backend & {
	parameter: {provider: "openai", credentialsSecret: "openai-key"}
	observed: {
		output: status: conditions: [{type: "Accepted", status: "True"}]
		outputs: security: status: conditions: [{type: "Accepted", status: "True"}]
	}
	expect: {healthy: true, message: "openai at api.openai.com:443", details: {provider: "openai", host: "api.openai.com", credentials: "openai-key"}}
}

"a credentials policy Agent Router refuses says so": test.#ComponentStatus & _backend & {
	parameter: {provider: "openai", credentialsSecret: "openai-key"}
	observed: {
		output: status: conditions: [{type: "Accepted", status: "True"}]
		outputs: security: status: conditions: [{type: "NotAccepted", status: "False", reason: "ReconciliationFailed", message: "invalid BackendSecurityPolicy"}]
	}
	expect: {healthy: false, message: "Credentials: invalid BackendSecurityPolicy"}
}

"a backend with no policy is healthy on its own acceptance": test.#ComponentStatus & _backend & {
	parameter: {provider: "openai-compatible", host: "vllm.models.svc.cluster.local", port: 8000}
	observed: output: status: conditions: [{type: "Accepted", status: "True"}]
	expect: {healthy: true, message: "openai-compatible at vllm.models.svc.cluster.local:8000", details: credentials: "none"}
}

"waiting before Agent Router reports": test.#ComponentStatus & _backend & {
	parameter: {provider: "openai", credentialsSecret: "openai-key"}
	observed: output: status: {}
	expect: {healthy: false, message: "Waiting for Agent Router"}
}

"the provider's default reaches the status too": test.#ComponentStatus & _backend & {
	parameter: credentialsSecret: "openai-key"
	observed: {
		output: status: conditions: [{type: "Accepted", status: "True"}]
		outputs: security: status: conditions: [{type: "Accepted", status: "True"}]
	}
	expect: {healthy: true, message: "openai at api.openai.com:443", details: provider: "openai"}
}
