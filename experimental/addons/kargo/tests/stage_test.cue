import "vela/test"

_stage: {
	definition: "kargo/v1alpha1/stage"
	context: {name: "prod", namespace: "shop"}
}

_direct: requestedFreight: [{warehouse: "shop"}]

"a Stage with no promotion takes Freight straight from its Warehouse": test.#ComponentRender & _stage & {
	parameter: _direct
	expect: output: {
		apiVersion: "kargo.akuity.io/v1alpha1"
		kind:       "Stage"
		metadata: {name: "prod", namespace: "shop"}
		spec: {
			requestedFreight: [{origin: {kind: "Warehouse", name: "shop"}, sources: {direct: true} @exact()}]
			promotionTemplate?: _|_
			verification?:      _|_
			vars?:              _|_
		} @exact()
	}
}

"Freight from upstream stages, after a soak, with its selection rules": test.#ComponentRender & _stage & {
	parameter: requestedFreight: [{
		warehouse: "shop"
		from:      "stages"
		stages: ["staging-eu", "staging-us"]
		soakTime:               "1h"
		availability:           "All"
		autoPromotionSelection: "MatchUpstream"
	}]
	expect: output: spec: requestedFreight: [{
		origin: {kind: "Warehouse", name: "shop"}
		sources: {
			stages: ["staging-eu", "staging-us"]
			requiredSoakTime:     "1h"
			availabilityStrategy: "All"
			autoPromotionOptions: selectionPolicy: "MatchUpstream"
		} @exact()
	}]
}

"steps, with every field a step takes": test.#ComponentRender & _stage & {
	parameter: _direct & {
		vars: [{name: "env", value: "prod"}]
		promotion: {
			steps: [{
				uses:            "http"
				as:              "notify"
				if:              "${{ vars.env == 'prod' }}"
				continueOnError: true
				retry: {timeout: "5m", errorThreshold: 3}
				vars: [{name: "channel", value: "releases"}]
				config: {method: "POST", url: "https://hooks.example.com/releases"}
			}, {
				task: name: "deploy"
			}]
		}
	}
	expect: output: spec: {
		vars: [{name: "env", value: "prod"}]
		promotionTemplate: spec: {
			steps: [{
				uses:            "http"
				as:              "notify"
				if:              "${{ vars.env == 'prod' }}"
				continueOnError: true
				retry: {timeout: "5m", errorThreshold: 3}
				vars: [{name: "channel", value: "releases"}]
				config: {method: "POST", url: "https://hooks.example.com/releases"}
			}, {
				task: {name: "deploy", kind: "PromotionTask"} @exact()
			}] @exact()
		}
	}
}

"a task runs one PromotionTask, or a ClusterPromotionTask, with vars": test.#ComponentRender & _stage & {
	parameter: _direct & {promotion: task: {name: "release", kind: "ClusterPromotionTask", vars: [{name: "app", value: "shop"}]}}
	expect: output: spec: promotionTemplate: spec: {
		steps: [{
			task: {name: "release", kind: "ClusterPromotionTask"} @exact()
			vars: [{name: "app", value: "shop"}]
			uses?:   _|_
			config?: _|_
		}] @exact()
	}
}

_gitops: {
	repoURL: "https://git.example.com/shop/deploy.git"
	path:    "envs/prod/app.yaml"
}

"gitops vela-app writes the Freight's image into a KubeVela Application in Git, then has Argo CD sync it": test.#ComponentRender & _stage & {
	parameter: _direct & {promotion: gitops: _gitops & {
		update: "vela-app"
		images: [{repoURL: "ghcr.io/example/shop", component: 0}]
		argoCDApp: "shop-prod"
	}}
	expect: output: spec: promotionTemplate: spec: {
		steps: [{
			uses: "git-clone"
			config: {repoURL: "https://git.example.com/shop/deploy.git", checkout: [{branch: "main", path: "./src"}]}
		}, {
			uses: "yaml-update"
			as:   "update"
			config: {
				path: "./src/envs/prod/app.yaml"
				updates: [{
					key:   "spec.components.0.properties.image"
					value: "${{ imageFrom(\"ghcr.io/example/shop\").RepoURL }}:${{ imageFrom(\"ghcr.io/example/shop\").Tag }}"
				}]
			}
		}, {
			uses: "git-commit"
			as:   "commit"
			config: {path: "./src", message: "${{ outputs.update.commitMessage }}"}
		}, {
			uses: "git-push"
			as:   "push"
			config: {path: "./src"} @exact()
		}, {
			uses: "argocd-update"
			config: apps: [{
				name:     "shop-prod"
				sources?: _|_
			}]
		}] @exact()
	}
}

