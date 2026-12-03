import (
	"encoding/json"
)

"model-router": {
	type:        "component"
	description: "A model name that clients ask for, behind which the gateway picks the real model for each request: by rules such as cost tier, by failover order, by a traffic split, or by asking a decision service. Chooses between model components on the same gateway."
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
				_asked: *context.name | string
				if context.output.spec.match != _|_ {
					_asked: context.output.spec.match.model
				}
				if accepted && problem == "" {
					message: "Clients ask gateway \(_gw) for model \(_asked); the gateway picks the real model"
				}
				if accepted && problem != "" {
					message: "The router is not working: \(problem)"
				}
				if !accepted {
					message: "Gateway \(_gw) has not accepted the router. Check that the gateway exists, has models set to true, and allows this namespace"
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
			if _shared {
				match: model: "\(context.namespace)/\(context.name)"
			}
			virtualModel: {
				if parameter.tiers != _|_ {
					conditional: targets: [
						for t in parameter.tiers {
							modelRef: name: t.model
							if t.when != _|_ {
								when: t.when
							}
							if t.as != _|_ {
								model: t.as
							}
						},
					]
				}
				if parameter.failover != _|_ {
					failover: targets: [
						for t in parameter.failover {
							modelRef: name: t.model
							priority: t.priority
							if t.as != _|_ {
								model: t.as
							}
						},
					]
				}
				if parameter.split != _|_ {
					weighted: targets: [
						for t in parameter.split {
							modelRef: name: t.model
							weight: t.weight
							if t.as != _|_ {
								model: t.as
							}
						},
					]
				}
				if parameter.decisionService != _|_ {
					callout: {
						if parameter.decisionService.url != _|_ {
							url: parameter.decisionService.url
						}
						if parameter.decisionService.service != _|_ {
							backendRef: {
								name: parameter.decisionService.service.name
								port: parameter.decisionService.service.port
								if parameter.decisionService.service.namespace != _|_ {
									namespace: parameter.decisionService.service.namespace
								}
							}
						}
						body:           parameter.decisionService.body
						transformation: parameter.decisionService.set
						if parameter.decisionService.headers != _|_ || parameter.decisionService.path != _|_ {
							headers: {
								if parameter.decisionService.headers != _|_ {
									parameter.decisionService.headers
								}
								if parameter.decisionService.path != _|_ {
									":path": json.Marshal(parameter.decisionService.path)
								}
							}
						}
						if parameter.decisionService.fallback != _|_ {
							fallback: {
								modelRef: name: parameter.decisionService.fallback.model
								if parameter.decisionService.fallback.as != _|_ {
									model: parameter.decisionService.fallback.as
								}
							}
						}
						if parameter.decisionService.rememberFor != _|_ {
							cache: {
								key: parameter.decisionService.rememberBy
								ttl: parameter.decisionService.rememberFor
							}
						}
					}
				}
			}
		}
	}

	// On someone else's gateway a router's name starts with its own namespace,
	// so one team cannot answer to another team's model name.
	_gatewayNamespace: *context.namespace | string
	if parameter.gateway.namespace != _|_ {
		_gatewayNamespace: parameter.gateway.namespace
	}
	_shared: _gatewayNamespace != context.namespace
	// Exactly one way to pick.
	_ways: [if parameter.tiers != _|_ {1}, if parameter.failover != _|_ {1}, if parameter.split != _|_ {1}, if parameter.decisionService != _|_ {1}]
	_errorSetExactlyOneOfTiersFailoverSplitAndDecisionService: true
	_errorSetExactlyOneOfTiersFailoverSplitAndDecisionService: len(_ways) == 1

	_decisionTargets: [if parameter.decisionService != _|_ if parameter.decisionService.url != _|_ {1}, if parameter.decisionService != _|_ if parameter.decisionService.service != _|_ {1}]
	_errorDecisionServiceNeedsExactlyOneOfUrlAndService: true
	_errorDecisionServiceNeedsExactlyOneOfUrlAndService: parameter.decisionService == _|_ || len(_decisionTargets) == 1
	_rememberBy: [if parameter.decisionService != _|_ for k in parameter.decisionService.rememberBy {k}]
	_remembers: [if parameter.decisionService != _|_ if parameter.decisionService.rememberFor != _|_ {1}]
	_errorRememberForNeedsRememberBy: true
	_errorRememberForNeedsRememberBy: len(_remembers) == 0 || len(_rememberBy) > 0
	// Every tier but the last needs a when; a tier without one catches everything after it.
	_tierCount: len([if parameter.tiers != _|_ for t in parameter.tiers {1}])
	_openTiersBeforeLast: [if parameter.tiers != _|_ for i, t in parameter.tiers if t.when == _|_ && i < _tierCount-1 {i}]
	_errorOnlyTheLastTierMayLeaveOutWhen: true
	_errorOnlyTheLastTierMayLeaveOutWhen: len(_openTiersBeforeLast) == 0

	parameter: {
		// +usage=The gateway that serves this model. Its models setting must be true
		gateway: {
			// +usage=Name of the Gateway
			name: string
			// +usage=Namespace of the Gateway, when it is not the application's own
			namespace?: string
		}
		// +usage=Pick by rules, such as cost tiers. Rules are tried in order and the first whose when matches wins; the last rule needs no when and is the default. Set exactly one of tiers, failover, split and decisionService
		tiers?: [...{
			// +usage=CEL expression that selects this rule, such as request.headers["x-tier"] == "premium" or default(llmRequest.max_tokens, 1024) <= 1024
			when?: string
			// +usage=Name of the model component to use
			model: string
			// +usage=Model name to request from it, when that model matches many names
			as?: string
		}]
		// +usage=Pick by order of preference: the lowest priority that is healthy is used, and the next one takes over when it fails
		failover?: [...{
			// +usage=Name of the model component to use
			model: string
			// +usage=Order of preference, lowest first. Models with the same priority share traffic
			priority: *0 | int
			// +usage=Model name to request from it, when that model matches many names
			as?: string
		}]
		// +usage=Share traffic between models by weight, for trying a new model on part of the traffic
		split?: [...{
			// +usage=Name of the model component to use
			model: string
			// +usage=Share of traffic relative to the other weights
			weight: *1 | int
			// +usage=Model name to request from it, when that model matches many names
			as?: string
		}]
		// +usage=Ask a service which model to use for each request, such as a router that scores how hard the prompt is. The service answers with JSON
		decisionService?: {
			// +usage=URL of the service. Set this or service
			url?: string
			// +usage=A Service in the cluster to ask. Set this or url
			service?: {
				// +usage=Name of the Service
				name: string
				// +usage=Namespace of the Service, when it is not the application's own
				namespace?: string
				// +usage=Port of the Service
				port: int
			}
			// +usage=Path to call on service
			path?: string
			// +usage=CEL expression for the body sent to the service. The conversation's messages when not set
			body: *"{\"messages\": llmRequest.messages}" | string
			// +usage=Request fields to set from the service's answer, as CEL expressions over callout.body. model is required and must name a model on the gateway. The answer's model field is used when not set
			set: *{model: "callout.body.model"} | {model: string, [string]: string}
			// +usage=Extra headers to send to the service, as CEL expressions
			headers?: [string]: string
			// +usage=The model to use when the service fails or names an unknown model. Such requests are refused when not set
			fallback?: {
				// +usage=Name of the model component to use
				model: string
				// +usage=Model name to request from it, when that model matches many names
				as?: string
			}
			// +usage=Reuse the service's answer for this long, such as 10m, for requests with the same rememberBy values. Every request asks the service when not set
			rememberFor?: string
			// +usage=CEL expressions whose values identify requests that share an answer, such as request.headers["x-session-id"]. Used with rememberFor
			rememberBy: *[] | [...string]
		}
	}
}
