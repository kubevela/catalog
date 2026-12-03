import (
	"strings"
)

"mcp-backend": {
	type:        "component"
	description: "One MCP endpoint on a gateway that fronts one or more MCP servers, so clients find all their tools in one place."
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
				routed:  *false | bool
				problem: *"" | string
				backendProblem: *"" | string
				if context.output.status != _|_ if context.output.status.conditions != _|_ {
					for c in context.output.status.conditions if c.type == "Accepted" && c.reason == "PartiallyValid" {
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
				if context.output.status != _|_ if context.output.status.conditions != _|_ {
					for c in context.output.status.conditions if c.type == "Accepted" && c.status == "True" {
						accepted: true
					}
				}
				routed:  *false | bool
				problem: *"" | string
				backendProblem: *"" | string
				if context.output.status != _|_ if context.output.status.conditions != _|_ {
					for c in context.output.status.conditions if c.type == "Accepted" && c.reason == "PartiallyValid" {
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
	output: {
		apiVersion: "agentgateway.dev/v1alpha1"
		kind:       "AgentgatewayBackend"
		metadata: name: context.name
		spec: mcp: targets: [for s in parameter.servers {
			name: s.name
			static: {
				if s.service != _|_ {
					backendRef: name: s.service
				}
				if s.host != _|_ {
					host: s.host
				}
				port:     s.port
				protocol: s.protocol
				if s.serverPath != _|_ {
					path: s.serverPath
				}
				if s.tls || s.authSecret != _|_ {
					policies: {
						if s.tls {
							tls: {}
						}
						if s.authSecret != _|_ {
							auth: secretRef: name: s.authSecret
						}
					}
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

	_errorSetAtLeastOneServer: true
	_errorSetAtLeastOneServer: len(parameter.servers) > 0
	_badServers: [for s in parameter.servers if (s.service != _|_) == (s.host != _|_) {s.name}]
	_errorEachServerNeedsExactlyOneOfServiceAndHost: true
	_errorEachServerNeedsExactlyOneOfServiceAndHost: len(_badServers) == 0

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
		// +usage=The MCP servers behind the endpoint. With more than one, each tool's name is prefixed with its server's name
		servers: [...{
			// +usage=Name of the server, unique in this backend
			name: string
			// +usage=Name of a Service in the application's namespace that serves MCP. Set this or host
			service?: string
			// +usage=Host name or IP address of the MCP server. Set this or service
			host?: string
			// +usage=Port of the MCP server
			port: int
			// +usage=How the gateway talks to the server
			protocol: *"StreamableHTTP" | "SSE"
			// +usage=URL path of the MCP endpoint on the server, when it is not the protocol's usual one
			serverPath?: string
			// +usage=Talk to the server over HTTPS, checking its certificate against the public certificate authorities. Set it for servers outside the cluster on port 443
			tls: *false | bool
			// +usage=Name of a Secret in the application's namespace whose Authorization key holds the credential the server asks for. The gateway adds it to every request
			authSecret?: string
		}]
	}
}
