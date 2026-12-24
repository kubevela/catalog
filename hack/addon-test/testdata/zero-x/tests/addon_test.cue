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

// A switch of installer on a running install: the parameters the last change came from.
_fromArgo: {
	addon: ".."
	previousParameters: installWith: "argo"
}

"switching from argo to vela is refused, saying how to do it by hand": test.#AddonRender & {
	_fromArgo
	expect: error: =~"switching installWith from argo to vela: Helm won't take over what Argo CD applied.*disable the addon and enable it again with installWith=vela.*remove the finalizer from Argo CD Application argocd/zero.*meta.helm.sh/release-name=zero and meta.helm.sh/release-namespace=zero.*chartInstall=false installWith=vela, then with chartInstall=true"
}

"from argo, chartInstall false with vela is not refused: the by-hand switch's middle step": test.#AddonRender & {
	_fromArgo
	parameter: {chartInstall: false, installWith: "vela"}
	expect: application: spec: components: [{type: "helmchart"}] @contains() @not()
}

"from argo to flux is not refused": test.#AddonRender & {
	_fromArgo
	parameter: installWith: "flux"
	expect: components: zero: properties: objects: [{kind: "HelmRepository"}, {kind: "HelmRelease"}]
}

"from argo, staying on argo is not refused": test.#AddonRender & {
	_fromArgo
	parameter: {installWith: "argo", version: "0.10.8"}
	expect: components: zero: properties: objects: [{kind: "Application"}]
}

"from vela to argo is not refused": test.#AddonRender & {
	addon: ".."
	previousParameters: installWith: "vela"
	parameter: installWith: "argo"
	expect: components: zero: properties: objects: [{kind: "Application"}]
}

"from flux to vela is not refused": test.#AddonRender & {
	addon: ".."
	previousParameters: installWith: "flux"
	expect: components: zero: type: "helmchart"
}

"previous parameters with no installWith, the default, are not refused": test.#AddonRender & {
	addon: ".."
	previousParameters: {}
	expect: components: zero: type: "helmchart"
}
