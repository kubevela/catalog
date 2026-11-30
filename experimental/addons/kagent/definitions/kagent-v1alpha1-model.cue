"kagent-v1alpha1-model": {
	type:        "component"
	description: "A model for kagent agents: a ModelConfig naming the provider, the model and the Secret its API key is read from. Agents use the models in their own namespace."
	annotations: "definition.oam.dev/crate-full-name": "kagent-v1alpha1-model"
	labels: {
		"definition.oam.dev/crate":             "kagent"
		"definition.oam.dev/crate-api-version": "v1alpha1"
		"definition.oam.dev/name":              "model"
	}
	attributes: {
		crate:      "kagent"
		apiVersion: "v1alpha1"
		workload: type: "autodetects.core.oam.dev"
		status: {
			healthPolicy: #"""
				_accepted: [if context.output.status.conditions != _|_ for c in context.output.status.conditions if c.type == "Accepted" {c}]
				isHealth: len([for c in _accepted if c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				import (
					"regexp"
					"strings"
				)

				_accepted: [if context.output.status.conditions != _|_ for c in context.output.status.conditions if c.type == "Accepted" {c}]
				// kagent reports a list of errors as "2 errors occurred:", then a line per error; a status reads better on one line.
				_oneLine: {
					in:  string
					out: strings.TrimSpace(regexp.ReplaceAll("[[:cntrl:]]+[*] ", regexp.ReplaceAll("^[0-9]+ errors? occurred:[[:cntrl:]]+[*] ", in, ""), "; "))
				}
				message: [
					for c in _accepted if c.status == "True" {"Accepted: \(context.output.spec.provider) \(context.output.spec.model)"},
					for c in _accepted if c.message != _|_ if c.message != "" {(_oneLine & {in: c.message}).out},
					for c in _accepted if c.reason != _|_ {c.reason},
					"Waiting for kagent",
				][0]
				"""#
			details: #"""
				provider: context.output.spec.provider
				model:    context.output.spec.model
				if context.output.spec.apiKeySecret != _|_ {
					secret: [
						if context.output.spec.apiKeySecretKey != _|_ {"\(context.output.spec.apiKeySecret)/\(context.output.spec.apiKeySecretKey)"},
						context.output.spec.apiKeySecret,
					][0]
				}
				"""#
		}
	}
}

template: {
	// The CR's block for each provider, and the providers sharing parameter.vertexAI.
	_blocks: {
		OpenAI:            "openAI"
		Anthropic:         "anthropic"
		AzureOpenAI:       "azureOpenAI"
		Ollama:            "ollama"
		GeminiVertexAI:    "vertexAI"
		AnthropicVertexAI: "vertexAI"
		Bedrock:           "bedrock"
		SAPAICore:         "sapAICore"
		Foundry:           "foundry"
	}
	_owners: {
		openAI:      "provider OpenAI"
		anthropic:   "provider Anthropic"
		azureOpenAI: "provider AzureOpenAI"
		ollama:      "provider Ollama"
		vertexAI:    "providers GeminiVertexAI and AnthropicVertexAI"
		bedrock:     "provider Bedrock"
		sapAICore:   "provider SAPAICore"
		foundry:     "provider Foundry"
	}
	// Providers whose block has required fields.
	_needsBlock: ["AzureOpenAI", "GeminiVertexAI", "AnthropicVertexAI", "Bedrock", "SAPAICore", "Foundry"]
	// Providers that read a key from a Secret and nowhere else.
	_needsKey: ["OpenAI", "Anthropic", "AzureOpenAI", "Gemini"]
	_noPassthrough: ["Gemini", "GeminiVertexAI", "AnthropicVertexAI"]

	_p:     parameter.provider
	_key:   parameter.apiKeySecret
	_block: *_blocks[_p] | ""

	errs: [
		for b, owner in _owners if parameter[b] != _|_ if b != _block {
			"\(b) applies to \(owner), and this model's provider is \(_p)"
		},
		for x in _needsBlock if x == _p if parameter[_block] == _|_ {
			"provider \(_p) needs \(_block), with its settings"
		},
		for x in _needsKey if x == _p if _key == _|_ if !parameter.apiKeyPassthrough {
			"provider \(_p) needs apiKeySecret, the Secret holding its API key, or apiKeyPassthrough"
		},
		if _key != _|_ if _key.key == _|_ if _p != "Bedrock" && _p != "SAPAICore" {
			"apiKeySecret needs a key: the key in Secret \(_key.name) holding the API key"
		},
		if _key != _|_ && parameter.apiKeyPassthrough {
			"apiKeyPassthrough and apiKeySecret are two ways to give the key: choose one"
		},
		for x in _noPassthrough if x == _p if parameter.apiKeyPassthrough {
			"provider \(_p) takes no apiKeyPassthrough"
		},
	]

	// The CR takes these as strings.
	#Decimal: number | string & =~"^[0-9]+(\\.[0-9]+)?$"

	output: {
		apiVersion: "kagent.dev/v1alpha2"
		kind:       "ModelConfig"
		metadata: name: context.name
		spec: {
			provider: _p
			model:    parameter.model
			if _key != _|_ {
				apiKeySecret: _key.name
				if _key.key != _|_ {apiKeySecretKey: _key.key}
			}
			if parameter.apiKeyPassthrough {apiKeyPassthrough: true}
			if parameter.openAI != _|_ {
				openAI: {
					for k in ["baseUrl", "organization", "maxTokens", "reasoningEffort"] if parameter.openAI[k] != _|_ {(k): parameter.openAI[k]}
					if parameter.openAI.temperature != _|_ {temperature: "\(parameter.openAI.temperature)"}
				}
			}
			if parameter.anthropic != _|_ {
				anthropic: {
					for k in ["baseUrl", "maxTokens"] if parameter.anthropic[k] != _|_ {(k): parameter.anthropic[k]}
					if parameter.anthropic.temperature != _|_ {temperature: "\(parameter.anthropic.temperature)"}
				}
			}
			if parameter.azureOpenAI != _|_ {
				azureOpenAI: {
					azureEndpoint: parameter.azureOpenAI.endpoint
					apiVersion:    parameter.azureOpenAI.apiVersion
					if parameter.azureOpenAI.deployment != _|_ {azureDeployment: parameter.azureOpenAI.deployment}
				}
			}
			if parameter.ollama != _|_ {ollama: parameter.ollama}
			if parameter.vertexAI != _|_ {
				if _p == "GeminiVertexAI" {geminiVertexAI: parameter.vertexAI}
				if _p == "AnthropicVertexAI" {anthropicVertexAI: parameter.vertexAI}
			}
			if parameter.bedrock != _|_ {bedrock: parameter.bedrock}
			if parameter.sapAICore != _|_ {sapAICore: parameter.sapAICore}
			if parameter.foundry != _|_ {foundry: parameter.foundry}
			if parameter.tls != _|_ {tls: parameter.tls}
		}
	}

	parameter: {
		// +usage=Model provider. Ollama, Bedrock and the Vertex AI providers need no API key Secret: Ollama takes none, and the others can use the agent pod's cloud identity
		// +ui:label=Provider
		provider: "OpenAI" | "Anthropic" | "AzureOpenAI" | "Gemini" | "GeminiVertexAI" | "AnthropicVertexAI" | "Ollama" | "Bedrock" | "SAPAICore" | "Foundry"
		// +usage=Model name, as the provider knows it
		// +ui:label=Model
		// +ui:placeholder=gpt-4.1-mini
		model: string
		// +usage=Secret in this namespace holding the API key. Needed for OpenAI, Anthropic, AzureOpenAI and Gemini unless apiKeyPassthrough is set; Bedrock and SAPAICore read a Secret of credentials, named without a key
		// +ui:label=API Key Secret
		apiKeySecret?: {
			// +usage=Name of the Secret, in the Application's namespace
			// +ui:label=Name
			name: string
			// +usage=Key in the Secret holding the API key
			// +ui:label=Key
			// +ui:placeholder=OPENAI_API_KEY
			key?: string
		}
		// +usage=Send the caller's bearer token to the provider as the API key, instead of a key from a Secret
		// +ui:advanced
		// +ui:label=API Key Passthrough
		apiKeyPassthrough: *false | bool
		// +usage=OpenAI settings, with provider OpenAI or an OpenAI-compatible server
		// +ui:advanced
		// +ui:label=OpenAI
		openAI?: {
			// +usage=Base URL of an OpenAI-compatible API
			// +ui:label=Base URL
			// +ui:placeholder=https://api.openai.com/v1
			baseUrl?: string
			// +usage=OpenAI organization the requests are billed to
			// +ui:label=Organization
			organization?: string
			// +usage=Sampling temperature, such as 0.2
			// +ui:label=Temperature
			temperature?: #Decimal
			// +usage=Most tokens in a reply
			// +ui:label=Max Tokens
			maxTokens?: int & >=1
			// +usage=Reasoning effort, for reasoning models
			// +ui:label=Reasoning Effort
			reasoningEffort?: "none" | "minimal" | "low" | "medium" | "high" | "xhigh"
		}
		// +usage=Anthropic settings, with provider Anthropic
		// +ui:advanced
		// +ui:label=Anthropic
		anthropic?: {
			// +usage=Base URL of the Anthropic API, such as a gateway in front of it
			// +ui:label=Base URL
			baseUrl?: string
			// +usage=Most tokens in a reply
			// +ui:label=Max Tokens
			maxTokens?: int & >=1
			// +usage=Sampling temperature, such as 0.2
			// +ui:label=Temperature
			temperature?: #Decimal
		}
		// +usage=The Azure OpenAI resource, with provider AzureOpenAI. Authenticates with the key in apiKeySecret
		// +ui:label=Azure OpenAI
		azureOpenAI?: {
			// +usage=Endpoint of the Azure OpenAI resource
			// +ui:label=Endpoint
			// +ui:placeholder=https://example.openai.azure.com
			endpoint: string
			// +usage=Deployment of the model in the resource
			// +ui:label=Deployment
			deployment?: string
			// +usage=Azure OpenAI API version
			// +ui:label=API Version
			// +ui:placeholder=2024-10-21
			apiVersion: string
		}
		// +usage=Ollama settings, with provider Ollama
		// +ui:label=Ollama
		ollama?: {
			// +usage=Address of the Ollama server
			// +ui:label=Host
			// +ui:placeholder=http://ollama.ollama:11434
			host?: string
			// +usage=Ollama model options, such as num_ctx: 32768
			// +ui:label=Options
			options?: [string]: string
		}
		// +usage=The Google Cloud project and location, with provider GeminiVertexAI or AnthropicVertexAI
		// +ui:label=Vertex AI
		vertexAI?: {
			// +usage=Google Cloud project
			// +ui:label=Project ID
			projectID: string
			// +usage=Region, such as europe-west1
			// +ui:label=Location
			location: string
		}
		// +usage=Amazon Bedrock settings, with provider Bedrock. AWS credentials come from the agent pod's identity, or a Secret named in apiKeySecret
		// +ui:label=Bedrock
		bedrock?: {
			// +usage=AWS region, such as eu-west-1
			// +ui:label=Region
			region: string
		}
		// +usage=SAP AI Core settings, with provider SAPAICore. Its client ID and secret are read from the Secret named in apiKeySecret
		// +ui:advanced
		// +ui:label=SAP AI Core
		sapAICore?: {
			// +usage=Base URL of the AI API
			// +ui:label=Base URL
			baseUrl: string
			// +usage=Resource group. Default: default
			// +ui:label=Resource Group
			resourceGroup?: string
			// +usage=OAuth token URL
			// +ui:label=Auth URL
			authUrl?: string
		}
		// +usage=Microsoft Foundry settings, with provider Foundry
		// +ui:advanced
		// +ui:label=Foundry
		foundry?: {
			// +usage=Deployment of the model
			// +ui:label=Deployment
			deployment: string
			// +usage=Endpoint of the Foundry resource
			// +ui:label=Endpoint
			endpoint?: string
			// +usage=API version. Default: 2024-10-21
			// +ui:label=API Version
			apiVersion?: string
		}
		// +usage=TLS to the provider
		// +ui:advanced
		// +ui:label=TLS
		tls?: {
			// +usage=Skip verifying the provider's certificate, for a self-signed endpoint in development
			// +ui:label=Disable Verify
			disableVerify: *false | bool
		}
	}
}
