"sign-in": {
	type:        "trait"
	description: "Makes callers sign in: checks the token (JWT) from your OIDC identity provider on every request, for a whole gateway or one endpoint. Can also serve the MCP sign-in flow so MCP clients log users in by themselves."
	attributes: {
		podDisruptive: false
		appliesToWorkloads: ["*"]
		status: {
			healthPolicy: #"""
				attached: *false | bool
				if context.outputs["sign-in"].status != _|_ if context.outputs["sign-in"].status.ancestors != _|_ {
					for a in context.outputs["sign-in"].status.ancestors if a.conditions != _|_ {
						for c in a.conditions if c.type == "Attached" && c.status == "True" {
							attached: true
						}
					}
				}
				isHealth: attached
				"""#
			customStatus: #"""
				attached: *false | bool
				if context.outputs["sign-in"].status != _|_ if context.outputs["sign-in"].status.ancestors != _|_ {
					for a in context.outputs["sign-in"].status.ancestors if a.conditions != _|_ {
						for c in a.conditions if c.type == "Attached" && c.status == "True" {
							attached: true
						}
					}
				}
				_jwt: context.outputs["sign-in"].spec.traffic.jwtAuthentication
				if attached && _jwt.mode == "Strict" {
					message: "Callers must present a token from \(_jwt.providers[0].issuer)"
				}
				if attached && _jwt.mode == "Optional" {
					message: "Tokens from \(_jwt.providers[0].issuer) are checked when present; callers without one are let through"
				}
				if attached && _jwt.mode == "Permissive" {
					message: "Valid tokens from \(_jwt.providers[0].issuer) are read; nobody is refused"
				}
				if !attached {
					message: "Sign-in is not in force yet. Check that the gateway or route it names exists"
				}
				"""#
		}
	}
}

template: {
	// What the trait covers. gateway or route says so outright. Otherwise it is
	// the component the trait is on: the whole gateway on a gateway component,
	// and that component's own endpoint on anything else.
	_onGateway:   context.output.kind == "Gateway"
	_gatewayName: *context.name | string
	if parameter.gateway != _|_ {
		_gatewayName: parameter.gateway
	}
	_routeName: *context.name | string
	if parameter.route != _|_ {
		_routeName: parameter.route
	}
	_toGateway: parameter.gateway != _|_ || (parameter.route == _|_ && _onGateway)
	_named: [if parameter.gateway != _|_ {1}, if parameter.route != _|_ {1}]
	_errorSetOnlyOneOfGatewayAndRoute: true
	_errorSetOnlyOneOfGatewayAndRoute: len(_named) < 2
	_errorListenerGoesWithAGatewayNotARoute: true
	_errorListenerGoesWithAGatewayNotARoute: parameter.listener == _|_ || _toGateway

	outputs: "sign-in": {
		apiVersion: "agentgateway.dev/v1alpha1"
		kind:       "AgentgatewayPolicy"
		metadata: name: "\(context.name)-sign-in"
		spec: {
			targetRefs: [{
				group: "gateway.networking.k8s.io"
				if _toGateway {
					kind: "Gateway"
					name: _gatewayName
					if parameter.listener != _|_ {
						sectionName: parameter.listener
					}
				}
				if !_toGateway {
					kind: "HTTPRoute"
					name: _routeName
				}
			}]
			if _toGateway if parameter.enforce {
				// The gateway's policy wins over the same kind of policy on a route.
				strategy: inheritance: "Override"
			}
			traffic: jwtAuthentication: {
				mode: parameter.mode
				if parameter.keepToken {
					preserveToken: true
				}
				if parameter.mcp != _|_ {
					mcp: parameter.mcp
				}
				providers: [{
					issuer: parameter.issuer
					if parameter.audiences != _|_ {
						audiences: parameter.audiences
					}
					jwks: {
						if parameter.jwksUrl != _|_ {
							remote: url: parameter.jwksUrl
						}
						if parameter.jwks != _|_ {
							inline: parameter.jwks
						}
					}
				}]
			}
		}
	}

	// Exactly one way to get the signing keys.
	_keys: [if parameter.jwksUrl != _|_ {1}, if parameter.jwks != _|_ {1}]
	_errorSetExactlyOneOfJwksUrlAndJwks: true
	_errorSetExactlyOneOfJwksUrlAndJwks: len(_keys) == 1
	// An audience, or an explicit choice to accept any.
	_audiences: [if parameter.audiences != _|_ for a in parameter.audiences {a}]
	_errorSetAudiencesOrSetAnyAudienceToTrue: true
	_errorSetAudiencesOrSetAnyAudienceToTrue: len(_audiences) > 0 || parameter.anyAudience

	_errorTheMcpSignInFlowNeedsModeStrict: true
	_errorTheMcpSignInFlowNeedsModeStrict: parameter.mcp == _|_ || parameter.mode == "Strict"

	parameter: {
		// +usage=The issuer of the tokens, exactly as it appears in the token's iss claim. For OIDC this is the provider's issuer URL
		issuer: string
		// +usage=URL of the issuer's signing keys (JWKS). Find it as jwks_uri in the provider's /.well-known/openid-configuration. Set this or jwks
		jwksUrl?: string
		// +usage=The signing keys as a JSON Web Key Set, written inline. Use when the gateway cannot reach the issuer. Set this or jwksUrl
		jwks?: string
		// +usage=Audiences the token must be for (its aud claim). Required, unless anyAudience is true
		audiences?: [...string]
		// +usage=Accept tokens made for any application. Leave it false: otherwise a token your identity provider issued for some other application also gets in
		anyAudience: *false | bool
		// +usage=On a gateway, stop endpoints from replacing this with their own. Set it to false to make this only a default that an endpoint may override. Has no effect with route
		enforce: *true | bool
		// +usage=Strict refuses requests without a valid token. Optional lets requests without a token through but refuses bad tokens. Permissive never refuses and only reads the token when it is valid
		mode: *"Strict" | "Optional" | "Permissive"
		// +usage=Pass the caller's token on to the server behind the gateway. The gateway removes it when false
		keepToken: *false | bool
		// +usage=Serve the MCP sign-in flow (OAuth metadata) so MCP clients can log users in. Only for MCP endpoints
		mcp?: {
			// +usage=The identity provider behind the issuer
			provider: "Auth0" | "Authentik" | "Descope" | "Entra" | "Keycloak" | "Okta"
			// +usage=A client ID registered with the provider for MCP clients to use, when clients cannot register themselves
			clientId?: string
			// +usage=Fields for the resource metadata document MCP clients read, such as resource and scopesSupported
			resourceMetadata?: {...}
		}
		// +usage=Name of a Gateway to protect as a whole. Not needed on a gateway component, which is covered when neither gateway nor route is set
		gateway?: string
		// +usage=Name of one HTTPRoute to protect. Not needed on an endpoint component (mcp-route, mcp-backend, llm-backend), whose own route is covered when neither gateway nor route is set
		route?: string
		// +usage=Name of one listener of the gateway to cover, instead of all of them. The main listener is http, or https with tlsSecret; the SPIFFE listener is spiffe. On a gateway with a SPIFFE listener, set it to the main listener so that workloads with a certificate need no token or key
		listener?: string
	}
}
