// +if parameter.version =~ "^[^0-9]*1([^0-9]|$)"
// +if-label=Crossplane 1
// +if-text=version >= 1.0.0, < 2.0.0
"crossplane-v1-xrd": {
	type:        "component"
	description: "A Crossplane CompositeResourceDefinition (Crossplane 1): a new composite API and its schema."
	annotations: "definition.oam.dev/crate-full-name": "crossplane-v1-xrd"
	labels: {
		"definition.oam.dev/crate":             "crossplane"
		"definition.oam.dev/crate-api-version": "v1"
		"definition.oam.dev/name":              "xrd"
	}
	attributes: {
		crate:      "crossplane"
		apiVersion: "v1"
		workload: type: "autodetects.core.oam.dev"
		status: {
			healthPolicy: #"""
				_conditions: *context.output.status.conditions | []
				_wanted: [ "Established", if context.output.spec.claimNames != _|_ {"Offered"}]
				isHealth: len([for w in _wanted for c in _conditions if c.type == w && c.status == "True" {c}]) == len(_wanted)
				"""#
			customStatus: #"""
				_conditions: *context.output.status.conditions | []
				_wanted: [ "Established", if context.output.spec.claimNames != _|_ {"Offered"}]
				_down: [for w in _wanted for c in _conditions if c.type == w && c.status != "True" {c}]
				message: [
					for c in _down if c.message != _|_ if c.message != "" {"\(c.type): \(c.message)"},
					for c in _down if c.reason != _|_ {"\(c.type): \(c.reason)"},
					if len([for w in _wanted for c in _conditions if c.type == w && c.status == "True" {c}]) == len(_wanted) {"Established"},
					"Waiting for Crossplane",
				][0]
				"""#
			details: #"""
				$referenceable: [for v in context.output.spec.versions if v.referenceable {v.name}]
				if len($referenceable) == 1 {apiVersion: "\(context.output.spec.group)/\($referenceable[0])"}
				kind: context.output.spec.names.kind
				if context.output.spec.claimNames != _|_ {claimKind: context.output.spec.claimNames.kind}
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "apiextensions.crossplane.io/v1"
		kind:       "CompositeResourceDefinition"
		// Crossplane requires <plural>.<group>.
		metadata: name: "\(parameter.names.plural).\(parameter.group)"
		spec: {
			group: parameter.group
			names: parameter.names
			if parameter.claimNames != _|_ {claimNames: parameter.claimNames}
			versions: [for v in parameter.versions {
				name:          v.name
				served:        v.served
				referenceable: v.referenceable
				schema: openAPIV3Schema: v.schema
			}]
			if parameter.defaultComposition != _|_ {defaultCompositionRef: name: parameter.defaultComposition}
		}
	}

	errs: [
		if len([for v in parameter.versions if v.referenceable {v}]) != 1 {"exactly one version must be referenceable"},
		if parameter.scope != "LegacyCluster" {"scope \(parameter.scope) needs Crossplane 2: Crossplane 1 has only LegacyCluster, cluster-scoped composites with an optional namespaced claim"},
	]

	parameter: {
		// +usage=Always LegacyCluster on Crossplane 1: cluster-scoped composites, with an optional namespaced claim. Crossplane 1 has no scope field, so nothing is written; set it before moving to Crossplane 2, which requires it
		// +ui:label=Scope
		scope: *"LegacyCluster" | string
		// +usage=API group of the composite, e.g. platform.example.com
		// +ui:label=Group
		group: string
		// +usage=Kind and plural of the composite
		// +ui:label=Names
		names: {
			// +ui:label=Kind
			kind: string
			// +ui:label=Plural
			plural: string
		}
		// +usage=Claim kind and plural, for a namespaced claim of the cluster-scoped composite
		// +ui:label=Claim Names
		claimNames?: {
			// +ui:label=Kind
			kind: string
			// +ui:label=Plural
			plural: string
		}
		// +usage=Versions of the API; exactly one is referenceable, the one Compositions are written against
		// +ui:label=Versions
		versions: [...{
			// +ui:label=Name
			name: string
			// +ui:label=Served
			served: *true | bool
			// +ui:label=Referenceable
			referenceable: *true | bool
			// +usage=OpenAPI v3 schema of the composite
			// +ui:label=Schema
			schema: {...}
		}] & [_, ...]
		// +usage=Composition used when a composite names none
		// +ui:label=Default Composition
		defaultComposition?: string
	}
}
