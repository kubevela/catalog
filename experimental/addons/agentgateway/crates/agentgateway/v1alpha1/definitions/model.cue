import (
	"encoding/json"
	"strings"
)

"model": {
	type:        "component"
	description: "One LLM model that clients can ask a gateway for by name, on the gateway's standard /v1 API. Also the building block that model-router chooses between."
	attributes: {
		workload: type: "autodetects.core.oam.dev"
		status: {
			healthPolicy: #"""
				accepted: *false | bool
				problem:  *"" | string
				if context.output.status != _|_ if context.output.status.parents != _|_ {
					for p in context.output.status.parents if p.conditions != _|_ {
						for c in p.conditions if c.type == "Accepted" && c.status == "True" {
							accepted: true
						}
						for c in p.conditions if c.type == "ResolvedRefs" && c.status == "False" {
							problem: c.message
						}
					}
				}
				isHealth: accepted && problem == ""
				"""#
			customStatus: #"""
				accepted: *false | bool
				problem:  *"" | string
				if context.output.status != _|_ if context.output.status.parents != _|_ {
					for p in context.output.status.parents if p.conditions != _|_ {
						for c in p.conditions if c.type == "Accepted" && c.status == "True" {
							accepted: true
						}
						for c in p.conditions if c.type == "ResolvedRefs" && c.status == "False" {
							problem: c.message
						}
					}
				}
				_gw: context.output.spec.parentRefs[0].name
				_hidden: *false | bool
				if context.output.spec.visibility != _|_ if context.output.spec.visibility == "Internal" {
					_hidden: true
				}
				_asked: *context.name | string
				if context.output.spec.match != _|_ {
					_asked: context.output.spec.match.model
				}
				if accepted && problem == "" && !_hidden {
					message: "Clients ask gateway \(_gw) for model \(_asked)"
				}
				if accepted && problem == "" && _hidden {
					message: "Hidden from clients; a model-router on gateway \(_gw) can choose it"
				}
				if accepted && problem != "" {
					message: "The model is not working: \(problem)"
				}
				if !accepted {
					message: "Gateway \(_gw) has not accepted the model. Check that the gateway exists, has models set to true, and allows this namespace"
				}
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "agentgateway.dev/v1alpha1"
		kind:       "AgentgatewayModel"
		metadata: name: context.name
		spec: {
			parentRefs: [{
				group: "gateway.networking.k8s.io"
				kind:  "Gateway"
				name:  parameter.gateway.name
				if parameter.gateway.namespace != _|_ {
					namespace: parameter.gateway.namespace
				}
			}]
			provider: parameter.provider
			if parameter.requestName != _|_ {
				match: model: parameter.requestName
			}
			if parameter.requestName == _|_ && _shared {
				match: model: "\(context.namespace)/\(context.name)"
			}
			if parameter.baseURL != _|_ {
				baseURL: parameter.baseURL
			}
			if parameter.internal {
				visibility: "Internal"
			}
			if parameter.apiKeySecret != _|_ || parameter.upstreamModel != _|_ || parameter.allowIf != _|_ {
				policies: {
					if parameter.apiKeySecret != _|_ {
						auth: secretRef: name: parameter.apiKeySecret
					}
					if parameter.upstreamModel != _|_ {
						transformations: [{field: "model", expression: json.Marshal(parameter.upstreamModel)}]
					}
					if parameter.allowIf != _|_ {
						authorization: policy: matchExpressions: parameter.allowIf
					}
				}
			}
		}
	}

	// On someone else's gateway a model's name starts with its own namespace,
	// so one team cannot answer to another team's model name.
	_ownPrefix: "\(context.namespace)/"
	_gatewayNamespace: *context.namespace | string
	if parameter.gateway.namespace != _|_ {
		_gatewayNamespace: parameter.gateway.namespace
	}
	_shared: _gatewayNamespace != context.namespace
	_errorOnASharedGatewayRequestNameMustStartWithYourNamespace: true
	_errorOnASharedGatewayRequestNameMustStartWithYourNamespace: !_shared || parameter.requestName == _|_ || strings.HasPrefix(parameter.requestName, _ownPrefix)

	_errorOllamaNeedsBaseURL: true
	_errorOllamaNeedsBaseURL: parameter.provider != "Ollama" || parameter.baseURL != _|_

	parameter: {
		// +usage=The gateway that serves this model. Its models setting must be true
		gateway: {
			// +usage=Name of the Gateway
			name: string
			// +usage=Namespace of the Gateway, when it is not the application's own
			namespace?: string
		}
		// +usage=The LLM provider that serves the model
		provider: "OpenAI" | "Anthropic" | "Gemini" | "Mistral" | "Groq" | "Cohere" | "Deepseek" | "Fireworks" | "TogetherAI" | "Openrouter" | "Perplexity" | "XAI" | "Ollama" | "Huggingface" | "Cerebras" | "Deepinfra" | "Baseten" | "Meta" | "Typesafe" | "Copilot"
		// +usage=The model name clients ask for. May end or start with * to match many names, such as gpt-*. The component's name when not set. On a gateway in another namespace it is <namespace>/<component name> when not set, and must start with <namespace>/ when set
		requestName?: string
		// +usage=The model name sent to the provider, whatever name the client asked for. The client's name is sent when not set
		upstreamModel?: string
		// +usage=Address of a server that speaks the provider's API, such as a self-hosted model, including the base path, for example http://vllm.models.svc.cluster.local:8000/v1. The provider's public address when not set
		baseURL?: string
		// +usage=Name of a Secret in the application's namespace that holds the provider's API key under the key Authorization
		apiKeySecret?: string
		// +usage=Hide the model from clients, so that only a model-router can choose it
		internal: *false | bool
		// +usage=CEL expressions that say who may use the model, such as "ml" in jwt.groups. Everyone may when not set
		allowIf?: [...string]
	}
}
