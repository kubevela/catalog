import (
	"vela/builtin"
	"vela/kube"
)

"pause-autoscaling": {
	type:        "workflow-step"
	alias:       "Pause KEDA Autoscaling"
	description: "Pauses KEDA's autoscaling, or resumes it, for a maintenance window or a migration: one ScaledObject or ScaledJob by name, or every one this Application (or a label selector) picks. A paused ScaledObject holds its workload at the replicas it has."
}

template: {
	_ns: *parameter.namespace | context.namespace
	_res: {apiVersion: "keda.sh/v1alpha1", kind: parameter.kind}
	_labels: *parameter.selector | {"app.oam.dev/name": context.name}
	_value: [if parameter.resume {"false"}, "true"][0]
	_verb: [if parameter.resume {"resume"}, "pause"][0]
	_both: parameter.name != _|_ && parameter.selector != _|_

	if _both {
		both: builtin.#Fail & {
			$params: message: "Give name or selector, not both"
		}
	}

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
	_found: [if !_both for o in _read {o}]
	_read: [
		if parameter.name != _|_ if !_missing if read.one.$returns != _|_ {read.one.$returns.value},
		for o in *read.all.$returns.values.items | [] {o},
	]

	if _missing {
		missing: builtin.#Fail & {
			$params: message: "No \(parameter.kind) \(parameter.name) in \(_ns) to \(_verb)"
		}
	}

	patch: {
		for o in _found {
			(o.metadata.name): kube.#Patch & {
				$params: {
					cluster: parameter.cluster
					value: _res & {metadata: {name: o.metadata.name, namespace: _ns}}
					patch: {
						// The Application's dispatcher records what this applies as the object's last-applied
						// configuration, so metadata goes as read without the fields the server sets, which would
						// fail the Application's next deploy.
						// +patchStrategy=retainKeys
						metadata: {
							name:      o.metadata.name
							namespace: _ns
							if o.metadata.labels != _|_ {labels: o.metadata.labels}
							annotations: {
								for k, v in *o.metadata.annotations | {} if k != "app.oam.dev/last-applied-configuration" if k != "autoscaling.keda.sh/paused" {(k): v}
								"autoscaling.keda.sh/paused": _value
							}
						}
					}
				}
			}
		}
	}

	// Only once the list has returned: before then, nothing is found yet.
	_listed: *(read.all.$returns != _|_) | false
	if parameter.name == _|_ if _listed {
		if len(_found) == 0 {
			none: builtin.#Message & {
				$params: message: "No \(parameter.kind) in \(_ns) to \(_verb)"
			}
		}
	}

	parameter: {
		// +usage=ScaledObject pauses scaling a Deployment or StatefulSet, holding its replicas; ScaledJob stops starting Jobs, leaving those running to finish
		// +ui:label=Kind
		kind: *"ScaledObject" | "ScaledJob"
		// +usage=The one to pause. Leave empty for every one selector picks
		// +ui:label=Name
		name?: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
		// +usage=Labels picking which to pause, without a name. Default: every one this Application made
		// +ui:label=Selector
		// +ui:showWhen=name == null
		selector?: [string]: string
		// +usage=Their namespace. Default: the Application's
		// +ui:label=Namespace
		namespace?: string
		// +usage=The cluster they're on. Default: the hub
		// +ui:advanced
		// +ui:label=Cluster
		cluster: *"" | string
		// +usage=Resume rather than pause. This takes back a pause from this step; one from the autoscaler trait's pause stays until the trait changes
		// +ui:label=Resume
		resume: *false | bool
	}
}