// Other stages commit to a shared branch after this one, so Argo CD moves past this stage's commit: pinning the
// revision would turn the stage unhealthy on every later promotion.
"gitops on a shared branch syncs Argo CD without pinning it to the stage's commit": test.#ComponentRender & _stage & {
	parameter: _direct & {promotion: gitops: _gitops & {
		update: "vela-app"
		images: [{repoURL: "ghcr.io/example/shop", component: 0}]
		argoCDApp: "shop-prod"
	}}
	expect: output: spec: promotionTemplate: spec: steps: [_, _, _, _, {
		uses: "argocd-update"
		config: apps: [{name: "shop-prod", sources?: _|_}]
	}]
}

"gitops on a stage branch pins Argo CD to the stage's commit": test.#ComponentRender & _stage & {
	parameter: _direct & {promotion: gitops: _gitops & {
		update:      "vela-app"
		writeBranch: "env/prod"
		images: [{repoURL: "ghcr.io/example/shop", component: 0}]
		argoCDApp: "shop-prod"
	}}
	expect: output: spec: promotionTemplate: spec: steps: [_, _, _, _, {
		uses: "argocd-update"
		config: apps: [{
			name: "shop-prod"
			sources: [{repoURL: "https://git.example.com/shop/deploy.git", desiredRevision: "${{ outputs.commit.commit }}", updateTargetRevision: false}]
		}]
	}]
}

"gitops vela-app writes a tag alone into another property": test.#ComponentRender & _stage & {
	parameter: _direct & {promotion: gitops: _gitops & {
		update: "vela-app"
		images: [{repoURL: "ghcr.io/example/shop", component: 2, property: "tag", value: "Tag"}]
	}}
	expect: output: spec: promotionTemplate: spec: steps: [_, {config: updates: [{
		key:   "spec.components.2.properties.tag"
		value: "${{ imageFrom(\"ghcr.io/example/shop\").Tag }}"
	}]}, ...]
}

"gitops kustomize sets each image in a kustomization": test.#ComponentRender & _stage & {
	parameter: _direct & {promotion: gitops: {
		repoURL: "https://git.example.com/shop/deploy.git"
		path:    "overlays/prod"
		images: [{repoURL: "ghcr.io/example/shop"}, {repoURL: "ghcr.io/example/worker", value: "Digest"}]
	}}
	expect: output: spec: promotionTemplate: spec: steps: [_, {
		uses: "kustomize-set-image"
		as:   "update"
		config: {
			path: "./src/overlays/prod"
			images: [
				{image: "ghcr.io/example/shop", tag: "${{ imageFrom(\"ghcr.io/example/shop\").Tag }}", digest?: _|_},
				{image: "ghcr.io/example/worker", digest: "${{ imageFrom(\"ghcr.io/example/worker\").Digest }}", tag?: _|_},
			]
		}
	}, _, _]
}

"gitops helm-values writes images into a values file by key": test.#ComponentRender & _stage & {
	parameter: _direct & {promotion: gitops: {
		repoURL: "https://git.example.com/shop/deploy.git"
		path:    "charts/shop/values-prod.yaml"
		update:  "helm-values"
		images: [{repoURL: "ghcr.io/example/shop", key: "image.tag", value: "Tag"}]
	}}
	expect: output: spec: promotionTemplate: spec: steps: [_, {
		uses: "yaml-update"
		config: {
			path: "./src/charts/shop/values-prod.yaml"
			updates: [{key: "image.tag", value: "${{ imageFrom(\"ghcr.io/example/shop\").Tag }}"}]
		}
	}, _, _]
}

"gitops pushes to a stage branch of its own, which it creates": test.#ComponentRender & _stage & {
	parameter: _direct & {promotion: gitops: _gitops & {
		update:      "vela-app"
		writeBranch: "env/prod"
		images: [{repoURL: "ghcr.io/example/shop", component: 0}]
	}}
	expect: output: spec: promotionTemplate: spec: steps: [{
		config: checkout: [{branch: "main", path: "./src"}]
	}, _, _, {
		uses: "git-push"
		config: {path: "./src", targetBranch: "env/prod", force: true} @exact()
	}]
}

