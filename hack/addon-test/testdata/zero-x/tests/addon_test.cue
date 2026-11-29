import "vela/test"

"takes 0.10.7, within one 0.x minor": test.#AddonRender & {
	addon: ".."
	parameter: version: "0.10.7"
	expect: components: zero: properties: chart: version: "0.10.7"
}

"takes ~0.10.0, within one 0.x minor": test.#AddonRender & {
	addon: ".."
	parameter: version: "~0.10.0"
	expect: components: zero: properties: chart: version: "~0.10.0"
}

"takes ~0.10.x, within one 0.x minor": test.#AddonRender & {
	addon: ".."
	parameter: version: "~0.10.x"
	expect: components: zero: properties: chart: version: "~0.10.x"
}

"takes ^0.10, within one 0.x minor": test.#AddonRender & {
	addon: ".."
	parameter: version: "^0.10"
	expect: components: zero: properties: chart: version: "^0.10"
}

"takes 0.10.x, within one 0.x minor": test.#AddonRender & {
	addon: ".."
	parameter: version: "0.10.x"
	expect: components: zero: properties: chart: version: "0.10.x"
}

"takes >=0.10.2 <0.11, within one 0.x minor": test.#AddonRender & {
	addon: ".."
	parameter: version: ">=0.10.2 <0.11"
	expect: components: zero: properties: chart: version: ">=0.10.2 <0.11"
}

"takes >= 0.10.2, < 0.11.0, within one 0.x minor": test.#AddonRender & {
	addon: ".."
	parameter: version: ">= 0.10.2, < 0.11.0"
	expect: components: zero: properties: chart: version: ">= 0.10.2, < 0.11.0"
}

"takes >=0.10.2 <=0.10.9, within one 0.x minor": test.#AddonRender & {
	addon: ".."
	parameter: version: ">=0.10.2 <=0.10.9"
	expect: components: zero: properties: chart: version: ">=0.10.2 <=0.10.9"
}

"takes ~0.11.0, within one 0.x minor": test.#AddonRender & {
	addon: ".."
	parameter: version: "~0.11.0"
	expect: components: zero: properties: chart: version: "~0.11.0"
}

"refuses >=0.10 <1, which spans more than one 0.x minor": test.#AddonRender & {
	addon: ".."
	parameter: version: ">=0.10 <1"
	expect: error:      =~"version >=0\\.10 <1 spans more than one 0.x minor: keep it within one, such as ~0\\.[0-9]+\\.0"
}

"refuses >=0.10 <0.12, which spans more than one 0.x minor": test.#AddonRender & {
	addon: ".."
	parameter: version: ">=0.10 <0.12"
	expect: error:      =~"version >=0\\.10 <0\\.12 spans more than one 0.x minor: keep it within one, such as ~0\\.[0-9]+\\.0"
}

"refuses >=0.10.2 <=0.11.1, which spans more than one 0.x minor": test.#AddonRender & {
	addon: ".."
	parameter: version: ">=0.10.2 <=0.11.1"
	expect: error:      =~"version >=0\\.10\\.2 <=0\\.11\\.1 spans more than one 0.x minor: keep it within one, such as ~0\\.[0-9]+\\.0"
}

"refuses ^0, which spans more than one 0.x minor": test.#AddonRender & {
	addon: ".."
	parameter: version: "^0"
	expect: error:      =~"version \\^0 spans more than one 0.x minor: keep it within one, such as ~0\\.[0-9]+\\.0"
}

"refuses ~0, which spans more than one 0.x minor": test.#AddonRender & {
	addon: ".."
	parameter: version: "~0"
	expect: error:      =~"version ~0 spans more than one 0.x minor: keep it within one, such as ~0\\.[0-9]+\\.0"
}

"refuses 0.x, which spans more than one 0.x minor": test.#AddonRender & {
	addon: ".."
	parameter: version: "0.x"
	expect: error:      =~"version 0\\.x spans more than one 0.x minor: keep it within one, such as ~0\\.[0-9]+\\.0"
}

"refuses >=0.10 <1.0.0, which spans more than one 0.x minor": test.#AddonRender & {
	addon: ".."
	parameter: version: ">=0.10 <1.0.0"
	expect: error:      =~"version >=0\\.10 <1\\.0\\.0 spans more than one 0.x minor: keep it within one, such as ~0\\.[0-9]+\\.0"
}

"refuses a 0.x range with no upper bound, which would move to the next minor": test.#AddonRender & {
	addon: ".."
	parameter: version: ">=0.10.2"
	expect: error:      =~"version >=0\\.10\\.2 has no upper bound, so it would move to the next 0.x minor: bound it, such as ~0\\.10\\.0"
}

"refuses 1.x, a major it has no definitions for": test.#AddonRender & {
	addon: ".."
	parameter: version: "1.0.0"
	expect: error:      =~"version 1\\.0\\.0 is major 1: this addon has definitions for major 0"
}

"refuses a 0.x minor below minVersion": test.#AddonRender & {
	addon: ".."
	parameter: version: "~0.9.0"
	expect: error:      =~"version ~0\\.9\\.0 starts below 0\\.10\\.0"
}

"the vela installer gets a single OCI chart as one reference": test.#AddonRender & {
	addon: ".."
	parameter: chart: repoURL: "oci://registry.example.com/charts"
	expect: components: zero: properties: chart: {source: "oci://registry.example.com/charts/zero", version: "0.10.7", repoURL?: _|_}
}

"Argo CD gets a single OCI chart as one reference, at the chart's root": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "argo", chart: repoURL: "oci://registry.example.com/charts"}
	expect: components: zero: properties: objects: [{
		spec: source: {repoURL: "oci://registry.example.com/charts/zero", path: ".", chart?: _|_, targetRevision: "0.10.7"}
	}]
}

"a single chart's CRDs are replaced too": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		policies: [{
			name: "zero-replace-crds"
			properties: rules: [{selector: componentNames: ["zero"], strategy: op: "replace"}]
		}] @contains()
	}
}

"chartInstall false has no replace policy": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: application: spec: {
		policies: [{name: "zero-replace-crds"}] @contains() @not()
	}
}
