// A kagent ModelConfig (api.kagent.dev/v1alpha3, checked against the kagent 1.1.0 CRD):
// one model on one provider. An Agent or Harness in another namespace can use it only
// when allowedNamespaces admits that namespace.
"kagent-model": {
	type:        "component"
	description: "A kagent ModelConfig: one model on one provider, its API key read from a Secret."
	labels: "definition.oam.dev/provides": "ai-model"
	attributes: {
		workload: type: "autodetects.core.oam.dev"
		// Healthy once kagent accepted the spec and found the Secret it names.
		status: {
			healthPolicy: #"""
				_conditions: *context.output.status.conditions | []
				_a: *[for c in _conditions if c.type == "Accepted" {c.status}][0] | "Unknown"
				_b: *[for c in _conditions if c.type == "ResolvedRefs" {c.status}][0] | "Unknown"
				_why: *[for c in _conditions if c.status != "True" && c.message != _|_ {c.message}][0] | ""
				_observed: *context.output.status.observedGeneration | -1
				_generation: *context.output.metadata.generation | 0
				isHealth: _a == "True" && _b == "True" && _observed == _generation
				"""#
			customStatus: #"""
				_conditions: *context.output.status.conditions | []
				_a: *[for c in _conditions if c.type == "Accepted" {c.status}][0] | "Unknown"
				_b: *[for c in _conditions if c.type == "ResolvedRefs" {c.status}][0] | "Unknown"
				_why: *[for c in _conditions if c.status != "True" && c.message != _|_ {c.message}][0] | ""
				_observed: *context.output.status.observedGeneration | -1
				_generation: *context.output.metadata.generation | 0
				if _why == "" {message: "Accepted=\(_a) ResolvedRefs=\(_b)"}
				if _why != "" {message: "Accepted=\(_a) ResolvedRefs=\(_b) \(_why)"}
				"""#
		}
	}
}

template: {
	// The settings key of each provider in the ModelConfig spec.
	_settingsKey: {
		OpenAI:            "openAI"
		Anthropic:         "anthropic"
		AzureOpenAI:       "azureOpenAI"
		Ollama:            "ollama"
		Gemini:            "gemini"
		GeminiVertexAI:    "geminiVertexAI"
		AnthropicVertexAI: "anthropicVertexAI"
		Bedrock:           "bedrock"
		SAPAICore:         "sapAICore"
		Foundry:           "foundry"
		Mistral:           "mistral"
	}

	_fail:  {}
	// The CRD counts a field that is set, whatever its value, so tokenPassthrough: false counts too.
	_auths: [for f in ["apiKey", "actorJwt", "tokenPassthrough"] if parameter[f] != _|_ {f}]
	_checks: [
		for p, k in _settingsKey if p != parameter.provider && parameter[k] != _|_ {_fail["\(k) settings need provider \(p)"]},
		if len(_auths) > 1 {_fail["apiKey, actorJwt and tokenPassthrough are alternatives; set one"]},
		if parameter.apiKey != _|_ if parameter.apiKey.key == _|_ if parameter.provider != "Bedrock" && parameter.provider != "SAPAICore" {_fail["apiKey needs a key for provider \(parameter.provider); only Bedrock and SAPAICore read the whole Secret"]},
		if parameter.openAI != _|_ if parameter.openAI.maxTokens != _|_ && parameter.openAI.maxCompletionTokens != _|_ {_fail["openAI takes at most one of maxTokens and maxCompletionTokens"]},
		if *parameter.tokenPassthrough | false if parameter.provider =~ "^(Gemini|GeminiVertexAI|AnthropicVertexAI)$" {_fail["tokenPassthrough is not supported by provider \(parameter.provider)"]},
		if parameter.allowedNamespaces != _|_ if (parameter.allowedNamespaces.from == "Selector") != (parameter.allowedNamespaces.selector != _|_) {_fail["allowedNamespaces takes a selector exactly when from is Selector"]},
		if parameter.allowedNamespaces != _|_ if parameter.allowedNamespaces.selector != _|_ if parameter.allowedNamespaces.selector.matchExpressions != _|_ for e in parameter.allowedNamespaces.selector.matchExpressions if e.operator =~ "^(In|NotIn)$" && len(*e.values | []) == 0 {_fail["selector operator \(e.operator) needs values"]},
		if parameter.allowedNamespaces != _|_ if parameter.allowedNamespaces.selector != _|_ if parameter.allowedNamespaces.selector.matchExpressions != _|_ for e in parameter.allowedNamespaces.selector.matchExpressions if e.operator =~ "^(Exists|DoesNotExist)$" && len(*e.values | []) > 0 {_fail["selector operator \(e.operator) takes no values"]},
	]

	output: {
		apiVersion: "api.kagent.dev/v1alpha3"
		kind:       "ModelConfig"
		metadata: {
			name: context.name
			if len(_checks) > 0 {annotations: _checks[0]}
		}
		spec: {
			provider: parameter.provider
			model:    parameter.model
			stream:   parameter.stream
			if parameter.apiKey != _|_ {
				apiKeySecret: parameter.apiKey.secret
				if parameter.apiKey.key != _|_ {apiKeySecretKey: parameter.apiKey.key}
			}
			if parameter.tokenPassthrough != _|_ {tokenPassthrough: parameter.tokenPassthrough}
			if parameter.actorJwt != _|_ {actorJwt: parameter.actorJwt}
			if parameter.defaultHeaders != _|_ {defaultHeaders: parameter.defaultHeaders}
			if parameter.tls != _|_ {tls: parameter.tls}
			if parameter.allowedNamespaces != _|_ {allowedNamespaces: parameter.allowedNamespaces}
			for p, k in _settingsKey if p == parameter.provider && parameter[k] != _|_ {
				"\(k)": parameter[k]
			}
		}
	}

	// The Kubernetes label selector the CRD's allowedNamespaces.selector takes.
	#LabelSelector: close({
		matchLabels?: [string]: string
		matchExpressions?: [...close({
			key:      string & !=""
			operator: "In" | "NotIn" | "Exists" | "DoesNotExist"
			// +usage=Required for In and NotIn; left out for Exists and DoesNotExist.
			values?: [...string]
		})]
	})

	parameter: close({
		// +usage=Model provider, as the ModelConfig CRD names it.
		provider: *"OpenAI" | "Anthropic" | "AzureOpenAI" | "Ollama" | "Gemini" | "GeminiVertexAI" | "AnthropicVertexAI" | "Bedrock" | "SAPAICore" | "Foundry" | "Mistral"
		// +usage=Model ID at the provider, for example gpt-5-mini or us.anthropic.claude-opus-5-5.
		model: string & !=""
		// +usage=Stream responses from the model.
		stream: *true | bool
		// +usage=Secret in this namespace and the key in it that holds the API key. Only Bedrock and SAPAICore can leave out key; the ModelConfig CRD requires it for every other provider. With the claude harness on Bedrock, leave it out: the harness reads AWS_BEARER_TOKEN_BEDROCK from the whole Secret and refuses a key name.
		apiKey?: close({
			secret: string & !=""
			key?:   string & !=""
		})
		// +usage=Forward the caller's token to the model instead of a key. Not for Gemini, GeminiVertexAI or AnthropicVertexAI.
		tokenPassthrough?: bool
		// +usage=Send a kagent-issued JWT for the acting user instead of a key.
		actorJwt?: close({
			audiences:          [...(string & !="")] & [_, ...]
			expirationSeconds?: int & >0
		})
		// +usage=Extra HTTP headers sent with every model request. Not for credentials: use apiKey.
		defaultHeaders?: [string]: string
		tls?: close({
			// +usage=Skip TLS verification of the model endpoint. For tests only.
			disableVerify: bool
		})
		// +usage=Namespaces whose Agents and Harnesses may use this model: Same (default), All, or Selector with a selector.
		allowedNamespaces?: close({
			from:      "All" | "Same" | "Selector"
			selector?: #LabelSelector
		})
		// +usage=OpenAI settings. Only with provider OpenAI.
		openAI?: close({
			apiFormat?:           "chatCompletions" | "responses"
			baseUrl?:             string
			organization?:        string
			reasoningEffort?:     "none" | "minimal" | "low" | "medium" | "high" | "xhigh"
			maxTokens?:           int
			maxCompletionTokens?: int
			temperature?:         string
			topP?:                string
			frequencyPenalty?:    string
			presencePenalty?:     string
			n?:                   int
			seed?:                int
			timeout?:             int
		})
		// +usage=Anthropic settings. Only with provider Anthropic.
		anthropic?: close({
			baseUrl?:       string
			maxTokens?:     int
			promptCaching?: bool
			cacheTTL?:      "5m" | "1h"
			temperature?:   string
			topK?:          int
			topP?:          string
		})
		// +usage=Azure OpenAI settings. Only with provider AzureOpenAI.
		azureOpenAI?: close({
			azureEndpoint:    string & !=""
			apiFormat?:       "chatCompletions" | "responses"
			apiVersion?:      string
			azureDeployment?: string
			azureAdToken?:    string
			maxTokens?:       int
			temperature?:     string
			topP?:            string
		})
		// +usage=Bedrock settings. Only with provider Bedrock.
		bedrock?: close({
			region:                        string & !=""
			promptCaching?:                bool
			cacheTTL?:                     "5m" | "1h"
			connectTimeout?:               int
			readTimeout?:                  int
			additionalModelRequestFields?: {...}
			guardrail?: close({
				identifier: string & !=""
				version:    string & !=""
				trace?:     "disabled" | "enabled" | "enabled_full"
			})
		})
		// +usage=Ollama settings. Only with provider Ollama.
		ollama?: close({
			host?: string
			options?: [string]: string
		})
		// +usage=Settings for the other providers, passed through as the CRD defines them. Each only with its provider.
		gemini?:            {...}
		geminiVertexAI?:    {...}
		anthropicVertexAI?: {...}
		sapAICore?:         {...}
		foundry?:           {...}
		mistral?:           {...}
	})
}
