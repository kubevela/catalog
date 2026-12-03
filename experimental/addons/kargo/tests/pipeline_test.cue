import "vela/test"

_pipeline: {
	definition: "kargo/v1alpha1/pipeline"
	context: {name: "shop", namespace: "shop"}
}

_promotion: gitops: {
	repoURL: "https://git.example.com/shop/deploy.git"
	path:    "envs/${{ ctx.stage }}/app.yaml"
	update:  "vela-app"
	images: [{repoURL: "ghcr.io/example/shop", component: 0}]
	argoCDApp: "shop-${{ ctx.stage }}"
}

_warehouse: subscriptions: [{name: "web", image: {repoURL: "ghcr.io/example/shop", constraint: "^1.4.0"}}]

"three stages in a line, each after the one before, sharing one promotion": test.#ComponentRender & _pipeline & {
	parameter: {
		warehouse: _warehouse
		promotion: _promotion
		stages: [{name: "dev"}, {name: "staging", soakTime: "30m"}, {name: "prod"}]
	}
	expect: {
		output: {
			kind: "Warehouse"
			metadata: {name: "shop", namespace: "shop"}
			spec: subscriptions: [{name: "web", image: {repoURL: "ghcr.io/example/shop", constraint: "^1.4.0"}}]
		}
		outputs: {
			"stage-dev": {
				kind: "Stage"
				metadata: {name: "dev", namespace: "shop"}
				spec: {
					requestedFreight: [{origin: {kind: "Warehouse", name: "shop"}, sources: {direct: true} @exact()}]
					promotionTemplate: spec: steps: [{uses: "git-clone"}, {uses: "yaml-update", config: path: "./src/envs/${{ ctx.stage }}/app.yaml"}, _, _, {uses: "argocd-update", config: apps: [{name: "shop-${{ ctx.stage }}", sources?: _|_}]}]
				}
			}
			"stage-staging": spec: requestedFreight: [{origin: name: "shop", sources: {stages: ["dev"], requiredSoakTime: "30m"} @exact()}]
			"stage-prod": spec: requestedFreight: [{sources: {stages: ["staging"]} @exact()}]
		}
	}
}

"two stages, with per-stage vars and verification": test.#ComponentRender & _pipeline & {
	parameter: {
		warehouse: _warehouse
		promotion: _promotion
		vars: [{name: "team", value: "shop"}]
		stages: [{name: "dev", vars: [{name: "replicas", value: "1"}]}, {
			name: "prod"
			vars: [{name: "replicas", value: "3"}]
			verification: analysisTemplates: [{name: "smoke"}]
		}]
	}
	expect: outputs: {
		"stage-dev": spec: {
			vars: [{name: "team", value: "shop"}, {name: "replicas", value: "1"}]
			verification?: _|_
		}
		"stage-prod": spec: {
			vars: [{name: "team", value: "shop"}, {name: "replicas", value: "3"}]
			verification: analysisTemplates: [{name: "smoke", kind: "AnalysisTemplate"}]
		}
	}
}

"after fans out to two stages from one, and in again": test.#ComponentRender & _pipeline & {
	parameter: {
		warehouse: _warehouse
		promotion: _promotion
		stages: [
			{name: "dev"},
			{name: "staging-eu", after: ["dev"]},
			{name: "staging-us", after: ["dev"]},
			{name: "prod", after: ["staging-eu", "staging-us"], availability: "All"},
		]
	}
	expect: outputs: {
		"stage-staging-eu": spec: requestedFreight: [{sources: stages: ["dev"]}]
		"stage-staging-us": spec: requestedFreight: [{sources: stages: ["dev"]}]
		"stage-prod": spec: requestedFreight: [{sources: {stages: ["staging-eu", "staging-us"], availabilityStrategy: "All"}}]
	}
}

"after empty takes Freight straight from the Warehouse, beside another stage": test.#ComponentRender & _pipeline & {
	parameter: {
		warehouse: _warehouse
		promotion: _promotion
		stages: [{name: "dev"}, {name: "hotfix", after: []}]
	}
	expect: outputs: "stage-hotfix": spec: requestedFreight: [{sources: {direct: true} @exact()}]
}

