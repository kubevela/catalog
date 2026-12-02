"image-policy": {
	type:        "component"
	description: "Which tag of an ImageRepository's image is the newest, by semver range or by alphabetical or numerical order, for an ImageUpdateAutomation to write into Git."
	attributes: {
		workload: {
			definition: {
				apiVersion: "image.toolkit.fluxcd.io/v1"
				kind:       "ImagePolicy"
			}
			type: "imagepolicies.image.toolkit.fluxcd.io"
		}
		status: {
			healthPolicy: #"""
				_ready: [if context.output.status.conditions != _|_ for c in context.output.status.conditions if c.type == "Ready" {c}]
				isHealth: len([for c in _ready if c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				_conditions: [if context.output.status.conditions != _|_ for c in context.output.status.conditions {c}]
				_ready: [for c in _conditions if c.type == "Ready" {c}]
				_stalled: [for c in _conditions if c.type == "Stalled" if c.status == "True" {c}]
				message: [
					for c in _ready if c.status == "True" {"Ready"},
					for c in _stalled if c.message != _|_ if c.message != "" {"Stalled: \(c.message)"},
					for c in _stalled if c.reason != _|_ {"Stalled: \(c.reason)"},
					for c in _ready if c.message != _|_ if c.message != "" {c.message},
					for c in _ready if c.reason != _|_ {c.reason},
					"Waiting for Flux",
				][0]
				"""#
			details: #"""
				if context.output.status.latestRef.name != _|_ if context.output.status.latestRef.tag != _|_ {latest: "\(context.output.status.latestRef.name):\(context.output.status.latestRef.tag)"}
				if context.output.status.latestRef.digest != _|_ {digest: context.output.status.latestRef.digest}
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "image.toolkit.fluxcd.io/v1"
		kind:       "ImagePolicy"
		metadata: name: context.name
		spec: {
			imageRepositoryRef: {
				name: parameter.imageRepositoryRef.name
				if parameter.imageRepositoryRef.namespace != _|_ {namespace: parameter.imageRepositoryRef.namespace}
			}
			policy: [
				if parameter.semver != _|_ {{semver: range: parameter.semver}},
				if parameter.alphabetical != _|_ {{alphabetical: order: parameter.alphabetical}},
				if parameter.numerical != _|_ {{numerical: order: parameter.numerical}},
				{},
			][0]
			if parameter.filterTags != _|_ {
				filterTags: {
					pattern: parameter.filterTags.pattern
					if parameter.filterTags.extract != _|_ {extract: parameter.filterTags.extract}
				}
			}
			if parameter.digestReflectionPolicy != "Never" {digestReflectionPolicy: parameter.digestReflectionPolicy}

			// Flux takes an interval only when it checks the digest on every run.
			if parameter.digestReflectionPolicy == "Always" {interval: *parameter.interval | "10m"}
			if parameter.suspend {suspend: true}
		}
	}

	errs: [
		if len([if parameter.semver != _|_ {1}, if parameter.alphabetical != _|_ {1}, if parameter.numerical != _|_ {1}]) > 1 {"give one of semver, alphabetical or numerical"},
		if parameter.semver == _|_ && parameter.alphabetical == _|_ && parameter.numerical == _|_ {"give a semver range, or an alphabetical or numerical order"},
		if parameter.interval != _|_ && parameter.digestReflectionPolicy != "Always" {"interval is for digestReflectionPolicy Always: Flux checks digests on its own interval only then"},
	]

	parameter: {
		// +usage=The ImageRepository whose tags to choose from
		// +ui:label=Image Repository
		imageRepositoryRef: {
			// +usage=Name of the ImageRepository
			// +ui:label=Name
			name: string
			// +usage=Namespace of the ImageRepository, which must allow this one in its accessFrom. Default: the component's
			// +ui:label=Namespace
			namespace?: string
		}
		// +usage=Semver range the newest tag must fall in, such as ^6 or >=1.0.0
		// +ui:label=Semver
		// +ui:placeholder=^6
		semver?: string
		// +usage=Pick by tag in alphabetical order: asc takes the last, desc the first
		// +ui:label=Alphabetical
		alphabetical?: "asc" | "desc"
		// +usage=Pick by tag as a number, such as a build timestamp: asc takes the highest, desc the lowest
		// +ui:label=Numerical
		numerical?: "asc" | "desc"
		// +usage=Tags to consider, and the part of each to order by
		// +ui:label=Filter Tags
		filterTags?: {
			// +usage=Regular expression a tag must match, with named groups for extract
			// +ui:label=Pattern
			// +ui:placeholder=^main-[a-f0-9]+-(?P<ts>[0-9]+)
			pattern: string
			// +usage=What of the match to order by, such as $ts for the group named ts. Default: the whole tag
			// +ui:label=Extract
			extract?: string
		}
		// +usage=Whether to record the picked tag's digest: Never, IfNotPresent (once per tag) or Always (checked again on the interval)
		// +ui:advanced
		// +ui:label=Digest Reflection
		digestReflectionPolicy: *"Never" | "IfNotPresent" | "Always"
		// +usage=How often Flux checks the tag's digest, with digestReflectionPolicy Always, such as 10m. Default: 10m
		// +ui:advanced
		// +ui:label=Interval
		// +ui:placeholder=10m
		interval?: =~"^([0-9]+(\\.[0-9]+)?(h|m|s|ms))+$"
		// +usage=Stop choosing, keeping the tag last picked
		// +ui:advanced
		// +ui:label=Suspend
		suspend: *false | bool
	}
}
