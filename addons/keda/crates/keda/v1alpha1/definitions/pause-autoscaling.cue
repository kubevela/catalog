import (
	"vela/builtin"
	"vela/kube"
)

"pause-autoscaling": {
	type:        "workflow-step"
	description: "Pauses KEDA's autoscaling, or resumes it, for a maintenance window or a migration: one ScaledObject or ScaledJob by name, or every one this Application (or a label selector) picks. A paused ScaledObject holds its workload at the replicas it has."
}

template: {
	_ns: *parameter.namespace | context.namespace
	_res: {apiVersion: "keda.sh/v1alpha1", kind: parameter.kind}
	_labels: *parameter.selector | {"app.oam.dev/name": context.name}
	_value: [if parameter.resume {"false"}, "true"][0]
	_verb: [if parameter.resume {"resume"}, "pause"][0]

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
		if parameter.name != _|_ if !_missing {parameter.name},
		for o in *read.all.$returns.values.items | [] {o.metadata.name},
	]

	if _missing {
		missing: builtin.#Fail & {
			$params: message: "No \(parameter.kind) \(parameter.name) in \(_ns) to \(_verb)"
		}
	}

	patch: {
		for n in _found {
			(n): kube.#Patch & {
				$params: {
					cluster: parameter.cluster
					value: _res & {metadata: {name: n, namespace: _ns}}
					patch: metadata: {
						// A resume replaces the pause in place; the object's other annotations stay.
						// +patchStrategy=retainKeys
						annotations: "autoscaling.keda.sh/paused": _value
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