"a pipeline with no promotion makes control-flow stages": test.#ComponentRender & _pipeline & {
	parameter: {warehouse: _warehouse, stages: [{name: "dev"}]}
	expect: outputs: "stage-dev": spec: promotionTemplate?: _|_
}

"refuses a stage after one the pipeline doesn't have": test.#ComponentRender & _pipeline & {
	parameter: {warehouse: _warehouse, promotion: _promotion, stages: [{name: "dev"}, {name: "prod", after: ["staging"]}]}
	expect: error: =~"stage prod comes after staging, which is not an earlier stage"
}

"refuses a stage after a later one": test.#ComponentRender & _pipeline & {
	parameter: {warehouse: _warehouse, promotion: _promotion, stages: [{name: "dev", after: ["prod"]}, {name: "prod"}]}
	expect: error: =~"stage dev comes after prod, which is not an earlier stage"
}

"refuses two stages of one name": test.#ComponentRender & _pipeline & {
	parameter: {warehouse: _warehouse, promotion: _promotion, stages: [{name: "dev"}, {name: "dev"}]}
	expect: error: =~"stage dev is listed twice"
}

"refuses a pipeline with no stages": test.#ComponentRender & _pipeline & {
	parameter: {warehouse: _warehouse, promotion: _promotion, stages: []}
	expect: error: =~"stages"
}

"refuses a warehouse with another type's fields, as the warehouse definition does": test.#ComponentRender & _pipeline & {
	parameter: {warehouse: subscriptions: [{name: "web", image: {repoURL: "ghcr.io/example/shop", branch: "main"}}], stages: [{name: "dev"}]}
	expect: error: =~"branch: field not allowed"
}

_observed: {
	_wh: *[{type: "Ready", status: "True", reason: "Reconciled"}] | _
	_prod: *[{type: "Ready", status: "False", reason: "NoFreight", observedGeneration: 1}] | _
	output: status: {
		conditions:    _wh
		lastFreightID: "f7e3a1c0d9b8"
	}
	outputs: {
		"stage-dev": {
			metadata: generation: 1
			status: {
				freightSummary: "f7e3a1c0d9b8"
				conditions: [{type: "Ready", status: "True", reason: "Verified", observedGeneration: 1}]
			}
		}
		"stage-prod": {
			metadata: generation: 1
			status: {
				freightSummary: "0/1 Fulfilled"
				conditions:     _prod
			}
		}
	}
}

"healthy once the Warehouse is ready and every stage reconciled, with each stage's Freight": test.#ComponentStatus & _pipeline & {
	parameter: {warehouse: _warehouse, promotion: _promotion, stages: [{name: "dev"}, {name: "prod"}]}
	observed: _observed
	expect: {
		healthy: true
		message: "Newest Freight f7e3a1c0d9b8; dev: f7e3a1c0d9b8, prod: no Freight yet"
		details: {lastFreight: "f7e3a1c0d9b8", dev: "f7e3a1c0d9b8", prod: "0/1 Fulfilled"}
	}
}

"not healthy while a stage cannot be reconciled, naming it": test.#ComponentStatus & _pipeline & {
	parameter: {warehouse: _warehouse, promotion: _promotion, stages: [{name: "dev"}, {name: "prod"}]}
	observed: _observed & {_prod: [{type: "Ready", status: "False", reason: "ReconcileError", message: "invalid promotion step", observedGeneration: 1}]}
	expect: {healthy: false, message: "prod: ReconcileError: invalid promotion step"}
}

"not healthy while the Warehouse cannot reach its sources": test.#ComponentStatus & _pipeline & {
	parameter: {warehouse: _warehouse, promotion: _promotion, stages: [{name: "dev"}, {name: "prod"}]}
	observed: _observed & {_wh: [{type: "Ready", status: "False", reason: "DiscoveryFailed", message: "unauthorized"}]}
	expect: {healthy: false, message: "Warehouse DiscoveryFailed: unauthorized"}
}

