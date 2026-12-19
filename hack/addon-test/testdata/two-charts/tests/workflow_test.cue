import "vela/test"

// The shared install's workflow around several charts, placed by a topology policy, with migrations.
_charts: [{name: "demo-crds", source: "demo-crds", release: "demo-crds"}, {name: "demo", source: "demo", release: "demo"}]

"the default deploy step is one per topology policy, limited to the addon's own components": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: application: spec: {
		workflow: steps: [{
			name: "install-owners"
			type: "two-charts-install-check"
			properties: {check: "owners", installWith: "argo", namespace: "demo", charts: _charts, crdNames: ["demos.demo.example.com"]}
		}, {
			name: "deploy-deploy-demo"
			type: "deploy"
			properties: policies: ["two-charts-components", "deploy-demo"]
		}, {
			name:    "install-ready"
			type:    "two-charts-install-check"
			timeout: "15m"
			// The wait reads each Argo CD Application on the clusters the topology places the charts on.
			properties: {check: "ready", installWith: "argo", namespace: "demo", charts: _charts, policies: ["deploy-demo"]}
		}] @exact()
		policies: [{name: "two-charts-components", type: "override", properties: selector: ["demo-crds", "demo", "demo-class"]}] @contains()
	}
}

"each chart is one more install for Flux to give its 5 minutes": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", extra: true}
	expect: application: spec: workflow: steps: [{name: "install-ready", timeout: "20m", properties: charts: [_, _, {name: "demo-extra"}]}] @contains()
}

"the migrations' phases are the deploy steps when they run, and the wait follows them": test.#AddonRender & {
	addon:           ".."
	previousVersion: "0.9.0"
	previousParameters: installWith: "flux"
	parameter: installWith: "flux"
	expect: application: spec: {
		workflow: steps: [
			{name: "migrate-record", type: "two-charts-install-check", properties: {check: "record", record: "demo-migrate", policies: ["deploy-demo"]}},
			{name: "migrate-pre", properties: policies: ["deploy-demo", "demo-migrate-pre"]},
			{name: "deploy", properties: policies: ["deploy-demo", "demo-install"]},
			{name: "migrate-post", properties: policies: ["deploy-demo", "demo-migrate-post"]},
			{name: "install-ready", properties: policies: ["deploy-demo"]},
		] @exact()
		policies: [{name: "two-charts-components"}] @contains() @not()
	}
}

"with the release seeded in the record, the pre phase applies the record itself": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	parameter: migration: attach: ["mine"]
	expect: application: spec: workflow: steps: [
		{name: "migrate-pre", properties: policies: ["deploy-demo", "demo-migrate-pre"]},
		{name: "deploy"},
		{name: "migrate-post"},
	] @exact()
}