"gitops through a pull request, waiting for its merge before Argo CD syncs": test.#ComponentRender & _stage & {
	parameter: _direct & {promotion: gitops: _gitops & {
		update:      "vela-app"
		branch:      "release"
		pullRequest: true
		images: [{repoURL: "ghcr.io/example/shop", component: 0}]
		argoCDApp:       "shop-prod"
		argoCDNamespace: "gitops"
		commitMessage:   "Promote shop to prod"
	}}
	expect: output: spec: promotionTemplate: spec: {
		steps: [{
			config: checkout: [{branch: "release", path: "./src"}]
		}, _, {
			config: message: "Promote shop to prod"
		}, {
			uses: "git-push"
			as:   "push"
			config: {path: "./src", generateTargetBranch: true} @exact()
		}, {
			uses: "git-open-pr"
			as:   "openPR"
			config: {repoURL: "https://git.example.com/shop/deploy.git", sourceBranch: "${{ outputs.push.branch }}", targetBranch: "release"} @exact()
		}, {
			uses: "git-wait-for-pr"
			as:   "waitForPR"
			config: {repoURL: "https://git.example.com/shop/deploy.git", prNumber: "${{ outputs.openPR.pr.id }}"} @exact()
		}, {
			uses: "argocd-update"
			config: apps: [{
				name:      "shop-prod"
				namespace: "gitops"
				sources?:  _|_
			}]
		}] @exact()
	}
}

// Kargo guesses the Git provider from the host name, so a Gitea at git.example.com needs it named.
"gitops pull request through a named Git provider, for a host Kargo can't guess it from": test.#ComponentRender & _stage & {
	parameter: _direct & {promotion: gitops: _gitops & {
		update:              "vela-app"
		pullRequest:         true
		pullRequestProvider: "gitea"
		images: [{repoURL: "ghcr.io/example/shop", component: 0}]
	}}
	expect: output: spec: promotionTemplate: spec: steps: [_, _, _, _, {
		uses: "git-open-pr"
		config: {repoURL: "https://git.example.com/shop/deploy.git", sourceBranch: "${{ outputs.push.branch }}", targetBranch: "main", provider: "gitea"} @exact()
	}, {
		uses: "git-wait-for-pr"
		config: {repoURL: "https://git.example.com/shop/deploy.git", prNumber: "${{ outputs.openPR.pr.id }}", provider: "gitea"} @exact()
	}]
}

"refuses a pull request provider without a pull request": test.#ComponentRender & _stage & {
	parameter: _direct & {promotion: gitops: _gitops & {update: "vela-app", pullRequestProvider: "github", images: [{repoURL: "ghcr.io/example/shop", component: 0}]}}
	expect: error: =~"gitops pullRequestProvider is for pullRequest: set pullRequest true, or leave it out"
}

"refuses a Git provider Kargo doesn't have": test.#ComponentRender & _stage & {
	parameter: _direct & {promotion: gitops: _gitops & {update: "vela-app", pullRequest: true, pullRequestProvider: "gogs", images: [{repoURL: "ghcr.io/example/shop", component: 0}]}}
	expect: error: =~"gogs"
}

"verification by analysis templates, with arguments": test.#ComponentRender & _stage & {
	parameter: _direct & {verification: {
		analysisTemplates: [{name: "smoke"}, {name: "error-rate", kind: "ClusterAnalysisTemplate"}]
		args: [{name: "service", value: "shop"}]
	}}
	expect: output: spec: verification: {
		analysisTemplates: [{name: "smoke", kind: "AnalysisTemplate"}, {name: "error-rate", kind: "ClusterAnalysisTemplate"}]
		args: [{name: "service", value: "shop"}]
	}
}

"project puts the Stage in another Project's namespace": test.#ComponentRender & _stage & {
	parameter: _direct & {project: "shop-staging"}
	expect: output: metadata: namespace: "shop-staging"
}

"refuses a Stage that requests no Freight": test.#ComponentRender & _stage & {
	parameter: requestedFreight: []
	expect: error: =~"requestedFreight"
}

"refuses Freight from stages without naming them": test.#ComponentRender & _stage & {
	parameter: requestedFreight: [{warehouse: "shop", from: "stages"}]
	expect: error: =~"stages"
}

