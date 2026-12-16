import (
	"strings"
)

"mcp-route": {
	type:        "trait"
	description: "Serves the component, which must be an MCP server with a Service, as an MCP endpoint on a gateway."
	attributes: {
		podDisruptive: false
		appliesToWorkloads: ["*"]
		status: {
			healthPolicy: #"""
				accepted: *false | bool
				if context.outputs.backend.status != _|_ if context.outputs.backend.status.conditions != _|_ {
					for c in context.outputs.backend.status.conditions if c.type == "Accepted" && c.status == "True" {
						accepted: true
					}
				}
				routed:  *false | bool
				problem: *"" | string
				backendProblem: *"" | string
				if context.outputs.backend.status != _|_ if context.outputs.backend.status.conditions != _|_ {
					for c in context.outputs.backend.status.conditions if c.type == "Accepted" && c.reason == "PartiallyValid" {
						backendProblem: c.message
					}
				}
				if context.outputs.route.status != _|_ if context.outputs.route.status.parents != _|_ {
					for p in context.outputs.route.status.parents if p.conditions != _|_ {
						for c in p.conditions if c.type == "Accepted" && c.status == "True" {
							routed: true
						}
						for c in p.conditions if c.type == "ResolvedRefs" && c.status == "False" {
							problem: c.message
						}
					}
				}
				isHealth: accepted && routed && problem == "" && backendProblem == ""
				"""#
			customStatus: #"""
				accepted: *false | bool
				if context.outputs.backend.status != _|_ if context.outputs.backend.status.conditions != _|_ {
					for c in context.outputs.backend.status.conditions if c.type == "Accepted" && c.status == "True" {
						accepted: true
					}
				}
				routed:  *false | bool
				problem: *"" | string
				backendProblem: *"" | string
				if context.outputs.backend.status != _|_ if context.outputs.backend.status.conditions != _|_ {
					for c in context.outputs.backend.status.conditions if c.type == "Accepted" && c.reason == "PartiallyValid" {
						backendProblem: c.message
					}
				}
				if context.outputs.route.status != _|_ if context.outputs.route.status.parents != _|_ {
					for p in context.outputs.route.status.parents if p.conditions != _|_ {
						for c in p.conditions if c.type == "Accepted" && c.status == "True" {
							routed: true
						}
						for c in p.conditions if c.type == "ResolvedRefs" && c.status == "False" {
							problem: c.message
						}
					}
				}
				if routed && accepted && problem == "" && backendProblem == "" {
					message: "Served at \(context.outputs.route.spec.rules[0].matches[0].path.value) on gateway \(parameter.gateway.name)"
				}
				if routed && accepted && backendProblem != "" {
					message: "The endpoint is not working: \(backendProblem)"
				}
				if routed && accepted && backendProblem == "" && problem != "" {
					message: "The endpoint is not working: \(problem)"
				}
				if routed && !accepted {
					message: "The agentgateway controller has not accepted the backend. Run kubectl describe agentgatewaybackend \(context.name) to see why"
				}
				if !routed {
					message: "Gateway \(parameter.gateway.name) has not accepted the route. Check that the gateway exists and allows routes from this namespace"
				}
				"""#
		}
	}
}

template: {
	outputs: backend: {
		apiVersion: "agentgateway.dev/v1alpha1"
		kind:       "AgentgatewayBackend"
		metadata: name: context.name
		spec: mcp: targets: [{
			name: context.name
			static: {
				backendRef: name: parameter.service
				port:     parameter.port
				protocol: parameter.protocol
				if parameter.serverPath != _|_ {
					path: parameter.serverPath
				}
			}
		}]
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
				matches: [
					{path: {type: "PathPrefix", value: parameter.path}},
					if parameter.signInFlow {
						{path: {type: "PathPrefix", value: "/.well-known/oauth-protected-resource\(parameter.path)"}}
					},
					if parameter.signInFlow {
						{path: {type: "PathPrefix", value: "/.well-known/oauth-authorization-server\(parameter.path)"}}
					},
				]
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
	_ownPrefix: "/mcp/\(context.namespace)/"
	_gatewayNamespace: *context.namespace | string
	if parameter.gateway.namespace != _|_ {
		_gatewayNamespace: parameter.gateway.namespace
	}
	_shared: _gatewayNamespace != context.namespace
	_errorOnASharedGatewayPathMustStartWithMcpAndYourNamespace: true
	_errorOnASharedGatewayPathMustStartWithMcpAndYourNamespace: !_shared || strings.HasPrefix(parameter.path, _ownPrefix)

	// This trait goes on the component that runs your MCP server. A gateway or an
	// endpoint component already makes its own route, with the same name.
	_errorMcpRouteGoesOnTheComponentThatRunsYourServer: true
	_errorMcpRouteGoesOnTheComponentThatRunsYourServer: context.output.kind != "AgentgatewayBackend" && context.output.kind != "Gateway" && context.output.kind != "AgentgatewayModel"

	parameter: {
		// +usage=The gateway that serves this endpoint
		gateway: {
			// +usage=Name of the Gateway
			name: string
			// +usage=Namespace of the Gateway, when it is not the application's own
			namespace?: string
		}
		// +usage=URL path the endpoint is served on. /mcp/<the application's namespace>/<the component's name> when not set, so teams on one gateway do not collide. On a gateway in another namespace the path must start with /mcp/<the application's namespace>/
		path: *"/mcp/\(context.namespace)/\(context.name)" | string
		// +usage=Also serve the paths MCP clients read to log users in. Set it to true when a sign-in trait with mcp protects this endpoint
		signInFlow: *false | bool
		// +usage=Port of the component's Service that serves MCP
		port: int
		// +usage=How the gateway talks to the component
		protocol: *"StreamableHTTP" | "SSE"
		// +usage=Name of the component's Service. The component's own name when not set
		service: *context.name | string
		// +usage=URL path of the MCP endpoint on the component, when it is not the protocol's usual one
		serverPath?: string
	}
}
