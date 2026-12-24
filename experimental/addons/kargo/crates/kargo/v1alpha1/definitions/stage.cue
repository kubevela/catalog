import (
	"strings"
)

stage: {
	type:        "component"
	alias:       "Kargo Stage"
	description: "A Kargo Stage, which takes Freight from a Warehouse or from earlier stages and promotes it by steps, a PromotionTask or the gitops preset. Healthy once Kargo has reconciled it; the Freight, its health, verification and the last promotion are in the message."
	attributes: {
		workload: {
			definition: {apiVersion: "kargo.akuity.io/v1alpha1", kind: "Stage"}
			type: "stages.kargo.akuity.io"
		}
		status: {
			healthPolicy: #"""
				import "strings"
				_S: context.output
				_conds: *_S.status.conditions | []
				_cond: {for c in _conds {(c.type): c}}
				_ready: *_cond.Ready | {status: "Unknown"}
				_gen: [if _S.metadata.generation != _|_ {_S.metadata.generation}, 0][0]
				_seen: [if _ready.observedGeneration != _|_ {_ready.observedGeneration}, _gen][0]
				_stalled: *_cond.Stalled | {status: "Unknown"}
				_problem: [
					if len(_conds) == 0 {"Waiting for Kargo"},
					if _seen < _gen {"Waiting for Kargo to reconcile generation \(_gen)"},
					if _stalled.status == "True" {"Stalled: \([if _stalled.message != _|_ {_stalled.message}, if _stalled.reason != _|_ {_stalled.reason}, ""][0])"},
					if _ready.status == "False" && (*_ready.reason | "") == "ReconcileError" {"ReconcileError: \(*_ready.message | "")"},
					"",
				][0]
				_freight: *_S.status.freightSummary | ""
				_health: *_S.status.health | {}
				_verified: *_cond.Verified | {status: "Unknown"}
				_promoting: *_cond.Promoting | {status: "Unknown"}
				_last: *_S.status.lastPromotion.status | {}
				_parts: [
					if (*_health.status | "") == "Healthy" {"healthy"},
					if (*_health.status | "") == "Progressing" {"progressing"},
					if (*_health.status | "") == "Unhealthy" {"unhealthy: \(strings.Join(*_health.issues | [], "; "))"},
					if _verified.status == "True" {"verified"},
					if _verified.status == "False" {"not verified (\(*_verified.reason | ""))"},
				]
				_state: [
					if _promoting.status == "True" {": promoting, \(*_promoting.message | "")"},
					if (*_last.phase | "") =~ "^(Failed|Errored|Aborted)$" {": last promotion \(_last.phase): \(*_last.message | "")"},
					if len(_parts) > 0 {": \(strings.Join(_parts, ", "))"},
					"",
				][0]
				_noFreight: (*_ready.reason | "") == "NoFreight"
				isHealth: _problem == ""
				"""#
			customStatus: #"""
				import "strings"
				_S: context.output
				_conds: *_S.status.conditions | []
				_cond: {for c in _conds {(c.type): c}}
				_ready: *_cond.Ready | {status: "Unknown"}
				_gen: [if _S.metadata.generation != _|_ {_S.metadata.generation}, 0][0]
				_seen: [if _ready.observedGeneration != _|_ {_ready.observedGeneration}, _gen][0]
				_stalled: *_cond.Stalled | {status: "Unknown"}
				_problem: [
					if len(_conds) == 0 {"Waiting for Kargo"},
					if _seen < _gen {"Waiting for Kargo to reconcile generation \(_gen)"},
					if _stalled.status == "True" {"Stalled: \([if _stalled.message != _|_ {_stalled.message}, if _stalled.reason != _|_ {_stalled.reason}, ""][0])"},
					if _ready.status == "False" && (*_ready.reason | "") == "ReconcileError" {"ReconcileError: \(*_ready.message | "")"},
					"",
				][0]
				_freight: *_S.status.freightSummary | ""
				_health: *_S.status.health | {}
				_verified: *_cond.Verified | {status: "Unknown"}
				_promoting: *_cond.Promoting | {status: "Unknown"}
				_last: *_S.status.lastPromotion.status | {}
				_parts: [
					if (*_health.status | "") == "Healthy" {"healthy"},
					if (*_health.status | "") == "Progressing" {"progressing"},
					if (*_health.status | "") == "Unhealthy" {"unhealthy: \(strings.Join(*_health.issues | [], "; "))"},
					if _verified.status == "True" {"verified"},
					if _verified.status == "False" {"not verified (\(*_verified.reason | ""))"},
				]
				_state: [
					if _promoting.status == "True" {": promoting, \(*_promoting.message | "")"},
					if (*_last.phase | "") =~ "^(Failed|Errored|Aborted)$" {": last promotion \(_last.phase): \(*_last.message | "")"},
					if len(_parts) > 0 {": \(strings.Join(_parts, ", "))"},
					"",
				][0]
				_noFreight: (*_ready.reason | "") == "NoFreight"
				message: [
					if _problem != "" {_problem},
					if _noFreight {"No Freight yet"},
					"Freight \(_freight)\(_state)",
				][0]
				"""#
			details: #"""
				import "strings"
				$S: context.output
				$conds: *$S.status.conditions | []
				$cond: {for c in $conds {(c.type): c}}
				$ready: *$cond.Ready | {status: "Unknown"}
				$gen: [if $S.metadata.generation != _|_ {$S.metadata.generation}, 0][0]
				$seen: [if $ready.observedGeneration != _|_ {$ready.observedGeneration}, $gen][0]
				$stalled: *$cond.Stalled | {status: "Unknown"}
				$problem: [
					if len($conds) == 0 {"Waiting for Kargo"},
					if $seen < $gen {"Waiting for Kargo to reconcile generation \($gen)"},
					if $stalled.status == "True" {"Stalled: \([if $stalled.message != _|_ {$stalled.message}, if $stalled.reason != _|_ {$stalled.reason}, ""][0])"},
					if $ready.status == "False" && (*$ready.reason | "") == "ReconcileError" {"ReconcileError: \(*$ready.message | "")"},
					"",
				][0]
				$freight: *$S.status.freightSummary | ""
				$health: *$S.status.health | {}
				$verified: *$cond.Verified | {status: "Unknown"}
				$promoting: *$cond.Promoting | {status: "Unknown"}
				$last: *$S.status.lastPromotion.status | {}
				$parts: [
					if (*$health.status | "") == "Healthy" {"healthy"},
					if (*$health.status | "") == "Progressing" {"progressing"},
					if (*$health.status | "") == "Unhealthy" {"unhealthy: \(strings.Join(*$health.issues | [], "; "))"},
					if $verified.status == "True" {"verified"},
					if $verified.status == "False" {"not verified (\(*$verified.reason | ""))"},
				]
				$state: [
					if $promoting.status == "True" {": promoting, \(*$promoting.message | "")"},
					if (*$last.phase | "") =~ "^(Failed|Errored|Aborted)$" {": last promotion \($last.phase): \(*$last.message | "")"},
					if len($parts) > 0 {": \(strings.Join($parts, ", "))"},
					"",
				][0]
				$noFreight: (*$ready.reason | "") == "NoFreight"
				if $freight != "" {freight: $freight}
				if $health.status != _|_ {health: $health.status}
				if $verified.status != "Unknown" {verified: $verified.status}
				if $last.phase != _|_ {lastPromotion: $last.phase}
				if $ready.reason != _|_ {ready: $ready.reason}
				if $promoting.status == "True" if $S.status.currentPromotion.name != _|_ {promoting: $S.status.currentPromotion.name}
				"""#
		}
	}
}

template: {
	let P = parameter.promotion

	_gitops: [
		if P.gitops != _|_ {
			let G = P.gitops
			let Src = "./src"
			let File = "\(Src)/\(strings.TrimPrefix(G.path, "/"))"
			let Expr = {
				#repo:  string
				#value: string
				let F = "imageFrom(\"\(#repo)\")"
				out: [
					if #value == "Tag" {"${{ \(F).Tag }}"},
					if #value == "Digest" {"${{ \(F).Digest }}"},
					"${{ \(F).RepoURL }}:${{ \(F).Tag }}",
				][0]
			}
			[{
				uses: "git-clone"
				config: {repoURL: G.repoURL, checkout: [{branch: G.branch, path: Src}]}
			}, {
				if G.update == "kustomize" {
					uses: "kustomize-set-image"
					as:   "update"
					config: {
						path: File
						images: [for i in G.images {
							let V = [if i.value != _|_ {i.value}, "Tag"][0]
							image: i.repoURL
							if V == "Digest" {digest: (Expr & {#repo: i.repoURL, #value: "Digest"}).out}
							if V != "Digest" {tag: (Expr & {#repo: i.repoURL, #value: "Tag"}).out}
						}]
					}
				}
				if G.update != "kustomize" {
					uses: "yaml-update"
					as:   "update"
					config: {
						path: File
						updates: [for i in G.images {
							if G.update == "vela-app" {key: "spec.components.\(*i.component | 0).properties.\(i.property)"}
							if G.update == "helm-values" {key: *i.key | ""}
							value: (Expr & {#repo: i.repoURL, #value: [if i.value != _|_ {i.value}, ""][0]}).out
						}]
					}
				}
			}, {
				uses: "git-commit"
				as:   "commit"
				config: {path: Src, message: *G.commitMessage | "${{ outputs.update.commitMessage }}"}
			}, {
				uses: "git-push"
				as:   "push"
				config: {
					path: Src
					// Each promotion pushes the branch it cloned plus this Stage's change, so the Stage's own branch is
					// replaced, not appended to.
					if G.writeBranch != _|_ {targetBranch: G.writeBranch, force: true}
					if G.pullRequest {generateTargetBranch: true}
				}
			},
				if G.pullRequest {
					uses: "git-open-pr"
					as:   "openPR"
					config: {
						repoURL:      G.repoURL
						sourceBranch: "${{ outputs.push.branch }}"
						targetBranch: G.branch
						if G.pullRequestProvider != _|_ {provider: G.pullRequestProvider}
					}
				},
				if G.pullRequest {
					uses: "git-wait-for-pr"
					as:   "waitForPR"
					config: {
						repoURL:  G.repoURL
						prNumber: "${{ outputs.openPR.pr.id }}"
						if G.pullRequestProvider != _|_ {provider: G.pullRequestProvider}
					}
				},
				if G.argoCDApp != _|_ {
					uses: "argocd-update"
					config: apps: [{
						name: G.argoCDApp
						if G.argoCDNamespace != _|_ {namespace: G.argoCDNamespace}
						// Pinned only on the stage's own branch: on a shared one, later commits move Argo CD past this
						// stage's, and Kargo reads a pinned Application that has moved on as unhealthy.
						if G.writeBranch != _|_ {
							sources: [{repoURL: G.repoURL, desiredRevision: "${{ outputs.commit.commit }}", updateTargetRevision: false}]
						}
					}]
				},
			]
		},
		[],
	][0]

	output: {
		apiVersion: "kargo.akuity.io/v1alpha1"
		kind:       "Stage"
		metadata: {
			name:      context.name
			namespace: *parameter.project | context.namespace
		}
		spec: {
			requestedFreight: [for r in parameter.requestedFreight {
				let R = r
				let Ups = [if r.from == "stages" {*r.stages | []}, []][0]
				origin: {kind: "Warehouse", name: r.warehouse}
				sources: {
					if len(Ups) == 0 {direct: true}
					if len(Ups) > 0 {stages: Ups}
					if R.soakTime != _|_ {requiredSoakTime: R.soakTime}
					if R.availability != _|_ {availabilityStrategy: R.availability}
					if R.autoPromotionSelection != _|_ {autoPromotionOptions: selectionPolicy: R.autoPromotionSelection}
				}
			}]
			if parameter.vars != _|_ {vars: parameter.vars}
			if P != _|_ {
				promotionTemplate: spec: steps: [
					if P.steps != _|_ for s in P.steps {
						if s.uses != _|_ {uses: s.uses}
						if s.task != _|_ {task: {name: s.task.name, kind: s.task.kind}}
						for k in ["as", "if", "continueOnError", "retry", "vars", "config"] if s[k] != _|_ {(k): s[k]}
					},
					if P.task != _|_ {
						task: {name: P.task.name, kind: P.task.kind}
						if P.task.vars != _|_ {vars: P.task.vars}
					},
					for s in _gitops {s},
				]
			}
			if parameter.verification != _|_ {verification: parameter.verification}
		}
	}

	errs: [
		if len(parameter.requestedFreight) == 0 {"requestedFreight needs at least one Warehouse to take Freight from"},
		for i, r in parameter.requestedFreight if r.from == "stages" if len(*r.stages | []) == 0 {
			"requested Freight \(i) from stages needs stages, the stages to take it from"
		},
		for i, r in parameter.requestedFreight if r.from == "warehouse" if r.stages != _|_ {
			"requested Freight \(i) takes it directly from warehouse \(r.warehouse): stages is for from stages"
		},
		if P != _|_ if P.gitops == _|_ && P.steps == _|_ && P.task == _|_ {"promotion needs one of gitops, steps or task"},
		if P != _|_ if P.steps != _|_ if len(P.steps) == 0 {"promotion steps needs at least one step"},
		if P != _|_ if P.steps != _|_ for i, s in P.steps if s.uses == _|_ && s.task == _|_ {"step \(i) needs uses or task"},
		if P != _|_ if P.gitops != _|_ if P.gitops.repoURL !~ "^https?://" {
			"gitops repoURL \(P.gitops.repoURL) is not an https URL, and Kargo is dropping ssh"
		},
		if P != _|_ if P.gitops != _|_ if P.gitops.writeBranch != _|_ if P.gitops.pullRequest {
			"gitops writeBranch and pullRequest can't go together: a pull request opens a branch of its own"
		},
		if P != _|_ if P.gitops != _|_ if P.gitops.pullRequestProvider != _|_ if !P.gitops.pullRequest {
			"gitops pullRequestProvider is for pullRequest: set pullRequest true, or leave it out"
		},
		if P != _|_ if P.gitops != _|_ for i, im in P.gitops.images if P.gitops.update == "vela-app" if im.component == _|_ {
			"gitops image \(i): update vela-app needs component, the index of the component to write to"
		},
		if P != _|_ if P.gitops != _|_ for i, im in P.gitops.images if P.gitops.update == "helm-values" if im.key == _|_ {
			"gitops image \(i): update helm-values needs key, where in the file to write"
		},
	]

	// The fields every promotion step takes beside uses or task.
	#Step: {
		// +usage=Alias later steps read this step's outputs by, under outputs
		// +ui:label=As
		as?: =~"^[a-zA-Z_][a-zA-Z0-9_]*$"
		// +usage=A Kargo expression; the step runs only where it is true
		// +ui:advanced
		// +ui:label=If
		if?: string
		// +usage=Carry on to the next step if this one fails
		// +ui:advanced
		// +ui:label=Continue on Error
		continueOnError?: bool
		// +usage=How long, and how many failures in a row, before the step is given up on
		// +ui:advanced
		// +ui:label=Retry
		retry?: {
			// +usage=Give up after this long, as a duration such as 5m
			// +ui:label=Timeout
			// +ui:type=Duration
			timeout?: =~"^([0-9]+(\\.[0-9]+)?(ns|us|ms|s|m|h))+$"
			// +usage=Give up after this many failures in a row
			// +ui:label=Error Threshold
			errorThreshold?: int & >=1
		}
		// +usage=Variables for this step alone
		// +ui:label=Vars
		// +ui:itemLabel=name
		vars?: [...#Var]
		// +usage=The step's configuration, in the shape its reference gives. Values may be Kargo expressions
		// +ui:type=YAML
		// +ui:label=Config
		config?: {...}
	}
	#Var: {
		// +usage=Name of the variable
		// +ui:label=Name
		name: =~"^[a-zA-Z_][a-zA-Z0-9_]*$"
		// +usage=Its value. May be a Kargo expression
		// +ui:label=Value
		value: string
	}

	parameter: {
		// +usage=The Project it belongs to, by name. Default: the Project named for the Application's namespace
		// +ui:label=Project
		project?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" & =~"^.{1,63}$"
		// +usage=Where the stage takes Freight from: one entry per Warehouse whose Freight it promotes
		// +ui:label=Requested Freight
		// +ui:itemLabel=warehouse
		requestedFreight: [...{
			// +usage=The Warehouse the Freight comes from: a warehouse or pipeline component's name
			// +ui:label=Warehouse
			// +ui:type=ComponentSelect
			warehouse: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" & =~"^.{1,63}$"
			// +usage=warehouse: straight from the Warehouse. stages: once it has been through the stages named
			// +ui:label=From
			// +ui:optionLabel=warehouse:The Warehouse
			// +ui:optionLabel=stages:Earlier stages
			from: *"warehouse" | "stages"
			// +usage=With from stages: the stages it must have been through
			// +ui:label=Stages
			// +ui:showWhen=from == "stages"
			stages?: [...string]
			// +usage=How long Freight must have been in each of those stages before this one may take it, as a duration such as 1h
			// +ui:label=Soak Time
			// +ui:type=Duration
			// +ui:showWhen=from == "stages"
			soakTime?: =~"^([0-9]+(\\.[0-9]+)?(ns|us|ms|s|m|h))+$"
			// +usage=With more than one stage to take from: All, Freight must have been through every one; OneOf, any one will do
			// +ui:label=Availability
			// +ui:showWhen=from == "stages"
			availability?: "All" | "OneOf"
			// +usage=Which Freight auto-promotion picks: NewestFreight, or MatchUpstream, whatever the stage before has
			// +ui:label=Auto-Promotion Selection
			// +ui:showWhen=from == "stages"
			autoPromotionSelection?: "NewestFreight" | "MatchUpstream"
		}]
		// +usage=Variables the promotion's steps read under vars, by name
		// +ui:label=Vars
		// +ui:itemLabel=name
		vars?: [...#Var]
		// +usage=How Freight is promoted into the stage: the gitops preset, Kargo promotion steps as written, or one PromotionTask or ClusterPromotionTask. Leave it unset for a stage that promotes nothing, such as a gate
		// +ui:label=Promotion
		// +ui:oneOf
		promotion?: close({
			// +usage=Write the Freight's images into a file in a Git repository over https, commit and push, then have Argo CD sync it
			// +ui:label=GitOps
			gitops: {
				// +usage=The Git repository, over https. Kargo pushes with the kargo-credentials Config made for it in the Project
				// +ui:label=Repository URL
				// +ui:placeholder=https://github.com/example/deploy.git
				repoURL: string & !=""
				// +usage=Branch to clone and change
				// +ui:label=Branch
				branch: *"main" | string & !=""
				// +usage=The file to change, or with update kustomize the directory of the kustomization, from the repository's root
				// +ui:label=Path
				path: string & !=""
				// +usage=How images are written: kustomize edit set image in path, into a component property of the KubeVela Application in path, or into a key of the Helm values file in path
				// +ui:label=Update
				// +ui:optionLabel=kustomize:Kustomize image
				// +ui:optionLabel=vela-app:KubeVela Application property
				// +ui:optionLabel=helm-values:Helm values key
				update: *"kustomize" | "vela-app" | "helm-values"
				// +usage=The Freight's images to write
				// +ui:label=Images
				// +ui:itemLabel=repoURL
				images: [...{
					// +usage=The image repository, as a Warehouse subscribes to it
					// +ui:label=Repository URL
					repoURL: string & !=""
					// +usage=What to write: Tag, Digest, or with vela-app and helm-values unset, the reference, repository and tag. kustomize writes the tag unless Digest
					// +ui:label=Value
					value?: "Tag" | "Digest"
					// +usage=The index of the component in the Application's spec.components
					// +ui:label=Component
					// +ui:showWhen=../update == "vela-app"
					component?: int & >=0
					// +usage=The component's property to write
					// +ui:label=Property
					// +ui:showWhen=../update == "vela-app"
					property: *"image" | string & !=""
					// +usage=The key to write, dotted, such as image.tag
					// +ui:label=Key
					// +ui:showWhen=../update == "helm-values"
					key?: string & !=""
				}]
				// +usage=Push to this branch instead, the stage's own, replaced on each promotion with the cloned branch plus the change. Argo CD then tracks that branch
				// +ui:advanced
				// +ui:label=Write Branch
				writeBranch?: string & !=""
				// +usage=Push to a branch of its own and open a pull request into branch, then wait for it to merge
				// +ui:label=Pull Request
				pullRequest: *false | bool
				// +usage=The Git host's kind, for the pull request. Default: Kargo guesses it from the repository's host name, so a host named otherwise, such as a Gitea at git.example.com, needs it
				// +ui:advanced
				// +ui:label=Pull Request Provider
				// +ui:showWhen=pullRequest
				// +ui:optionLabel=azure:Azure DevOps
				// +ui:optionLabel=bitbucket:Bitbucket
				// +ui:optionLabel=gitea:Gitea
				// +ui:optionLabel=github:GitHub
				// +ui:optionLabel=gitlab:GitLab
				pullRequestProvider?: "azure" | "bitbucket" | "gitea" | "github" | "gitlab"
				// +usage=Commit message. Default: one describing the change
				// +ui:advanced
				// +ui:label=Commit Message
				commitMessage?: string & !=""
				// +usage=Argo CD Application to sync after the push, and whose health the stage then reports. With writeBranch, the stage is healthy only once it runs the stage's commit. It needs the authorized-stage trait naming this stage
				// +ui:label=Argo CD Application
				argoCDApp?: string & !=""
				// +usage=Namespace of that Application. Default: the one the kargo addon's argoCDNamespace gives
				// +ui:advanced
				// +ui:label=Argo CD Namespace
				argoCDNamespace?: string & !=""
			}
		}) | close({
			// +usage=Kargo promotion steps, run in order
			// +ui:label=Steps
			// +ui:oneOf
			// +ui:itemLabel=as
			steps: [...close({
				// +usage=The step to run, such as git-clone, yaml-update, git-push, argocd-update or http. Kargo's promotion steps reference lists them
				// +ui:label=Step
				// +ui:order=0
				// +ui:docs=https://docs.kargo.io/user-guide/reference-docs/promotion-steps/
				uses: string & !=""
				#Step
			}) | close({
				// +usage=A PromotionTask or ClusterPromotionTask, run as one step
				// +ui:label=Task
				// +ui:order=0
				task: {
					// +usage=Name of the task
					// +ui:label=Name
					name: string & !=""
					// +usage=PromotionTask, in the Project, or ClusterPromotionTask
					// +ui:label=Kind
					kind: *"PromotionTask" | "ClusterPromotionTask"
				}
				#Step
			})]
		}) | close({
			// +usage=One PromotionTask or ClusterPromotionTask, with its vars
			// +ui:label=Task
			task: {
				// +usage=Name of the task
				// +ui:label=Name
				name: string & !=""
				// +usage=PromotionTask, in the Project, or ClusterPromotionTask
				// +ui:label=Kind
				kind: *"PromotionTask" | "ClusterPromotionTask"
				// +usage=Values for the task's vars
				// +ui:label=Vars
				// +ui:itemLabel=name
				vars?: [...#Var]
			}
		})
		// +usage=Verify Freight once promoted, by running Argo Rollouts analysis. Needs the Argo Rollouts integration
		// +ui:label=Verification
		verification?: {
			// +usage=The analysis to run
			// +ui:label=Analysis Templates
			// +ui:itemLabel=name
			analysisTemplates: [...{
				// +usage=Name of the template
				// +ui:label=Name
				name: string & !=""
				// +usage=AnalysisTemplate, in the Project, or ClusterAnalysisTemplate
				// +ui:label=Kind
				kind: *"AnalysisTemplate" | "ClusterAnalysisTemplate"
			}]
			// +usage=Arguments for the templates
			// +ui:label=Args
			// +ui:itemLabel=name
			args?: [...{
				// +usage=Name of the argument, as the template declares it
				// +ui:label=Name
				name: string & !=""
				// +usage=Its value
				// +ui:label=Value
				value: string
			}]
		}
	}
}