"refuses stages named for Freight taken directly": test.#ComponentRender & _stage & {
	parameter: requestedFreight: [{warehouse: "shop", stages: ["dev"]}]
	expect: error: =~"requested Freight 0 takes it directly from warehouse shop: stages is for from stages"
}

"refuses a promotion that sets two choices": test.#ComponentRender & _stage & {
	parameter: _direct & {promotion: {task: name: "release", gitops: _gitops}}
	expect: error: =~"promotion" & =~"not allowed"
}

"refuses the type field of the earlier promotion shape": test.#ComponentRender & _stage & {
	parameter: _direct & {promotion: {type: "task", task: name: "release"}}
	expect: error: =~"type: field not allowed"
}

"refuses a promotion with no choice": test.#ComponentRender & _stage & {
	parameter: _direct & {promotion: {}}
	expect: error: =~"promotion needs one of gitops, steps or task"
}

"refuses a promotion with no steps": test.#ComponentRender & _stage & {
	parameter: _direct & {promotion: steps: []}
	expect: error: =~"steps"
}

"refuses a step with neither uses nor a task": test.#ComponentRender & _stage & {
	parameter: _direct & {promotion: steps: [{as: "x"}]}
	expect: error: =~"step 0 needs uses or task"
}

"refuses a step with both uses and a task": test.#ComponentRender & _stage & {
	parameter: _direct & {promotion: steps: [{uses: "http", task: name: "deploy"}]}
	expect: error: =~"promotion.steps" & =~"not allowed"
}

"refuses a gitops repository over ssh": test.#ComponentRender & _stage & {
	parameter: _direct & {promotion: gitops: {repoURL: "git@github.com:example/deploy.git", path: "app.yaml", images: [{repoURL: "ghcr.io/example/shop", component: 0}]}}
	expect: error: =~"git@github.com:example/deploy.git"
}

"refuses a vela-app image without its component": test.#ComponentRender & _stage & {
	parameter: _direct & {promotion: gitops: _gitops & {update: "vela-app", images: [{repoURL: "ghcr.io/example/shop"}]}}
	expect: error: =~"component"
}

"refuses a helm-values image without its key": test.#ComponentRender & _stage & {
	parameter: _direct & {promotion: gitops: _gitops & {update: "helm-values", images: [{repoURL: "ghcr.io/example/shop"}]}}
	expect: error: =~"key"
}

"refuses writeBranch with a pull request, which opens its own branch": test.#ComponentRender & _stage & {
	parameter: _direct & {promotion: gitops: _gitops & {update: "vela-app", writeBranch: "env/prod", pullRequest: true, images: [{repoURL: "ghcr.io/example/shop", component: 0}]}}
	expect: error: =~"gitops writeBranch and pullRequest can't go together"
}

// Status, from Stages as Kargo reports them.

_reconciled: [{type: "Reconciling", status: "False"}]

"healthy once Kargo has reconciled it, before any Freight": test.#ComponentStatus & _stage & {
	parameter: _direct
	observed: output: {
		metadata: generation: 1
		status: {
			freightSummary: "0/1 Fulfilled"
			conditions: [
				{type: "Ready", status: "False", reason: "NoFreight", message: "Stage has no current Freight", observedGeneration: 1},
				{type: "Healthy", status: "Unknown", reason: "NoFreight"},
				{type: "Verified", status: "Unknown", reason: "NoFreight"},
			]
		}
	}
	expect: {healthy: true, message: "No Freight yet", details: {freight: "0/1 Fulfilled", ready: "NoFreight"}}
}

"healthy with its Freight healthy and verified, naming it": test.#ComponentStatus & _stage & {
	parameter: _direct
	observed: output: {
		metadata: generation: 2
		status: {
			freightSummary: "f7e3a1c0d9b8"
			health: status: "Healthy"
			lastPromotion: {name: "prod.01j.a1b2c3d", status: phase: "Succeeded"}
			conditions: [
				{type: "Ready", status: "True", reason: "Verified", observedGeneration: 2},
				{type: "Healthy", status: "True", reason: "Healthy"},
				{type: "Verified", status: "True", reason: "Verified"},
			]
		}
	}
	expect: {
		healthy: true
		message: "Freight f7e3a1c0d9b8: healthy, verified"
		details: {freight: "f7e3a1c0d9b8", health: "Healthy", verified: "True", lastPromotion: "Succeeded", ready: "Verified"}
	}
}

