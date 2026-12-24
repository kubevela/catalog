import "list"

resiliency: {
	type:        "component"
	alias:       "Dapr Resiliency"
	description: "A Dapr Resiliency: named timeouts, retries and circuit breakers, and the apps, actors and components each applies to, for calls the sidecars make on the apps' behalf."
	attributes: {
		workload: {
			definition: {
				apiVersion: "dapr.io/v1alpha1"
				kind:       "Resiliency"
			}
			type: "resiliencies.dapr.io"
		}
		status: {
			// A Resiliency carries no status: sidecars read it when they start.
			healthPolicy: "isHealth: context.output != _|_"
			customStatus: #"""
				_p: *context.output.spec.policies | {}
				_t: *context.output.spec.targets | {}
				_count: {
					for k in ["timeouts", "retries", "circuitBreakers"] {(k): len([for n, _ in *_p[k] | {} {n}])}
					targets: len([for g, m in _t for n, _ in m {n}])
				}
				message: "\(_count.timeouts) timeouts, \(_count.retries) retries, \(_count.circuitBreakers) circuit breakers, for \(_count.targets) targets. Sidecars read it when they start"
				"""#
			details: #"""
				import "strings"

				$t: *context.output.spec.targets | {}
				for g, m in $t {
					(g): strings.Join([for n, _ in m {n}], ",")
				}
				"""#
		}
	}
}

template: {
	_timeouts: [for t in *parameter.timeouts | [] {t.name}]
	_retries: [for r in *parameter.retries | [] {r.name}]
	_breakers: [for c in *parameter.circuitBreakers | [] {c.name}]

	// _uses renders what a target applies.
	_uses: {
		_u: {...}
		out: {
			if _u.timeout != _|_ {timeout: _u.timeout}
			if _u.retry != _|_ {retry: _u.retry}
			if _u.circuitBreaker != _|_ {circuitBreaker: _u.circuitBreaker}
		}
	}

	output: {
		apiVersion: "dapr.io/v1alpha1"
		kind:       "Resiliency"
		metadata: name: context.name
		spec: {
			policies: {
				if parameter.timeouts != _|_ {timeouts: {for t in parameter.timeouts {(t.name): t.duration}}}
				if parameter.retries != _|_ {
					retries: {for r in parameter.retries {
						(r.name): {
							policy: r.policy
							if r.duration != _|_ {duration: r.duration}
							if r.maxInterval != _|_ {maxInterval: r.maxInterval}
							maxRetries: r.maxRetries
							if r.httpStatusCodes != _|_ || r.grpcStatusCodes != _|_ {
								matching: {
									if r.httpStatusCodes != _|_ {httpStatusCodes: r.httpStatusCodes}
									if r.grpcStatusCodes != _|_ {gRPCStatusCodes: r.grpcStatusCodes}
								}
							}
						}
					}}
				}
				if parameter.circuitBreakers != _|_ {
					circuitBreakers: {for c in parameter.circuitBreakers {
						(c.name): {
							maxRequests: c.maxRequests
							if c.interval != _|_ {interval: c.interval}
							timeout: c.timeout
							trip:    c.trip
						}
					}}
				}
			}
			targets: {
				if parameter.apps != _|_ {apps: {for a in parameter.apps {(a.appId): (_uses & {_u: a}).out}}}
				if parameter.actors != _|_ {
					actors: {for a in parameter.actors {
						(a.actorType): {
							(_uses & {_u: a}).out
							if a.circuitBreaker != _|_ {circuitBreakerScope: a.circuitBreakerScope}
						}
					}}
				}
				if parameter.components != _|_ {
					components: {for c in parameter.components {
						(c.name): {
							if c.outbound != _|_ {outbound: (_uses & {_u: c.outbound}).out}
							if c.inbound != _|_ {inbound: (_uses & {_u: c.inbound}).out}
						}
					}}
				}
			}
		}
		if parameter.scopes != _|_ {scopes: parameter.scopes}
	}

	// Each policy a target names, and where.
	_used: list.FlattenN([
		for a in *parameter.apps | [] {[{u: a, at: "app \(a.appId)"}]},
		for a in *parameter.actors | [] {[{u: a, at: "actor \(a.actorType)"}]},
		for c in *parameter.components | [] {[
			if c.outbound != _|_ {{u: c.outbound, at: "component \(c.name) outbound"}},
			if c.inbound != _|_ {{u: c.inbound, at: "component \(c.name) inbound"}},
		]},
	], 1)
	_unknown: [for x in _used for k, names in {timeout: _timeouts, retry: _retries, circuitBreaker: _breakers} if x.u[k] != _|_ if !list.Contains(names, x.u[k]) {
		"\(x.at) names \(k) \(x.u[k]), which isn't among the policies"
	}]
	_dupes: [for k, names in {timeouts: _timeouts, retries: _retries, circuitBreakers: _breakers} for i, n in names if list.Contains(list.Slice(names, 0, i), n) {
		"\(k) has \(n) twice"
	}]

	errs: list.Concat([
		_dupes,
		_unknown,
		[if parameter.apps == _|_ && parameter.actors == _|_ && parameter.components == _|_ {
			"a Resiliency applies to apps, actors or components: name at least one target"
		}],
		[for r in *parameter.retries | [] if r.policy == "constant" if r.maxInterval != _|_ {
			"retry \(r.name) is constant: maxInterval is for exponential retries"
		}],
		[for r in *parameter.retries | [] if r.policy == "exponential" if r.duration != _|_ {
			"retry \(r.name) is exponential: duration is for constant retries"
		}],
	])

	#Duration: =~"^([0-9]+(\\.[0-9]+)?(ns|us|ms|s|m|h))+$"
	#Use: {
		// +usage=A timeout by name
		// +ui:label=Timeout
		timeout?: string
		// +usage=A retry by name
		// +ui:label=Retry
		retry?: string
		// +usage=A circuit breaker by name
		// +ui:label=Circuit Breaker
		circuitBreaker?: string
	}

	parameter: {
		// +usage=Named timeouts: how long a call may take
		// +ui:label=Timeouts
		// +ui:rowKey=name
		// +ui:itemLabel=name
		timeouts?: [...{
			// +usage=The timeout's name, for targets to apply
			// +ui:label=Name
			name: =~"^[a-zA-Z0-9]([-_a-zA-Z0-9]*[a-zA-Z0-9])?$"
			// +usage=How long, such as 5s
			// +ui:label=Duration
			// +ui:type=Duration
			duration: #Duration
		}]
		// +usage=Named retries: how a failed call is tried again
		// +ui:label=Retries
		// +ui:rowKey=name
		// +ui:itemLabel=name
		retries?: [...{
			// +usage=The retry's name, for targets to apply
			// +ui:label=Name
			name: =~"^[a-zA-Z0-9]([-_a-zA-Z0-9]*[a-zA-Z0-9])?$"
			// +usage=constant: the same wait between tries. exponential: a wait that grows each time, up to maxInterval
			// +ui:label=Policy
			// +ui:optionLabel=constant:Constant
			// +ui:optionLabel=exponential:Exponential
			policy: *"constant" | "exponential"
			if policy == "constant" {
				// +usage=The wait between tries. Default: Dapr's, 5s
				// +ui:label=Duration
				// +ui:type=Duration
				duration?: #Duration
			}
			if policy == "exponential" {
				// +usage=The longest wait between tries. Default: Dapr's, 60s
				// +ui:label=Max Interval
				// +ui:type=Duration
				maxInterval?: #Duration
			}

			// +usage=Most tries after the first; -1 for no limit
			// +ui:label=Max Retries
			maxRetries: *3 | int & >=-1
			// +usage=Retry only on these HTTP status codes, as a list and ranges such as 429,500-599. Default: every error
			// +ui:advanced
			// +ui:label=HTTP Status Codes
			// +ui:placeholder=429,500-599
			httpStatusCodes?: =~"^[0-9]{3}(-[0-9]{3})?(,[0-9]{3}(-[0-9]{3})?)*$"
			// +usage=Retry only on these gRPC status codes, such as 1-4,8-11,13,14. Default: every error
			// +ui:advanced
			// +ui:label=gRPC Status Codes
			// +ui:placeholder=1-4,8-11,13,14
			grpcStatusCodes?: =~"^[0-9]{1,2}(-[0-9]{1,2})?(,[0-9]{1,2}(-[0-9]{1,2})?)*$"
		}]
		// +usage=Named circuit breakers: stop calling a target that keeps failing, then try it again
		// +ui:label=Circuit Breakers
		// +ui:rowKey=name
		// +ui:itemLabel=name
		circuitBreakers?: [...{
			// +usage=The circuit breaker's name, for targets to apply
			// +ui:label=Name
			name: =~"^[a-zA-Z0-9]([-_a-zA-Z0-9]*[a-zA-Z0-9])?$"
			// +usage=When to open, a CEL expression on the counts, such as consecutiveFailures > 5
			// +ui:label=Trip
			// +ui:placeholder=consecutiveFailures > 5
			trip: string & !=""
			// +usage=How long it stays open before letting calls through to try again
			// +ui:label=Timeout
			// +ui:type=Duration
			timeout: *"60s" | #Duration
			// +usage=Calls let through while half open. Default: 1
			// +ui:advanced
			// +ui:label=Max Requests
			maxRequests: *1 | int & >=1
			// +usage=How often the counts clear while closed. Default: never
			// +ui:advanced
			// +ui:label=Interval
			// +ui:type=Duration
			interval?: #Duration
		}]
		// +usage=Apps whose invocations take the policies, by app id
		// +ui:label=Apps
		// +ui:rowKey=appId
		// +ui:itemLabel=appId
		apps?: [...{
			// +usage=The app id invoked
			// +ui:label=App ID
			appId: =~"^[a-zA-Z0-9]([-._a-zA-Z0-9]*[a-zA-Z0-9])?$"
			#Use
		}]
		// +usage=Actor types whose calls take the policies
		// +ui:advanced
		// +ui:label=Actors
		// +ui:rowKey=actorType
		// +ui:itemLabel=actorType
		actors?: [...{
			// +usage=The actor type
			// +ui:label=Actor Type
			actorType: string & !=""
			#Use

			// +usage=What a circuit breaker counts failures of: the actor type as a whole, each actor id, or both
			// +ui:label=Circuit Breaker Scope
			// +ui:optionLabel=id:Each Actor
			// +ui:optionLabel=type:The Actor Type
			// +ui:optionLabel=both:Both
			circuitBreakerScope: *"both" | "id" | "type"
		}]
		// +usage=Components whose calls take the policies, by the Component's name: outbound for calls from the app to the component, inbound for what it delivers to the app
		// +ui:label=Components
		// +ui:rowKey=name
		// +ui:itemLabel=name
		components?: [...{
			// +usage=The Component's name
			// +ui:label=Name
			name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
			// +usage=Calls from the app to the component
			// +ui:label=Outbound
			outbound?: #Use
			// +usage=Messages and events the component delivers to the app, for pub/sub and input bindings
			// +ui:label=Inbound
			inbound?: #Use
		}]
		// +usage=App ids whose sidecars take this Resiliency. Default: every app in the namespace
		// +ui:advanced
		// +ui:label=Scopes
		scopes?: [...=~"^[a-zA-Z0-9]([-._a-zA-Z0-9]*[a-zA-Z0-9])?$"]
	}
}
