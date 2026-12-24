import "vela/test"

// The shared install's workflow around one chart, on an addon with no topology policy.
_owners: {
	name: "install-owners"
	type: "zero-x-install-check"
	properties: {check: "owners", installWith: string, namespace: "zero", charts: [{name: "zero", source: "zero", release: "zero"}]}
}
_deploy: {name: "deploy", type: "deploy", properties: policies: ["zero-x-components"]}
_ready: {
	name:    "install-ready"
	type:    "zero-x-install-check"
	timeout: "10m"
	properties: {check: "ready", installWith: string, namespace: "zero", charts: [{name: "zero", source: "zero", release: "zero"}], policies: []}
}

"a fresh enable checks nothing else manages the release before it installs, and on vela waits for nothing more": test.#AddonRender & {
	addon: ".."
	parameter: version: "0.10.7"
	expect: {
		application: spec: workflow: steps: [_owners & {properties: installWith: "vela"}, _deploy] @exact()
		// The deploy step applies the addon's own components; KubeVela adds those a crate needs, with steps of their own.
		application: spec: policies: [{name: "zero-x-components", type: "override", properties: selector: ["zero"]}] @contains()
		definitions: WorkflowStepDefinition: "zero-x-install-check": _
	}
}

"on flux and argo it waits for Flux or Argo CD to have the chart up, as long as Flux gives an install": test.#AddonRender & {
	addon: ".."
	parameter: {version: "0.10.7", installWith: "flux"}
	expect: application: spec: workflow: steps: [_owners & {properties: installWith: "flux"}, _deploy, _ready & {properties: installWith: "flux"}] @exact()
}

"an upgrade on the same installer runs no owners check": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	previousParameters: {version: "0.10.6", installWith: "argo"}
	parameter: {version: "0.10.7", installWith: "argo"}
	expect: application: spec: workflow: steps: [_deploy, _ready & {properties: installWith: "argo"}] @exact()
}

"switching installer checks the owners again": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	previousParameters: version: "0.10.7"
	parameter: {version: "0.10.7", installWith: "flux"}
	expect: application: spec: workflow: steps: [_owners & {properties: installWith: "flux"}, _deploy, _ready] @exact()
}

"switching the chart on after definitions alone checks the owners": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	previousParameters: {version: "0.10.7", chartInstall: false}
	parameter: version: "0.10.7"
	expect: application: spec: workflow: steps: [_owners, _deploy] @exact()
}

"definitions alone leave the workflow to KubeVela": test.#AddonRender & {
	addon: ".."
	parameter: {version: "0.10.7", chartInstall: false}
	expect: application: spec: {
		workflow?: _|_
		policies: [{name: "zero-x-components"}] @contains() @not()
	}
}