"healthy while promoting, saying so": test.#ComponentStatus & _stage & {
	parameter: _direct
	observed: output: {
		metadata: generation: 2
		status: {
			freightSummary: "f7e3a1c0d9b8"
			currentPromotion: name: "prod.01k.d4e5f6a"
			conditions: [
				{type: "Ready", status: "False", reason: "ActivePromotion", message: "Stage has an active Promotion", observedGeneration: 2},
				{type: "Promoting", status: "True", reason: "ActivePromotion", message: "Promotion prod.01k.d4e5f6a is running"},
				{type: "Healthy", status: "Unknown", reason: "ActivePromotion"},
			]
		}
	}
	expect: {healthy: true, message: "Freight f7e3a1c0d9b8: promoting, Promotion prod.01k.d4e5f6a is running", details: promoting: "prod.01k.d4e5f6a"}
}

"healthy when the last promotion failed, which is Kargo's to retry, saying so": test.#ComponentStatus & _stage & {
	parameter: _direct
	observed: output: {
		metadata: generation: 2
		status: {
			freightSummary: "f7e3a1c0d9b8"
			lastPromotion: {name: "prod.01k.d4e5f6a", status: {phase: "Failed", message: "step git-push: authentication required"}}
			conditions: [{type: "Ready", status: "False", reason: "LastPromotionFailed", message: "step git-push: authentication required", observedGeneration: 2}]
		}
	}
	expect: {healthy: true, message: "Freight f7e3a1c0d9b8: last promotion Failed: step git-push: authentication required", details: lastPromotion: "Failed"}
}

"healthy when the deployed app is unhealthy, which is Kargo's verdict to give": test.#ComponentStatus & _stage & {
	parameter: _direct
	observed: output: {
		metadata: generation: 2
		status: {
			freightSummary: "f7e3a1c0d9b8"
			health: {status: "Unhealthy", issues: ["Argo CD Application shop-prod is Degraded"]}
			conditions: [
				{type: "Ready", status: "False", reason: "Unhealthy", message: "Stage is not healthy", observedGeneration: 2},
				{type: "Healthy", status: "False", reason: "Unhealthy", message: "Argo CD Application shop-prod is Degraded"},
				{type: "Verified", status: "False", reason: "VerificationFailed"},
			]
		}
	}
	expect: {
		healthy: true
		message: "Freight f7e3a1c0d9b8: unhealthy: Argo CD Application shop-prod is Degraded, not verified (VerificationFailed)"
		details: {health: "Unhealthy", verified: "False"}
	}
}

"not healthy when Kargo cannot reconcile it, saying why": test.#ComponentStatus & _stage & {
	parameter: _direct
	observed: output: {
		metadata: generation: 2
		status: conditions: [
			{type: "Ready", status: "False", reason: "ReconcileError", message: "warehouse \"shop\" not found", observedGeneration: 2},
			{type: "Reconciling", status: "True", reason: "RetryAfterError"},
		]
	}
	expect: {healthy: false, message: "ReconcileError: warehouse \"shop\" not found"}
}

"not healthy when stalled": test.#ComponentStatus & _stage & {
	parameter: _direct
	observed: output: {
		metadata: generation: 2
		status: conditions: [
			{type: "Ready", status: "False", reason: "Stalled", observedGeneration: 2},
			{type: "Stalled", status: "True", reason: "InvalidSpec", message: "promotion step 2 is invalid"},
		]
	}
	expect: {healthy: false, message: "Stalled: promotion step 2 is invalid"}
}

"not healthy until Kargo has seen its newest spec": test.#ComponentStatus & _stage & {
	parameter: _direct
	observed: output: {
		metadata: generation: 3
		status: {
			freightSummary: "f7e3a1c0d9b8"
			conditions: [{type: "Ready", status: "True", reason: "Verified", observedGeneration: 2}]
		}
	}
	expect: {healthy: false, message: "Waiting for Kargo to reconcile generation 3"}
}

"waiting before Kargo reports": test.#ComponentStatus & _stage & {
	parameter: _direct
	observed: output: status: {}
	expect: {healthy: false, message: "Waiting for Kargo"}
}
