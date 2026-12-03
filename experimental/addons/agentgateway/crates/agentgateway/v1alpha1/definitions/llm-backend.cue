import (
	"strings"
)

"llm-backend": {
	type:        "component"
	description: "An LLM provider served on a gateway. Clients call the gateway with the OpenAI API and the gateway adds the provider's API key."
	attributes: {
		workload: type: "autodetects.core.oam.dev"
		status: {
			healthPolicy: #"""
				accepted: *false | bool
				if context.output.status != _|_ if context.output.status.conditions != _|_ {
					for c in context.output.status.conditions if c.type == "Accepted" && c.status == "True" {
						accepted: true
					}
				}
				routed: *false | bool
				if context.outputs.route.status != _|_ if context.outputs.route.status.parents != _|_ {
					for p in context.outputs.route.status.parents if p.conditions != _|_ {
						for c in p.conditions if c.type == "Accepted" && c.status == "True" {
							routed: true
						}
					}
				}
				isHealth: accepted && routed
				"""#
			customStatus: #"""
				routed: *false | bool
				if context.outputs.route.status != _|_ if context.outputs.route.status.parents != _|_ {
					for p in context.outputs.route.status.parents if p.conditions != _|_ {
						for c in p.conditions if c.type == "Accepted" && c.status == "True" {
							routed: true
						}
					}
				}
				if routed {
					message: "\(parameter.provider) served at \(context.outputs.route.spec.rules[0].matches[0].path.value) on gateway \(parameter.gateway.name)"
				}
				if !routed {
					message: "Gateway \(parameter.gateway.name) has not accepted the route. Check that the gateway exists and allows routes from this namespace"
				}
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "agentgateway.dev/v1alpha1"
		kind:       "AgentgatewayBackend"
		metadata: name: context.name
		spec: {
			ai: provider: {
				"\(parameter.provider)": {
					if parameter.model != _|_ {
						model: parameter.model
					}
				}
				if parameter.host != _|_ {
					host: parameter.host
					path: parameter.apiPath
				}
				if parameter.port != _|_ {
					port: parameter.port
				}
			}
			if parameter.apiKeySecret != _|_ {
				policies: auth: secretRef: name: parameter.apiKeySecret
			}
		}
	}

	outputs: route: {
		apiVersion: "gateway.networking.k8s.io/v1"
		kind:       "HTTPRoute"
		metadata: name: context.name
		spec: {
			parentRefs: [{
				name: parameter.gateway.name
				if parameter.gateway.namespace != _|_ {
					namespace: parameter.gateway.namespace
				}
			}]
			rules: [{
				matches: [{path: {type: "PathPrefix", value: parameter.path}}]
				backendRefs: [{
					group: "agentgateway.dev"
					kind:  "AgentgatewayBackend"
					name:  context.name
				}]
			}]
		}
	}

	// On someone else's gateway an endpoint must stay under its own namespace's
	// path, so one team cannot take another team's traffic.
	_ownPrefix: "/llm/\(context.namespace)/"
	_gatewayNamespace: *context.namespace | string
	if parameter.gateway.namespace != _|_ {
		_gatewayNamespace: parameter.gateway.namespace
	}
	_shared: _gatewayNamespace != context.namespace
	_errorOnASharedGatewayPathMustStartWithLlmAndYourNamespace: true
	_errorOnASharedGatewayPathMustStartWithLlmAndYourNamespace: !_shared || strings.HasPrefix(parameter.path, _ownPrefix)

	parameter: {
		// +usage=The gateway that serves this provider
		gateway: {
			// +usage=Name of the Gateway
			name: string
			// +usage=Namespace of the Gateway, when it is not the application's own
			namespace?: string
		}
		// +usage=URL path the provider is served on. /llm/<the application's namespace>/<the component's name> when not set, so teams on one gateway do not collide. On a gateway in another namespace the path must start with /llm/<the application's namespace>/
		path: *"/llm/\(context.namespace)/\(context.name)" | string
		// +usage=The LLM provider
		provider: "openai" | "anthropic" | "gemini"
		// +usage=Model to use for every request, whatever the client asks for. The client chooses when not set
		model?: string
		// +usage=Name of a Secret in the application's namespace that holds the provider's API key under the key Authorization
		apiKeySecret?: string
		// +usage=Host to send requests to, for a self-hosted server that speaks the provider's API. The provider's public endpoint when not set
		host?: string
		// +usage=Port to send requests to, used with host
		port?: int
		// +usage=URL path of the chat API on host, used with host. The gateway sends every request there
		apiPath: *"/v1/chat/completions" | string
	}
}
