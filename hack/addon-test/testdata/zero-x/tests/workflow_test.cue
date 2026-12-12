import "vela/test"

// The shared install's workflow around one chart, on an addon with no topology policy.
_owners: {
	name: "install-owners"
	type: "zero-x-install-check"
	// An addon that names no CRDs has the owners check list them all.
	properties: {check: "owners", installWith: string, namespace: "zero", charts: [{name: "zero", source: "zero", release: "zero"}], crdNames?: _|_}
}
_handover: {
	name: "install-handover"
	type: "zero-x-install-check"
	properties: {check: "handover", from: string, installWith: string, namespace: "zero", charts: [{name: "zero", source: "zero", release: "zero"}], policies: []}
}
_deploy: {name: "deploy", type: "deploy", properties: policies: ["zero-x-components"]}
_deployZero: {name: "deploy-zero", type: "deploy", properties: policies: ["zero-here"]}
_up: {name: "zero-up", type: "suspend", properties: duration: "1s"}
_ready: {
	name:    *"install-ready" | string
	type:    "zero-x-install-check"
	timeout: "10m"
	properties: {check: "ready", installWith: string, namespace: "zero", charts: [{name: "zero", source: "zero", release: "zero"}], policies: *[] | [...string]}
}

"a fresh enable checks nothing else manages the release before it installs, and on vela waits for nothing more": test.#AddonRender & {
	addon: ".."
	parameter: version: "0.10.7"
	expect: {
		application: spec: workflow: {
			steps: [_owners & {properties: installWith: "vela"}, _deploy] @exact()
		}
		// The deploy step applies the addon's own components; KubeVela adds those a crate needs, with steps of their own.
		application: spec: {
			policies: [{name: "zero-x-components", type: "override", properties: selector: ["zero"]}] @contains()
		}
		definitions: WorkflowStepDefinition: "zero-x-install-check": _
	}
}

"on flux and argo it waits for Flux or Argo CD to have the chart up, as long as Flux gives an install": test.#AddonRender & {
	addon: ".."
	parameter: {version: "0.10.7", installWith: "flux"}
	expect: application: spec: workflow: {
		steps: [_owners & {properties: installWith: "flux"}, _deploy, _ready & {properties: installWith: "flux"}] @exact()
	}
}

"an upgrade on the same installer runs no owners check": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	previousParameters: {version: "0.10.6", installWith: "argo"}
	parameter: {version: "0.10.7", installWith: "argo"}
	expect: application: spec: workflow: {
		steps: [_deploy, _ready & {properties: installWith: "argo"}] @exact()
	}
}

"switching installer checks the owners again, then has the installer being left let go before the deploy": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	previousParameters: {version: "0.10.7", installWith: "argo"}
	parameter: {version: "0.10.7", installWith: "flux"}
	expect: application: spec: workflow: {
		steps: [_owners & {properties: installWith: "flux"}, _handover & {properties: {from: "argo", installWith: "flux"}}, _deploy, _ready] @exact()
	}
}

// A switch away from Flux or Argo CD hands over in a step, from the one named in the last parameters.
for f in ["flux", "argo"] for t in ["vela", "flux", "argo"] if f != t {
	"switching from \(f) to \(t) hands the release over in place": test.#AddonRender & {
		addon:           ".."
		previousVersion: "1.0.0"
		previousParameters: {version: "0.10.7", installWith: f}
		parameter: {version: "0.10.7", installWith: t}
		expect: application: spec: workflow: {
			steps: [_owners, _handover & {properties: {from: f, installWith: t}}, _deploy, ...] @exact()
		}
	}
}

// Leaving vela needs no step: KubeVela's own clean-up lets the release's objects go (addon_test.cue).
for t in ["flux", "argo"] {
	"switching from vela to \(t) runs no handover step": test.#AddonRender & {
		addon:           ".."
		previousVersion: "1.0.0"
		previousParameters: version: "0.10.7"
		parameter: {version: "0.10.7", installWith: t}
		expect: application: spec: workflow: {
			steps: [_owners & {properties: installWith: t}, _deploy, _ready & {properties: installWith: t}] @exact()
		}
	}
}

"switching installer with the chart off hands nothing over, as nothing is installed": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	previousParameters: {version: "0.10.7", installWith: "argo", chartInstall: false}
	parameter: version: "0.10.7"
	expect: application: spec: workflow: {
		steps: [_owners, _deploy] @exact()
	}
}

"switching the chart on after definitions alone checks the owners": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	previousParameters: {version: "0.10.7", chartInstall: false}
	parameter: version: "0.10.7"
	expect: application: spec: workflow: {
		steps: [_owners, _deploy] @exact()
	}
}

"definitions alone leave the workflow to KubeVela": test.#AddonRender & {
	addon: ".."
	parameter: {version: "0.10.7", chartInstall: false}
	expect: application: spec: {
		workflow?: _|_
		policies: [{name: "zero-x-components"}] @contains() @not()
	}
}

"a step after ready follows the deploy steps on vela, whose charts are up once they deploy": test.#AddonRender & {
	addon: ".."
	parameter: {version: "0.10.7", afterReady: true}
	expect: application: spec: workflow: {
		steps: [_owners, _deploy, _up] @exact()
	}
}

"a step after ready follows the wait on flux": test.#AddonRender & {
	addon: ".."
	parameter: {version: "0.10.7", installWith: "flux", afterReady: true}
	expect: application: spec: workflow: {
		steps: [_owners, _deploy, _ready & {properties: installWith: "flux"}, _up] @exact()
	}
}

"a step after ready follows the wait on argo": test.#AddonRender & {
	addon: ".."
	parameter: {version: "0.10.7", installWith: "argo", afterReady: true}
	expect: application: spec: workflow: {
		steps: [_owners, _deploy, _ready & {properties: installWith: "argo"}, _up] @exact()
	}
}

"an addon placing the wait itself gets it where it puts it, for the policies it names, and none after its deploy steps": test.#AddonRender & {
	addon: ".."
	parameter: {version: "0.10.7", installWith: "argo", placeWait: true}
	expect: application: spec: workflow: {
		steps: [_owners & {properties: installWith: "argo"}, _deployZero, _ready & {
			name: "ready-zero"
			if:   "status[\"deploy-zero\"].succeeded"
			properties: {installWith: "argo", policies: ["zero-here"]}
		}] @exact()
	}
}

"an addon placing the wait itself on flux, with a step after ready, runs that step after its own": test.#AddonRender & {
	addon: ".."
	parameter: {version: "0.10.7", installWith: "flux", placeWait: true, afterReady: true}
	expect: application: spec: workflow: {
		steps: [_owners, _deployZero, _ready & {name: "ready-zero", properties: installWith: "flux"}, _up] @exact()
	}
}

"an addon placing the wait itself on vela gets no wait, as the deploy steps wait for the chart": test.#AddonRender & {
	addon: ".."
	parameter: {version: "0.10.7", placeWait: true}
	expect: application: spec: workflow: {
		steps: [_owners, _deployZero] @exact()
	}
}
