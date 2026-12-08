"mcp-route": {
	type:        "component"
	description: "One MCP endpoint on a Gateway, gathering the tools of several MCP servers, filtered by name, with the servers' own API keys kept on the gateway and callers' OAuth tokens checked."
	attributes: {
		workload: {
			definition: {
				apiVersion: "aigateway.envoyproxy.io/v1beta1"
				kind:       "MCPRoute"
			}
			type: "mcproutes.aigateway.envoyproxy.io"
		}
		status: {
			healthPolicy: #"""
				_conditions: *context.output.status.conditions | []
				isHealth: len([for c in _conditions if c.type == "Accepted" && c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				_conditions: *context.output.status.conditions | []
				_n: len(parameter.servers)
				message: [
					for c in _conditions if c.type == "NotAccepted" {c.message},
					for c in _conditions if c.type == "Accepted" && c.status == "True" {"Accepted: \(_n) server\([if _n != 1 {"s"}, ""][0]) at \(context.output.spec.path) on Gateway \(parameter.gateway)"},
					"Waiting for Agent Router",
				][0]
				"""#
			details: #"""
				import "strings"

				gateway: parameter.gateway
				path:    context.output.spec.path
				servers: strings.Join([for s in parameter.servers {s.name}], ",")
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "aigateway.envoyproxy.io/v1beta1"
		kind:       "MCPRoute"
		metadata: name: context.name
		spec: {
			parentRefs: [{
				name:  parameter.gateway
				kind:  "Gateway"
				group: "gateway.networking.k8s.io"
				if parameter.gatewayNamespace != _|_ {namespace: parameter.gatewayNamespace}
				if parameter.listener != _|_ {sectionName: parameter.listener}
			}]
			if parameter.hostnames != _|_ {hostnames: parameter.hostnames}
			path: parameter.path
			backendRefs: [for s in parameter.servers {
				name: s.name
				if s.kind == "Backend" {
					group: "gateway.envoyproxy.io"
					kind:  "Backend"
				}
				if s.namespace != _|_ {namespace: s.namespace}
				port: s.port
				path: s.path
				if s.tools != _|_ {toolSelector: s.tools}

				// The key is read from the Secret by name: it never passes through the Application.
				if s.apiKeySecret != _|_ {
					securityPolicy: apiKey: {
						secretRef: name: s.apiKeySecret
						if s.apiKeyHeader != _|_ {header: s.apiKeyHeader}
					}
				}
			}]
			if parameter.auth != _|_ {
				securityPolicy: oauth: {
					issuer: parameter.auth.issuer
					if parameter.auth.audiences != _|_ {audiences: parameter.auth.audiences}
					if parameter.auth.jwksURI != _|_ {jwks: remoteJWKS: uri: parameter.auth.jwksURI}
					protectedResourceMetadata: {
						resource: parameter.auth.resource
						if parameter.auth.scopes != _|_ {scopesSupported: parameter.auth.scopes}
					}
				}
			}
		}
	}

	parameter: {
		// +usage=Gateway that serves the endpoint, such as an envoy-gateway/v1alpha1/gateway component's
		// +ui:label=Gateway
		// +ui:placeholder=ai
		gateway: string
		// +usage=Namespace of the Gateway. Default: the component's
		// +ui:label=Gateway Namespace
		gatewayNamespace?: string
		// +usage=Listener of the Gateway to attach to, by name. Default: every listener that allows it
		// +ui:advanced
		// +ui:label=Listener
		listener?: string
		// +usage=Host names the endpoint answers for, such as ai.example.com. Default: the listener's
		// +ui:advanced
		// +ui:label=Hostnames
		hostnames?: [...string]
		// +usage=Path the endpoint serves, over MCP's Streamable HTTP transport. Default: /mcp
		// +ui:label=Path
		path: *"/mcp" | =~"^/"
		// +usage=The MCP servers whose tools the endpoint offers
		// +ui:label=Servers
		// +ui:rowKey=name
		// +ui:itemLabel=name
		servers: [...{
			// +usage=The server's Service, or with kind Backend an Envoy Gateway Backend for one outside the cluster
			// +ui:label=Name
			name: =~"."
			// +usage=Service, in the cluster, or Backend, an Envoy Gateway Backend
			// +ui:advanced
			// +ui:label=Kind
			kind: *"Service" | "Backend"
			// +usage=Namespace of the Service or Backend. Default: the component's
			// +ui:advanced
			// +ui:label=Namespace
			namespace?: string
			// +usage=Port the server listens on
			// +ui:label=Port
			port: int & >=1 & <=65535
			// +usage=Path the server serves MCP on. Default: /mcp
			// +ui:label=Path
			path: *"/mcp" | =~"^/"
			// +usage=Which of the server's tools to offer, by name
			// +ui:advanced
			// +ui:label=Tools
			tools?: {
				// +usage=Offer only these tools
				// +ui:label=Include
				include?: [...string]
				// +usage=Offer every tool but these
				// +ui:label=Exclude
				exclude?: [...string]
			}
			// +usage=Secret in the component's namespace holding, under apiKey, the key the gateway sends this server
			// +ui:advanced
			// +ui:label=API Key Secret
			// +ui:type=SecretSelect
			apiKeySecret?: string
			// +usage=Header the gateway sends the key in. Default: Authorization, as a bearer token
			// +ui:advanced
			// +ui:label=API Key Header
			apiKeyHeader?: string
		}] & [_, ...]
		// +usage=Check each caller's OAuth access token, as MCP's authorization asks, against an issuer
		// +ui:advanced
		// +ui:label=OAuth
		auth?: {
			// +usage=The authorization server that issues the tokens
			// +ui:label=Issuer
			// +ui:placeholder=https://auth.example.com/realms/ai
			issuer: =~"^https://"
			// +usage=The endpoint's own identifier, which clients are told to ask tokens for, usually its URL
			// +ui:label=Resource
			// +ui:placeholder=https://ai.example.com/mcp
			resource: =~"^https?://"
			// +usage=Audiences a token must name. Default: any
			// +ui:label=Audiences
			audiences?: [...string]
			// +usage=Where the issuer's signing keys are. Default: found from the issuer's metadata
			// +ui:label=JWKS URI
			jwksURI?: =~"^https://"
			// +usage=Scopes the endpoint asks clients for
			// +ui:label=Scopes
			scopes?: [...string]
		}
	}
}
