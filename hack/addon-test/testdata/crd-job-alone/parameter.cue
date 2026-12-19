parameter: {
	// +usage=Release whose CRDs the Job applies
	// +ui:label=Version
	version: *"2.0.0" | string
	// +usage=Download the manifests by URL, rather than in the script
	// +ui:label=By URL
	byURL: *false | bool
	// +usage=Run the script that does the work
	// +ui:label=Script
	script: *true | bool
	// +usage=Field manager the CRDs Job applies as, if not the shared default
	// +ui:label=Field Manager
	fieldManager?: string
	// +usage=Name the Job's objects start with, if not gadget
	// +ui:label=Prefix
	prefix?: string
	// +usage=Apply no CRDs
	// +ui:label=None
	none: *false | bool
}
