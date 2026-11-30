import "vela/test"

_gw: {
	definition: "sign-in"
	context: name: "ai-gateway"
	workload: {
		apiVersion: "gateway.networking.k8s.io/v1"
		kind:       "Gateway"
		metadata: name: "ai-gateway"
	}
}

"tokens from one issuer are checked on the whole gateway, with keys fetched from a URL": test.#TraitRender & _gw & {
	parameter: {
		issuer:  "https://id.example.com/realms/acme"
		jwksUrl: "https://id.example.com/realms/acme/protocol/openid-connect/certs"
	}
	expect: outputs: "sign-in": {
		apiVersion: "agentgateway.dev/v1alpha1"
		kind:       "AgentgatewayPolicy"
		metadata: name: "ai-gateway-sign-in"
		spec: {
			targetRefs: [{group: "gateway.networking.k8s.io", kind: "Gateway", name: "ai-gateway"}]
			traffic: jwtAuthentication: {
				mode: "Strict"
				mcp?: _|_
				preserveToken?: _|_
				providers: [{
					issuer: "https://id.example.com/realms/acme"
					audiences?: _|_
					jwks: {
						remote: url: "https://id.example.com/realms/acme/protocol/openid-connect/certs"
						inline?: _|_
					}
				}]
			}
		}
	}
}

"every optional knob: inline keys, audiences, mode, token kept, MCP sign-in flow, one route": test.#TraitRender & _gw & {
	parameter: {
		issuer: "https://id.example.com"
		jwks:   "{\"keys\":[]}"
		audiences: ["mcp"]
		mode:      "Optional"
		keepToken: true
		mcp: {
			provider: "Keycloak"
			clientId: "mcp-client"
			resourceMetadata: resource: "https://gw.example.com/mcp/tools"
		}
		route: "tools"
	}
	expect: outputs: "sign-in": spec: {
		targetRefs: [{group: "gateway.networking.k8s.io", kind: "HTTPRoute", name: "tools"}]
		traffic: jwtAuthentication: {
			mode:          "Optional"
			preserveToken: true
			mcp: {
				provider: "Keycloak"
				clientId: "mcp-client"
				resourceMetadata: resource: "https://gw.example.com/mcp/tools"
			}
			providers: [{
				issuer: "https://id.example.com"
				audiences: ["mcp"]
				jwks: {
					inline: "{\"keys\":[]}"
					remote?: _|_
				}
			}]
		}
	}
}

"healthy once the gateway has attached the policy": test.#TraitStatus & _gw & {
	parameter: {
		issuer:  "https://id.example.com"
		jwksUrl: "https://id.example.com/certs"
	}
	observed: outputs: "sign-in": status: ancestors: [{
		ancestorRef: {group: "gateway.networking.k8s.io", kind: "Gateway", name: "ai-gateway"}
		controllerName: "agentgateway.dev/agentgateway"
		conditions: [{type: "Attached", status: "True", reason: "Attached", message: "", lastTransitionTime: "2026-11-30T00:00:00Z"}]
	}]
	expect: {
		healthy: true
		message: "Callers must present a token from https://id.example.com"
	}
}

"says so when tokens are optional": test.#TraitStatus & _gw & {
	parameter: {
		issuer:  "https://id.example.com"
		jwksUrl: "https://id.example.com/certs"
		mode:    "Optional"
	}
	observed: outputs: "sign-in": status: ancestors: [{
		ancestorRef: {group: "gateway.networking.k8s.io", kind: "Gateway", name: "ai-gateway"}
		controllerName: "agentgateway.dev/agentgateway"
		conditions: [{type: "Attached", status: "True", reason: "Attached", message: "", lastTransitionTime: "2026-11-30T00:00:00Z"}]
	}]
	expect: {
		healthy: true
		message: "Tokens from https://id.example.com are checked when present; callers without one are let through"
	}
}

"not healthy while the policy is attached to nothing": test.#TraitStatus & _gw & {
	parameter: {
		issuer:  "https://id.example.com"
		jwksUrl: "https://id.example.com/certs"
	}
	expect: {
		healthy: false
		message: =~"^Sign-in is not in force yet"
	}
}

"says so when nobody is refused": test.#TraitStatus & _gw & {
	parameter: {
		issuer:  "https://id.example.com"
		jwksUrl: "https://id.example.com/certs"
		mode:    "Permissive"
	}
	observed: outputs: "sign-in": status: ancestors: [{
		ancestorRef: {group: "gateway.networking.k8s.io", kind: "Gateway", name: "ai-gateway"}
		controllerName: "agentgateway.dev/agentgateway"
		conditions: [{type: "Attached", status: "True", reason: "Attached", message: "", lastTransitionTime: "2026-11-30T00:00:00Z"}]
	}]
	expect: {
		healthy: true
		message: "Valid tokens from https://id.example.com are read; nobody is refused"
	}
}
