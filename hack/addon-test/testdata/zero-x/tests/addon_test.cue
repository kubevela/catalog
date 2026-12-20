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

"switching from argo to vela installs the chart with the vela installer": test.#AddonRender & {
	_fromArgo
	expect: components: zero: type: "helmchart"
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
	parameter: installWith:          "argo"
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

"the HelmRelease says it isn't suspended, so a switch back to flux resumes one a switch away suspended": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: components: zero: properties: objects: [_, {kind: "HelmRelease", spec: suspend: false}]
}

// The handover leaves the release's objects owned by no Application, which KubeVela won't apply over unless told.
// The release's record, which only the vela installer reads, is taken over on every vela install.
for f in ["flux", "argo"] {
	"switching from \(f) to vela takes over the release's objects, owned by no Application once the handover has run": test.#AddonRender & {
		addon:           ".."
		previousVersion: "1.0.0"
		previousParameters: installWith: f
		expect: application: spec: {
			policies: [{name: "zero-take-over", type: "take-over", properties: {
				rules: [
					{selector: {componentNames: ["zero"], resourceTypes: ["ConfigMap"], resourceNames: ["zero-helm-release"]} @exact()},
					{selector: {componentNames: ["zero"]} @exact()},
				] @exact()
			}}] @contains()
		}
	}
}

"a fresh enable on vela takes over the release's record alone": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		policies: [{type: "take-over", properties: {
			rules: [{selector: {componentNames: ["zero"], resourceTypes: ["ConfigMap"], resourceNames: ["zero-helm-release"]} @exact()}] @exact()
		}}] @contains()
	}
}

"switching from vela to flux takes nothing over, as Flux upgrades the release itself": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	previousParameters: installWith: "vela"
	parameter: installWith:          "flux"
	expect: application: spec: {
		policies: [{type: "take-over"}] @contains() @not()
	}
}

// Leaving vela, KubeVela's clean-up lets the helmchart component's objects go, taking its marks off, rather than delete
// them, a chart's own HelmReleases and Argo CD Applications among them. The new installer's own objects are in a
// component named for the chart too, so rules ahead of that one, naming each of them, keep them deleted as usual, should
// the addon be disabled before its next upgrade.
#LetGo: {
	_cascade: [...{...}]
	out: {name: "zero-let-go", type: "garbage-collect", properties: {rules: [
		for c in _cascade {@exact(), selector: c @exact(), strategy: "onAppUpdate", propagation: "cascading"},
		// The vela installer's record of the release goes: nothing else reads it, and a later install on vela would
		// refuse it as an object no Application manages.
		{@exact(), selector: {componentNames: ["zero"], resourceTypes: ["ConfigMap"], resourceNames: ["zero-helm-release"]} @exact(), strategy: "onAppUpdate", propagation: "cascading"},
		{@exact(), selector: {componentNames: ["zero"]} @exact(), strategy: "onAppUpdate", propagation: "orphan"},
	] @exact()
	} @exact()
	}
}

for t, cascade in {
	flux: [
		{componentNames: ["zero"], resourceTypes: ["HelmRepository"], resourceNames: ["zero"]},
		{componentNames: ["zero"], resourceTypes: ["HelmRelease"], resourceNames: ["zero"]},
	]
	argo: [{componentNames: ["zero"], resourceTypes: ["Application"], resourceNames: ["zero"]}]
} {
	"switching from vela to \(t) has KubeVela's clean-up let the release's objects go and delete the installer's own, by name": test.#AddonRender & {
		addon:           ".."
		previousVersion: "1.0.0"
		previousParameters: installWith: "vela"
		parameter: installWith:          t
		expect: application: spec: {
			policies: [(#LetGo & {_cascade: cascade}).out] @contains()
		}
	}
}

for f, t in {flux: "argo", argo: "flux"} {
	"switching from \(f) to \(t) lets nothing go in the clean-up: the handover step did": test.#AddonRender & {
		addon:           ".."
		previousVersion: "1.0.0"
		previousParameters: installWith: f
		parameter: installWith:          t
		expect: application: spec: {
			policies: [{type: "garbage-collect"}] @contains() @not()
		}
	}
}

"an upgrade on the same installer lets nothing go": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	previousParameters: installWith: "flux"
	parameter: installWith:          "flux"
	expect: application: spec: {
		policies: [{type: "garbage-collect"}] @contains() @not()
	}
}

"on Argo CD, the chart's ignoreDifferences go on its Application": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: components: zero: properties: objects: [{
		kind: "Application"
		spec: ignoreDifferences: [{group: "apps", kind: "Deployment", jsonPointers: ["/spec/replicas"]}]
		spec: syncPolicy: syncOptions: ["CreateNamespace=true", "ServerSideApply=true", "RespectIgnoreDifferences=true"] @exact()
	}]
}
