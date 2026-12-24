import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

"sync-secret": {
	type:        "workflow-step"
	alias:       "Sync External Secrets"
	description: "Has External Secrets sync an ExternalSecret now rather than at its next refresh, and waits until it has: one by name, or every one this Application (or a label selector) picks. For rotating a secret in the store, then rolling out what reads it."
}

template: {
	_ns: *parameter.namespace | context.namespace
	_res: {apiVersion: "external-secrets.io/v1", kind: "ExternalSecret"}
	_labels: *parameter.selector | {"app.oam.dev/name": context.name}
	// A run's request: its session, then the resource version ESO had synced before it. ESO's synced version changes
	// whenever it syncs after the request, since the request changes what it hashes.
	_run: context.stepSessionID

	read: {
		if parameter.name != _|_ {
			one: kube.#Read & {
				$params: {
					cluster: parameter.cluster
					value: _res & {metadata: {name: parameter.name, namespace: _ns}}
				}
			}
		}
		if parameter.name == _|_ {
			all: kube.#List & {
				$params: {
					cluster:  parameter.cluster
					resource: _res
					filter: {namespace: _ns, matchingLabels: _labels}
				}
			}
		}
	}

	_missing: *(read.one.$returns.err != _|_) | false
	_found: [
		if parameter.name != _|_ if !_missing {read.one.$returns.value},
		// No default: the steps below wait for the list rather than run on an empty one.
		if parameter.name == _|_ for o in read.all.$returns.values.items {o},
	]
	_state: [for o in _found {
		let Req = strings.SplitN(*o.metadata.annotations["force-sync"] | "", " ", 2)
		let Synced = *o.status.syncedResourceVersion | ""
		let Ready = [for c in *o.status.conditions | [] if c.type == "Ready" {c}]
		object: o
		name:   o.metadata.name
		mine:   len(Req) == 2 && Req[0] == _run
		since: [if mine {Req[1]}, Synced][0]
		// CreatedOnce, and Periodic with no interval, never sync again once synced.
		_policy: [if o.spec.refreshPolicy != _|_ {o.spec.refreshPolicy}, "Periodic"][0]
		_every: [if o.spec.refreshInterval != _|_ {o.spec.refreshInterval}, "1h"][0]
		stuck: [if _policy == "CreatedOnce" {"CreatedOnce"}, if _policy == "Periodic" && (_every == "0s" || _every == "0") {"never, its refreshInterval being 0"}, ""][0]
		done: mine && Synced != since && len([for c in Ready if c.status == "True" {c}]) > 0
		why: [for c in Ready if c.status != "True" if c.message != _|_ {": \(c.message)"}, ""][0]
	}]
	_stuck: [for s in _state if s.stuck != "" {s}]

	if _missing {
		missing: builtin.#Fail & {
			$params: message: "No ExternalSecret \(parameter.name) in \(_ns) to sync"
		}
	}
	if len(_stuck) > 0 {
		stuck: builtin.#Fail & {
			$params: message: "ExternalSecret \(_stuck[0].name) refreshes \(_stuck[0].stuck), so ESO never syncs it again: recreate it, or change its refresh to OnChange or Periodic"
		}
	}

	request: {
		for s in _state if !s.mine if s.stuck == "" {
			(s.name): kube.#Patch & {
				$params: {
					cluster: parameter.cluster
					value: _res & {metadata: {name: s.name, namespace: _ns}}
					patch: {
						// The Application's dispatcher records what this applies as the object's last-applied
						// configuration, so metadata goes as read without the fields the server sets, which would
						// fail the Application's next deploy. An earlier run's request is replaced.
						// +patchStrategy=retainKeys
						metadata: {
							name:      s.name
							namespace: _ns
							if s.object.metadata.labels != _|_ {labels: s.object.metadata.labels}
							annotations: {
								for k, v in *s.object.metadata.annotations | {} if k != "app.oam.dev/last-applied-configuration" if k != "force-sync" {(k): v}
								"force-sync": "\(_run) \(s.since)"
							}
						}
					}
				}
			}
		}
	}

	_waiting: [
		if len(_stuck) == 0 for s in _state if !s.done {"Waiting for External Secrets to sync \(strings.Join([for w in _state if !w.done {"\(w.name)\(w.why)"}], ", "))"},
		"",
	][0]
	wait: builtin.#ConditionalWait & {
		$params: {
			continue: _waiting == ""
			if _waiting != "" {message: _waiting}
		}
	}

	if parameter.name == _|_ if len(_found) == 0 {
		none: builtin.#Message & {
			$params: message: "No ExternalSecret in \(_ns) to sync"
		}
	}

	parameter: {
		// +usage=The ExternalSecret to sync, one this Application deployed. Leave it out for every one selector picks
		// +ui:label=Name
		name?: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
		// +usage=Labels picking which of this Application's ExternalSecrets to sync, without a name. Default: every one it made
		// +ui:label=Selector
		selector?: [string]: string
		// +usage=Their namespace. Default: the Application's
		// +ui:label=Namespace
		namespace?: string
		// +usage=The cluster they're on. Default: the hub
		// +ui:advanced
		// +ui:label=Cluster
		// +ui:type=ClusterSelect
		cluster: *"" | string
	}
}