"a pull request on each stage, through a named Git provider": test.#ComponentRender & _pipeline & {
	parameter: {
		warehouse: _warehouse
		promotion: gitops: _promotion.gitops & {pullRequest: true, pullRequestProvider: "gitlab"}
		stages: [{name: "dev"}, {name: "prod"}]
	}
	expect: outputs: {
		for s in ["dev", "prod"] {
			"stage-\(s)": spec: promotionTemplate: spec: steps: [_, _, _, _, {
				uses: "git-open-pr"
				config: provider: "gitlab"
			}, {
				uses: "git-wait-for-pr"
				config: provider: "gitlab"
			}, _]
		}
	}
}

"a pull request with no provider leaves Kargo to guess it from the host": test.#ComponentRender & _pipeline & {
	parameter: {
		warehouse: _warehouse
		promotion: gitops: _promotion.gitops & {pullRequest: true}
		stages: [{name: "dev"}]
	}
	expect: outputs: "stage-dev": spec: promotionTemplate: spec: steps: [_, _, _, _, {
		uses: "git-open-pr"
		config: "provider"?: _|_
	}, {
		uses: "git-wait-for-pr"
		config: "provider"?: _|_
	}, _]
}

"refuses a pull request provider without a pull request, as the stage definition does": test.#ComponentRender & _pipeline & {
	parameter: {
		warehouse: _warehouse
		promotion: gitops: _promotion.gitops & {pullRequestProvider: "github"}
		stages: [{name: "dev"}]
	}
	expect: error: =~"gitops pullRequestProvider is for pullRequest: set pullRequest true, or leave it out"
}

"stage branches from an expression pin Argo CD to each stage's commit": test.#ComponentRender & _pipeline & {
	parameter: {
		warehouse: _warehouse
		promotion: gitops: _promotion.gitops & {writeBranch: "env/${{ ctx.stage }}"}
		stages: [{name: "dev"}]
	}
	expect: outputs: "stage-dev": spec: promotionTemplate: spec: steps: [_, _, _, {
		uses: "git-push"
		config: {path: "./src", targetBranch: "env/${{ ctx.stage }}", force: true}
	}, {
		uses: "argocd-update"
		config: apps: [{name: "shop-${{ ctx.stage }}", sources: [{desiredRevision: "${{ outputs.commit.commit }}"}]}]
	}]
}

"the Warehouse looks for new versions every five minutes by default": test.#ComponentRender & _pipeline & {
	parameter: {warehouse: _warehouse, stages: [{name: "dev"}]}
	expect: output: spec: interval: "5m"
}

"a steps promotion runs the same steps on every stage": test.#ComponentRender & _pipeline & {
	parameter: {
		warehouse: _warehouse
		promotion: steps: [{uses: "http", as: "notify", config: url: "https://hooks.example.com/${{ ctx.stage }}"}, {task: name: "deploy"}]
		stages: [{name: "dev"}, {name: "prod"}]
	}
	expect: outputs: {
		for s in ["dev", "prod"] {
			"stage-\(s)": spec: promotionTemplate: spec: steps: [
				{uses: "http", as: "notify", config: url: "https://hooks.example.com/${{ ctx.stage }}", task?: _|_},
				{task: {name: "deploy", kind: "PromotionTask"} @exact(), uses?: _|_},
			] @exact()
		}
	}
}

"a task promotion runs one task on every stage": test.#ComponentRender & _pipeline & {
	parameter: {warehouse: _warehouse, promotion: task: name: "release", stages: [{name: "dev"}]}
	expect: outputs: "stage-dev": spec: promotionTemplate: spec: steps: [{task: {name: "release", kind: "PromotionTask"} @exact(), uses?: _|_}] @exact()
}

"refuses the type field of the earlier promotion shape": test.#ComponentRender & _pipeline & {
	parameter: {warehouse: _warehouse, promotion: {type: "gitops", gitops: _promotion.gitops}, stages: [{name: "dev"}]}
	expect: error: =~"type: field not allowed"
}
