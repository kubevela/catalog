backend: {
	type:        "component"
	description: "A model provider for Agent Router: where requests go (OpenAI, Anthropic, AWS Bedrock, Azure OpenAI, GCP Vertex AI, Cohere, or a self-hosted OpenAI-compatible server) and the Secret holding the credentials the gateway adds to them. An ai-route sends models to it."
	attributes: {
		workload: {
			definition: {
				apiVersion: "aigateway.envoyproxy.io/v1beta1"
				kind:       "AIServiceBackend"
			}
			type: "aiservicebackends.aigateway.envoyproxy.io"
		}
		status: {
			healthPolicy: #"""
				_accepted: *[for c in context.output.status.conditions if c.type == "Accepted" && c.status == "True" {c}] | []
				_policy: *[for c in context.outputs.security.status.conditions if c.type == "Accepted" && c.status == "True" {c}] | []
				isHealth: len(_accepted) > 0 && (context.outputs.security == _|_ || len(_policy) > 0)
				"""#
			customStatus: #"""
				_conditions: *context.output.status.conditions | []
				_policy: *context.outputs.security.status.conditions | []
				_endpoint: *context.outputs.backend.spec.endpoints[0].fqdn | {}
				// The status sees the parameters as given, without their defaults.
				_provider: *parameter.provider | "openai"
				message: [
					for c in _conditions if c.type == "NotAccepted" {c.message},
					for c in _policy if c.type == "NotAccepted" {"Credentials: \(c.message)"},
					if len([for c in _conditions if c.type == "Accepted" {c}]) > 0 if context.outputs.security == _|_ || len([for c in _policy if c.type == "Accepted" {c}]) > 0 {
						"\(_provider) at \(_endpoint.hostname):\(_endpoint.port)"
					},
					"Waiting for Agent Router",
				][0]
				"""#
			details: #"""
				provider: *parameter.provider | "openai"
				if context.outputs.backend.spec.endpoints[0].fqdn.hostname != _|_ {host: context.outputs.backend.spec.endpoints[0].fqdn.hostname}
				credentials: *parameter.credentialsSecret | "none"
				"""#
		}
	}
}

template: {
	let P = parameter.provider
	let Region = *parameter.region | ""
	let Hosts = {
		openai:              "api.openai.com"
		anthropic:           "api.anthropic.com"
		cohere:              "api.cohere.com"
		"aws-bedrock":       "bedrock-runtime.\(Region).amazonaws.com"
		"aws-anthropic":     "bedrock-runtime.\(Region).amazonaws.com"
		"gcp-vertex":        "\(Region)-aiplatform.googleapis.com"
		"gcp-anthropic":     "\(Region)-aiplatform.googleapis.com"
		"azure-openai":      ""
		"openai-compatible": ""
	}
	let Host = [if parameter.host != _|_ {parameter.host}, Hosts[P]][0]
	let TLS = [if P != "openai-compatible" {true}, if parameter.tls != _|_ if parameter.tls {true}, false][0]
	let Port = [if parameter.port != _|_ {parameter.port}, if TLS {443}, 80][0]
	let Secret = *parameter.credentialsSecret | ""

	output: {
		apiVersion: "aigateway.envoyproxy.io/v1beta1"
		kind:       "AIServiceBackend"
		metadata: name: context.name
		spec: {
			schema: {
				openai: name:              "OpenAI"
				"openai-compatible": name: "OpenAI"
				anthropic: name:           "Anthropic"
				cohere: {name: "Cohere", version: "v2"}
				"aws-bedrock": name: "AWSBedrock"
				"aws-anthropic": {name: "AWSAnthropic", version: "bedrock-2023-05-31"}
				"azure-openai": {name: "AzureOpenAI", version: *parameter.apiVersion | "2025-01-01-preview"}
				"gcp-vertex": name: "GCPVertexAI"
				"gcp-anthropic": {name: "GCPAnthropic", version: "vertex-2023-10-16"}
			}[P]
			backendRef: {name: context.name, kind: "Backend", group: "gateway.envoyproxy.io"}
		}
	}

	outputs: {
		backend: {
			apiVersion: "gateway.envoyproxy.io/v1alpha1"
			kind:       "Backend"
			metadata: name: context.name
			spec: endpoints: [{fqdn: {hostname: Host, port: Port}}]
		}
		if TLS {
			tls: {
				apiVersion: "gateway.networking.k8s.io/v1"
				kind:       "BackendTLSPolicy"
				metadata: name: context.name
				spec: {
					targetRefs: [{group: "gateway.envoyproxy.io", kind: "Backend", name: context.name}]
					validation: {wellKnownCACertificates: "System", hostname: Host}
				}
			}
		}

		// The credentials are read from the Secret by name: none of them passes through the Application.
		if P != "openai-compatible" || Secret != "" {
			security: {
				apiVersion: "aigateway.envoyproxy.io/v1beta1"
				kind:       "BackendSecurityPolicy"
				metadata: name: context.name
				spec: {
					targetRefs: [{group: "aigateway.envoyproxy.io", kind: "AIServiceBackend", name: context.name}]
					if P == "openai" || P == "cohere" || P == "openai-compatible" {
						type: "APIKey"
						apiKey: secretRef: name: Secret
					}
					if P == "anthropic" {
						type: "AnthropicAPIKey"
						anthropicAPIKey: secretRef: name: Secret
					}
					if P == "azure-openai" && parameter.azureIdentity == _|_ {
						type: "AzureAPIKey"
						azureAPIKey: secretRef: name: Secret
					}
					if P == "azure-openai" && parameter.azureIdentity != _|_ {
						type: "AzureCredentials"
						azureCredentials: {
							clientID: parameter.azureIdentity.clientID
							tenantID: parameter.azureIdentity.tenantID
							clientSecretRef: {name: Secret}
						}
					}
					if P == "aws-bedrock" || P == "aws-anthropic" {
						type: "AWSCredentials"
						awsCredentials: {
							region: Region
							if Secret != "" {credentialsFile: secretRef: name: Secret}
						}
					}
					if P == "gcp-vertex" || P == "gcp-anthropic" {
						type: "GCPCredentials"
						gcpCredentials: {
							projectName: *parameter.project | ""
							region:      Region
							credentialsFile: secretRef: name: Secret
						}
					}
				}
			}
		}
	}

	errs: [
		if Secret == "" if P != "openai-compatible" && P !~ "^aws-" {
			"provider \(P) needs credentialsSecret, the Secret holding its \([if P =~ "^gcp-" {"service_account.json"}, if parameter.azureIdentity != _|_ {"client-secret"}, "apiKey"][0])"
		},
		if Host == "" {"provider \(P) needs host, such as \([if P == "azure-openai" {"example.openai.azure.com"}, "vllm.models.svc.cluster.local"][0])"},
		if Region == "" if P =~ "^(aws|gcp)-" {"provider \(P) needs region, such as \([if P =~ "^aws-" {"us-east-1"}, "us-central1"][0])"},
		if parameter.project == _|_ if P =~ "^gcp-" {"provider \(P) needs project, the GCP project the model runs in"},
	]

	parameter: {
		// +usage=Who serves the models: openai, anthropic, cohere, aws-bedrock (any model on Bedrock), aws-anthropic (Claude on Bedrock, in Anthropic's own API), azure-openai, gcp-vertex (Gemini on Vertex AI), gcp-anthropic (Claude on Vertex AI), or openai-compatible, a server that speaks OpenAI's API, such as vLLM, KServe or llm-d
		// +ui:label=Provider
		// +ui:optionLabel=openai:OpenAI
		// +ui:optionLabel=anthropic:Anthropic
		// +ui:optionLabel=cohere:Cohere
		// +ui:optionLabel=aws-bedrock:AWS Bedrock
		// +ui:optionLabel=aws-anthropic:Anthropic on AWS Bedrock
		// +ui:optionLabel=azure-openai:Azure OpenAI
		// +ui:optionLabel=gcp-vertex:GCP Vertex AI
		// +ui:optionLabel=gcp-anthropic:Anthropic on GCP Vertex AI
		// +ui:optionLabel=openai-compatible:OpenAI-compatible server
		provider: *"openai" | "anthropic" | "cohere" | "aws-bedrock" | "aws-anthropic" | "azure-openai" | "gcp-vertex" | "gcp-anthropic" | "openai-compatible"
		// +usage=Host name to send to. Default: the provider's public endpoint, or the region's for AWS and GCP. Required for azure-openai, your resource's, and openai-compatible, such as a Service's vllm.models.svc.cluster.local
		// +ui:label=Host
		// +ui:placeholder=vllm.models.svc.cluster.local
		host?: =~"^[A-Za-z0-9]([-.A-Za-z0-9]*[A-Za-z0-9])?$"
		// +usage=Port to send to. Default: 443 over TLS, 80 otherwise
		// +ui:label=Port
		port?: int & >=1 & <=65535
		if provider == "openai-compatible" {
			// +usage=Call the server over TLS, checking its certificate against the system's CAs. Default: plain HTTP, as for a Service in the cluster
			// +ui:label=TLS
			tls: *false | bool
		}
		if provider =~ "^(aws|gcp)-" {
			// +usage=Region the models run in, such as us-east-1 on AWS or us-central1 on GCP
			// +ui:label=Region
			// +ui:placeholder=us-east-1
			region?: string
		}
		if provider =~ "^gcp-" {
			// +usage=GCP project the models run in
			// +ui:label=Project
			project?: string
		}
		if provider == "azure-openai" {
			// +usage=Azure OpenAI API version. Default: 2025-01-01-preview
			// +ui:advanced
			// +ui:label=API Version
			// +ui:placeholder=2025-01-01-preview
			apiVersion?: string
			// +usage=Sign in as a Microsoft Entra ID application with a client secret, the secret in credentialsSecret under client-secret, rather than with an API key
			// +ui:advanced
			// +ui:label=Azure Identity
			azureIdentity?: {
				// +usage=The application's client ID
				// +ui:label=Client ID
				clientID: string
				// +usage=The tenant it belongs to
				// +ui:label=Tenant ID
				tenantID: string
			}
		}

		// +usage=Secret in the component's namespace holding the provider's credentials, made by hand or as an agent-router-credentials Config: apiKey for an API key; credentials, an AWS credentials file, for AWS; service_account.json for GCP; client-secret for Azure with azureIdentity. Leave it out on AWS for the Envoy proxies' own identity (IRSA or EKS Pod Identity), and for an openai-compatible server that takes no key
		// +ui:label=Credentials Secret
		// +ui:type=SecretSelect
		credentialsSecret?: string
	}
}
