import "vela/test"

_app: {
	definition: "fixtures/argocd-application"
	context: {name: "shop-prod", namespace: "shop"}
	parameter: {repoURL: "https://git.example.com/shop/deploy.git", path: "envs/prod"}
}

"lets a Stage of the Application's Project update the Argo CD Application": test.#ComponentRender & _app & {
	traits: [{definition: "kargo/v1alpha1/authorized-stage", parameter: stage: "prod"}]
	expect: output: metadata: annotations: "kargo.akuity.io/authorized-stage": "shop:prod"
}

"a Stage of another Project": test.#ComponentRender & _app & {
	traits: [{definition: "kargo/v1alpha1/authorized-stage", parameter: {project: "shop-staging", stage: "staging"}}]
	expect: output: metadata: annotations: "kargo.akuity.io/authorized-stage": "shop-staging:staging"
}

"refuses a Stage name Kargo can't have": test.#ComponentRender & _app & {
	traits: [{definition: "kargo/v1alpha1/authorized-stage", parameter: stage: "Prod Stage"}]
	expect: error: =~"Prod Stage"
}

"its status says which Stage may update the Application": test.#ComponentStatus & _app & {
	traits: [{definition: "kargo/v1alpha1/authorized-stage", parameter: stage: "prod"}]
	expect: traits: "kargo-v1alpha1-authorized-stage": {healthy: true, message: "Kargo Stage shop:prod may update this Argo CD Application"}
}
