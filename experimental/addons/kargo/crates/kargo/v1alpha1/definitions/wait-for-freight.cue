import (
	"vela/builtin"
	"vela/kube"
)

"wait-for-freight": {
	type:        "workflow-step"
	alias:       "Wait for Kargo Freight"
	description: "Waits until a Kargo Stage has Freight: the newest its Warehouse made, or one named, and by default until the Stage has verified it. Kargo promotes; this step only reads."
}

template: {
	_ns: *parameter.project | context.namespace

	stage: kube.#Read & {
		$params: value: {
			apiVersion: "kargo.akuity.io/v1alpha1"
			kind:       "Stage"
			metadata: {name: parameter.stage, namespace: _ns}
		}
	}

	_found: stage.$returns.err == _|_
	_s: *stage.$returns.value | {}
	// The Warehouse named, else the first the Stage takes Freight from.
	_wh: [if parameter.warehouse != _|_ {parameter.warehouse}, for r in *_s.spec.requestedFreight | [] {r.origin.name}, ""][0]

	// Read only once the Stage is.
	then: {
		if _found && parameter.freight != _|_ {
			// A Freight is named by its id, or by the alias Kargo labels it with.
			byAlias: kube.#List & {
				$params: {
					resource: {apiVersion: "kargo.akuity.io/v1alpha1", kind: "Freight"}
					filter: {namespace: _ns, matchingLabels: "kargo.akuity.io/alias": parameter.freight}
				}
			}
		}
		if _found && parameter.freight == _|_ {
			warehouse: kube.#Read & {
				$params: value: {
					apiVersion: "kargo.akuity.io/v1alpha1"
					kind:       "Warehouse"
					metadata: {name: _wh, namespace: _ns}
				}
			}
		}
	}

	_want: [
		if parameter.freight != _|_ for f in *then.byAlias.$returns.values.items | [] {f.metadata.name},
		if parameter.freight != _|_ {parameter.freight},
		*then.warehouse.$returns.value.status.lastFreightID | "",
	][0]
	_has: *_s.status.freightHistory[0].items["Warehouse/\(_wh)"].name | ""
	_verified: [for c in *_s.status.conditions | [] if c.type == "Verified" {c.status}, "Unknown"][0]

	_waiting: [
		if !_found {"Waiting for Stage \(parameter.stage) in \(_ns)"},
		if _want == "" {"Waiting for Warehouse \(_wh) to make Freight"},
		if _has != _want {"Waiting for Stage \(parameter.stage) to have Freight \(_want) from Warehouse \(_wh): it has \([if _has != "" {_has}, "none"][0])"},
		if parameter.verified && _verified != "True" {"Waiting for Stage \(parameter.stage) to verify Freight \(_want)"},
		"",
	][0]

	wait: builtin.#ConditionalWait & {
		$params: {
			continue: _waiting == ""
			if _waiting != "" {message: _waiting}
		}
	}

	parameter: {
		// +usage=The Stage to wait for
		// +ui:label=Stage
		stage: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=The Stage's Project. Default: the Project named for the Application's namespace
		// +ui:label=Project
		project?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=The Warehouse whose Freight to wait for, where the Stage takes Freight from more than one. Default: the first it takes Freight from
		// +ui:label=Warehouse
		warehouse?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=The Freight to wait for, by its id or its alias. Default: the newest the Warehouse made
		// +ui:label=Freight
		freight?: string & !=""
		// +usage=Wait until the Stage has also verified the Freight
		// +ui:label=Verified
		verified: *true | bool
	}
}
