import "vela/test"

_task: {
	definition: "kargo/v1alpha1/promotion-task"
	context: {name: "deploy", namespace: "shop"}
}

_steps: [{
	uses: "git-clone"
	config: {repoURL: "${{ vars.repoURL }}", checkout: [{branch: "main", path: "./src"}]}
}, {
	uses: "kustomize-set-image"
	as:   "update"
	config: {path: "./src/base", images: [{image: "${{ vars.image }}", tag: "${{ imageFrom(vars.image).Tag }}"}]}
}]

"a PromotionTask with vars and steps, in the Project's namespace": test.#ComponentRender & _task & {
	parameter: {
		vars: [{name: "repoURL"}, {name: "image", value: "ghcr.io/example/shop"}]
		steps: _steps
	}
	expect: output: {
		apiVersion: "kargo.akuity.io/v1alpha1"
		kind:       "PromotionTask"
		metadata: {name: "deploy", namespace: "shop"}
		spec: {
			vars: [{name: "repoURL", value?: _|_}, {name: "image", value: "ghcr.io/example/shop"}]
			steps: [{uses: "git-clone", config: checkout: [{branch: "main"}]}, {uses: "kustomize-set-image", as: "update"}]
		}
	}
}

"project puts it in another Project's namespace": test.#ComponentRender & _task & {
	parameter: {project: "shop-staging", steps: _steps}
	expect: output: metadata: namespace: "shop-staging"
}

"refuses a task with no steps": test.#ComponentRender & _task & {
	parameter: steps: []
	expect: error:    =~"steps"
}

"refuses a step that runs another task, which Kargo does not nest": test.#ComponentRender & _task & {
	parameter: steps: [{task: name: "other"}]
	expect: error: =~"task"
}

"refuses a var name Kargo's expressions can't read": test.#ComponentRender & _task & {
	parameter: {vars: [{name: "repo-url"}], steps: _steps}
	expect: error: =~"repo-url"
}

"healthy once it exists, with its step count": test.#ComponentStatus & _task & {
	parameter: steps: _steps
	expect: {healthy: true, message: "2 steps", details: steps: "2"}
}
