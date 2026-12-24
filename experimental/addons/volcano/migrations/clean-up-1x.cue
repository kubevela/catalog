import "vela/kube"

parameter: {}

// 1.0.0's objects the chart doesn't render, none holding state. Only while they are still 1.0.0's: the chart's own
// admission Job has the same name.
_objects: [
	{apiVersion: "batch/v1", kind: "Job", name: "volcano-admission-init", namespace: context.namespace},
	{apiVersion: "v1", kind: "Namespace", name: "volcano-monitoring"},
]

_key: {
	for o in _objects {
		(o.kind + " " + [if o.namespace != _|_ {o.namespace + "/"}, ""][0] + o.name): o
	}
}

_reads: {
	for k, o in _key {
		(k): kube.#Read & {$params: value: {
			apiVersion: o.apiVersion
			kind:       o.kind
			metadata: {
				name: o.name
				if o.namespace != _|_ {namespace: o.namespace}
			}
		}}
	}
}

objects: {
	for k, o in _key {
		let R = _reads[k]
		if R.$returns != _|_ if R.$returns.err == _|_ if R.$returns.value.metadata.labels != _|_ {
			let L = R.$returns.value.metadata.labels
			if L["app.oam.dev/name"] != _|_ if L["app.oam.dev/component"] != _|_ if L["app.oam.dev/name"] == "addon-volcano" if L["app.oam.dev/component"] == "volcano-resources" {
				(k): kube.#Delete & {$params: value: {
					apiVersion: o.apiVersion
					kind:       o.kind
					metadata: {
						name: o.name
						if o.namespace != _|_ {namespace: o.namespace}
					}
				}}
			}
		}
	}
}
