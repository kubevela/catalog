import "vela/test"

_res: {
	definition: "../crates/dapr/v1alpha1/definitions/resiliency"
	context: {name: "shop-resiliency", namespace: "shop"}
}

_policies: {
	timeouts: [{name: "fast", duration: "3s"}]
	retries: [
		{name: "steady", policy: "constant", duration: "2s", maxRetries: 5},
		{name: "backoff", policy: "exponential", maxInterval: "30s", maxRetries: -1, httpStatusCodes: "429,500-599"},
	]
	circuitBreakers: [{name: "simple", trip: "consecutiveFailures > 5", timeout: "30s"}]
}

"policies by name, and the apps, actors and components each applies to": test.#ComponentRender & _res & {
	parameter: _policies & {
		apps: [{appId: "payments", timeout: "fast", retry: "steady", circuitBreaker: "simple"}]
		actors: [{actorType: "Cart", retry: "backoff", circuitBreaker: "simple"}]
		components: [{name: "orders-state", outbound: {retry: "backoff"}, inbound: {timeout: "fast"}}]
	}
	expect: output: {
		apiVersion: "dapr.io/v1alpha1"
		kind:       "Resiliency"
		metadata: name: "shop-resiliency"
		spec: {
			policies: {
				timeouts: {fast: "3s"} @exact()
				retries: {
					steady: {policy: "constant", duration: "2s", maxRetries: 5} @exact()
					backoff: {policy: "exponential", maxInterval: "30s", maxRetries: -1, matching: {httpStatusCodes: "429,500-599"} @exact()} @exact()
				}
				circuitBreakers: {
					simple: {maxRequests: 1, timeout: "30s", trip: "consecutiveFailures > 5"} @exact()
				}
			}
			targets: {
				apps: {
					payments: {timeout: "fast", retry: "steady", circuitBreaker: "simple"} @exact()
				}
				actors: {
					Cart: {retry: "backoff", circuitBreaker: "simple", circuitBreakerScope: "both"} @exact()
				}
				components: "orders-state": {outbound: {retry: "backoff"} @exact(), inbound: {timeout: "fast"} @exact()}
			}
		}
	}
}

"refuses a target naming a policy that isn't there": test.#ComponentRender & _res & {
	parameter: _policies & {apps: [{appId: "payments", retry: "patient"}]}
	expect: error: =~"app payments names retry patient, which isn't among the policies"
}

"refuses two policies of a kind with one name": test.#ComponentRender & _res & {
	parameter: {timeouts: [{name: "fast", duration: "3s"}, {name: "fast", duration: "1s"}], apps: [{appId: "a", timeout: "fast"}]}
	expect: error: =~"timeouts has fast twice"
}

"refuses a Resiliency with no target": test.#ComponentRender & _res & {
	parameter: _policies
	expect: error: =~"name at least one target"
}

"refuses a constant retry's maxInterval": test.#ComponentRender & _res & {
	parameter: {retries: [{name: "r", policy: "constant", maxInterval: "10s"}], apps: [{appId: "a", retry: "r"}]}
	expect: error: =~"maxInterval"
}

"refuses a duration that isn't one": test.#ComponentRender & _res & {
	parameter: {timeouts: [{name: "t", duration: "soon"}], apps: [{appId: "a", timeout: "t"}]}
	expect: error: =~"soon"
}

"healthy once it exists, counting its policies and targets": test.#ComponentStatus & _res & {
	parameter: _policies & {apps: [{appId: "payments", timeout: "fast"}], components: [{name: "orders-state", outbound: retry: "steady"}]}
	expect: {
		healthy: true
		message: "1 timeouts, 2 retries, 1 circuit breakers, for 2 targets. Sidecars read it when they start"
		details: {apps: "payments", components: "orders-state"}
	}
}
