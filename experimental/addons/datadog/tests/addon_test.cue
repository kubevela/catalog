import "vela/test"

// The identity a crate install stamps on each of the datadog crate's v1alpha1 definitions.
_crate: {
	kind:  string
	_name: string
	metadata: {
		name: "datadog-v1alpha1-\(_name)"
		labels: {
			"definition.oam.dev/crate":             "datadog"
			"definition.oam.dev/crate-api-version": "v1alpha1"
			"definition.oam.dev/name":              _name
		}
	}
}

"ships the crate, the credentials template and the 0.0.6 trait, and runs nothing": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "crate-datadog": properties: objects: [{
			kind: "Application"
			metadata: name: "crate-datadog"
			spec: components: [{
				name: "datadog-v1alpha1-defs"
				properties: {
					objects: [
						_crate & {kind: "SourceDefinition", _name: "catalog-entity"},
						_crate & {kind: "WorkflowStepDefinition", _name: "deployment"},
						_crate & {kind: "SourceDefinition", _name: "ip-ranges"},
						_crate & {kind: "WorkflowStepDefinition", _name: "monitor-gate"},
						_crate & {kind: "WorkflowStepDefinition", _name: "mute"},
						_crate & {kind: "TraitDefinition", _name: "service"},
						_crate & {kind: "WorkflowStepDefinition", _name: "slo-gate"},
						_crate & {kind: "WorkflowStepDefinition", _name: "synthetics"},
						_crate & {kind: "WorkflowStepDefinition", _name: "unmute"},
					] @contains()
				}
			}]
		}]
		components: {
			"crate-datadog": _
		} @exact()
		definitions: TraitDefinition: datadog: _
		configTemplates: "config-template-datadog-credentials": _
	}
}

// The credentials template renders here only as the ConfigTemplate the addon installs; what a Config writes is proven on a cluster.
"the credentials template is sensitive and project scoped": test.#AddonRender & {
	addon: ".."
	expect: configTemplates: "config-template-datadog-credentials": {
		metadata: {
			namespace: "vela-system"
			labels: "config.oam.dev/scope":          "project"
			annotations: "config.oam.dev/sensitive": "true"
		}
		data: schema: =~"required:\n- site\n- apiKey\n"
	}
}
