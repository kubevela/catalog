import (
	"encoding/json"
)

"external-auth": {
	type:        "trait"
	description: "Asks an authorization service you run, such as Open Policy Agent, whether each request may go through. For a whole gateway or one endpoint. Use it when the decision needs your own policy engine rather than a rule in the gateway."
	attributes: {
		podDisruptive: false
		appliesToWorkloads: ["*"]
		status: {
			healthPolicy: #"""
				attached: *false | bool
				if context.outputs["external-auth"].status != _|_ if context.outputs["external-auth"].status.ancestors != _|_ {
					for a in context.outputs["external-auth"].status.ancestors if a.conditions != _|_ {
						for c in a.conditions if c.type == "Attached" && c.status == "True" {
							attached: true
						}
					}
				}
				isHealth: attached
				"""#
			customStatus: #"""
				attached: *false | bool
				if context.outputs["external-auth"].status != _|_ if context.outputs["external-auth"].status.ancestors != _|_ {
					for a in context.outputs["external-auth"].status.ancestors if a.conditions != _|_ {
						for c in a.conditions if c.type == "Attached" && c.status == "True" {
							attached: true
						}
					}
				}
				_ext: context.outputs["external-auth"].spec.traffic.extAuth
				if attached {
					message: "Every request is checked with \(_ext.backendRef.name):\(_ext.backendRef.port)"
				}
				if !attached {
					message: "The check is not in force yet. Check that the gateway or route it names exists"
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

	outputs: "external-auth": {
		apiVersion: "agentgateway.dev/v1alpha1"
		kind:       "AgentgatewayPolicy"
		metadata: name: "\(context.name)-external-auth"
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
			traffic: extAuth: {
				backendRef: {
					name: parameter.service.name
					port: parameter.service.port
					if parameter.service.namespace != _|_ {
						namespace: parameter.service.namespace
					}
				}
				if parameter.protocol == "grpc" {
					grpc: {}
				}
				if parameter.protocol == "http" {
					http: {
						if parameter.path != _|_ {
							path: json.Marshal(parameter.path)
						}
						if parameter.forwardHeaders != _|_ {
							allowedRequestHeaders: parameter.forwardHeaders
						}
						if parameter.returnHeaders != _|_ {
							allowedResponseHeaders: parameter.returnHeaders
						}
					}
				}
				if parameter.failOpen {
					failureMode: "FailOpen"
				}
				if !parameter.failOpen {
					failureMode: "FailClosed"
				}
				if parameter.sendBodyBytes != _|_ {
					forwardBody: maxSize: parameter.sendBodyBytes
				}
			}
		}
	}

	parameter: {
		// +usage=The Service that makes the decision
		service: {
			// +usage=Name of the Service
			name: string
			// +usage=Namespace of the Service, when it is not the application's own. That namespace must allow the reference with a ReferenceGrant
			namespace?: string
			// +usage=Port of the Service
			port: int
		}
		// +usage=How the service is called: grpc is the Envoy external authorization API, which OPA's Envoy plugin speaks; http sends a plain HTTP request and reads the status code
		protocol: *"grpc" | "http"
		// +usage=Path to call on the service, for http. The path of the original request when not set
		path?: string
		// +usage=Extra request headers to send to the service, for http. Only Authorization is sent when not set
		forwardHeaders?: [...string]
		// +usage=Headers from the service's answer to add to the request that goes on to the backend, for http
		returnHeaders?: [...string]
		// +usage=Send the request body to the service too, up to this many bytes. Larger requests are refused. The body is not sent when not set
		sendBodyBytes?: int
		// +usage=Let requests through when the service cannot be reached. They are refused when false
		failOpen: *false | bool
		// +usage=On a gateway, stop endpoints from replacing this with their own. Set it to false to make this only a default that an endpoint may override. Has no effect with route
		enforce: *true | bool
		// +usage=Name of a Gateway to protect as a whole. Not needed on a gateway component, which is covered when neither gateway nor route is set
		gateway?: string
		// +usage=Name of one HTTPRoute to protect. Not needed on an endpoint component (mcp-route, mcp-backend, llm-backend), whose own route is covered when neither gateway nor route is set
		route?: string
		// +usage=Name of one listener of the gateway to cover, instead of all of them. The main listener is http, or https with tlsSecret; the SPIFFE listener is spiffe. On a gateway with a SPIFFE listener, set it to the main listener so that workloads with a certificate need no token or key
		listener?: string
	}
}
