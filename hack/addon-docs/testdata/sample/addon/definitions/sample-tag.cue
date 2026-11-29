"sample-tag": {
	type:        "trait"
	description: "Adds a tag label to the component's workload."
	annotations: {
		"definition.oam.dev/alias":       "tag"
		"definition.oam.dev/example-url": "https://example.com/sample-tag.yaml"
	}
	labels: {
		"deprecated": "true"
		"ui-hidden":  "true"
	}
	attributes: appliesToWorkloads: ["*"]
}

template: {
	patch: metadata: labels: "sample.oam.dev/tag": parameter.tag
	parameter: {
		// +usage=Tag to add
		tag: string
	}
}
