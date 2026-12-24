import (
	"list"
	"strings"
)

pipeline: {
	type:        "component"
	alias:       "Kargo Pipeline"
	description: "A Kargo pipeline in one component: a Warehouse and an ordered chain of Stages taking its Freight, each after the one before unless it names others, sharing one promotion."
	attributes: {
		workload: {
			definition: {apiVersion: "kargo.akuity.io/v1alpha1", kind: "Warehouse"}
			type: "warehouses.kargo.akuity.io"
		}
		status: {
			healthPolicy: #"""
				import "strings"
				_wh: [for c in *context.output.status.conditions | [] if c.type == "Ready" {c}, {status: "Unknown"}][0]
				_st: {
					for st in parameter.stages {
						(st.name): {
							_S: *context.outputs["stage-\(st.name)"] | {}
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
						}
					}
				}
				_bad: [for st in parameter.stages if _st[st.name]._problem != "" {"\(st.name): \(_st[st.name]._problem)"}]
				isHealth: _wh.status == "True" && len(_bad) == 0
				"""#
			customStatus: #"""
				import "strings"
				_wh: [for c in *context.output.status.conditions | [] if c.type == "Ready" {c}, {status: "Unknown"}][0]
				_st: {
					for st in parameter.stages {
						(st.name): {
							_S: *context.outputs["stage-\(st.name)"] | {}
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
						}
					}
				}
				_bad: [for st in parameter.stages if _st[st.name]._problem != "" {"\(st.name): \(_st[st.name]._problem)"}]
				_last: *context.output.status.lastFreightID | ""
				_each: strings.Join([for st in parameter.stages {
					"\(st.name): \([if _st[st.name]._noFreight || _st[st.name]._freight == "" {"no Freight yet"}, _st[st.name]._freight][0])"
				}], ", ")
				message: [
					if _wh.status == "False" {"Warehouse \(*_wh.reason | "NotReady"): \(*_wh.message | "")"},
					if len(_bad) > 0 {_bad[0]},
					if _wh.status != "True" {"Waiting for Kargo"},
					if _last != "" {"Newest Freight \(_last); \(_each)"},
					"No Freight yet; \(_each)",
				][0]
				"""#
			details: #"""
				if context.output.status.lastFreightID != _|_ {lastFreight: context.output.status.lastFreightID}
				for st in parameter.stages if context.outputs["stage-\(st.name)"].status.freightSummary != _|_ {
					(st.name): context.outputs["stage-\(st.name)"].status.freightSummary
				}
				"""#
		}
	}
}

template: {
	let W = parameter.warehouse
	let P = parameter.promotion
	_ns: *parameter.project | context.namespace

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
		kind:       "Warehouse"
		metadata: {name: context.name, namespace: _ns}
		spec: {
			interval:              W.interval
			freightCreationPolicy: W.freightCreation
			if W.freightCreationCriteria != _|_ {freightCreationCriteria: expression: W.freightCreationCriteria}
			subscriptions: [for s in W.subscriptions {
				name: s.name
				if s.image != _|_ {
					image: {
						repoURL:                s.image.repoURL
						imageSelectionStrategy: s.image.strategy
						for k in ["constraint", "allowTagsRegexes", "ignoreTagsRegexes", "platform", "discoveryLimit"] if s.image[k] != _|_ {(k): s.image[k]}
					}
				}
				if s.git != _|_ {
					git: {
						repoURL:                 s.git.repoURL
						commitSelectionStrategy: s.git.strategy
						if s.git.constraint != _|_ {semverConstraint: s.git.constraint}
						for k in ["branch", "includePaths", "excludePaths", "allowTagsRegexes", "ignoreTagsRegexes", "discoveryLimit"] if s.git[k] != _|_ {(k): s.git[k]}
					}
				}
				if s.chart != _|_ {
					chart: {
						repoURL: s.chart.repoURL
						if s.chart.chart != _|_ {name: s.chart.chart}
						if s.chart.constraint != _|_ {semverConstraint: s.chart.constraint}
						if s.chart.discoveryLimit != _|_ {discoveryLimit: s.chart.discoveryLimit}
					}
				}
			}]
		}
	}

	outputs: {
		for i, st in parameter.stages {
			"stage-\(st.name)": {
				let R = st

				// A stage takes Freight from the one before it, unless it names others; the first, or one naming none,
				// takes it straight from the Warehouse.
				let Ups = [if st.after != _|_ {st.after}, if i > 0 {[parameter.stages[i-1].name]}, []][0]
				let Vars = [for v in *parameter.vars | [] {v}, for v in *st.vars | [] {v}]
				apiVersion: "kargo.akuity.io/v1alpha1"
				kind:       "Stage"
				metadata: {name: st.name, namespace: _ns}
				spec: {
					requestedFreight: [{
						origin: {kind: "Warehouse", name: context.name}
						sources: {
							if len(Ups) == 0 {direct: true}
							if len(Ups) > 0 {stages: Ups}
							if R.soakTime != _|_ {requiredSoakTime: R.soakTime}
							if R.availability != _|_ {availabilityStrategy: R.availability}
							if R.autoPromotionSelection != _|_ {autoPromotionOptions: selectionPolicy: R.autoPromotionSelection}
						}
					}]
					if len(Vars) > 0 {vars: Vars}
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
					if st.verification != _|_ {verification: st.verification}
				}
			}
		}
	}

	errs: [
		if len(parameter.stages) == 0 {"stages needs at least one stage"},
		for i, st in parameter.stages if list.Contains([for x in list.Slice(parameter.stages, 0, i) {x.name}], st.name) {
			"stage \(st.name) is listed twice"
		},
		for i, st in parameter.stages if st.after != _|_ for a in st.after if !list.Contains([for x in list.Slice(parameter.stages, 0, i) {x.name}], a) {
			"stage \(st.name) comes after \(a), which is not an earlier stage"
		},
		if len(W.subscriptions) == 0 {"subscriptions needs at least one image, Git repository or chart to watch"},
		for i, s in W.subscriptions if list.Contains([for x in list.Slice(W.subscriptions, 0, i) {x.name}], s.name) {
			"subscription name \(s.name) is used twice"
		},
		for s in W.subscriptions if s.git != _|_ if s.git.repoURL !~ "^https?://" {
			"subscription \(s.name): \(s.git.repoURL) is not an https URL, and Kargo is dropping ssh"
		},
		for s in W.subscriptions if s.chart != _|_ if s.chart.repoURL =~ "^oci://" if s.chart.chart != _|_ {
			"subscription \(s.name): an oci:// repoURL is the chart itself: leave chart unset"
		},
		for s in W.subscriptions if s.chart != _|_ if s.chart.repoURL !~ "^oci://" if s.chart.chart == _|_ {
			"subscription \(s.name): an https chart repository needs chart, the chart's name"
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
		// +usage=The Warehouse, named for the component, whose Freight the stages promote
		// +ui:label=Warehouse
		warehouse: {
			// +usage=What the Warehouse watches for new versions: images, Git repositories or charts. Each new combination of the newest versions it finds is a piece of Freight
			// +ui:label=Subscriptions
			// +ui:oneOf
			// +ui:itemLabel=name
			subscriptions: [...close({
				// +usage=Name of the subscription, unique in the Warehouse. Steps and the freight source find what it found by this name
				// +ui:label=Name
				name: =~"^[a-zA-Z0-9]([-_.a-zA-Z0-9]*[a-zA-Z0-9])?$"
				// +usage=An image repository
				// +ui:label=Image
				image: close({
					// +usage=The image repository, such as ghcr.io/example/shop
					// +ui:label=Repository URL
					// +ui:placeholder=ghcr.io/example/shop
					repoURL: string & !=""
					// +usage=How the newest version is chosen: SemVer, Lexical, Digest (the newest digest of one tag, the constraint) or NewestBuild
					// +ui:label=Strategy
					strategy: *"SemVer" | "Lexical" | "Digest" | "NewestBuild"
					// +usage=Versions to consider: a SemVer range such as ^1.4.0, or with strategy Digest the tag to follow
					// +ui:label=Constraint
					constraint?: string & !=""
					// +usage=Only tags matching one of these regular expressions
					// +ui:advanced
					// +ui:label=Allow Tags
					allowTagsRegexes?: [...string]
					// +usage=Tags matching one of these regular expressions are skipped
					// +ui:advanced
					// +ui:label=Ignore Tags
					ignoreTagsRegexes?: [...string]
					// +usage=The platform of a multi-platform image to pick, such as linux/amd64
					// +ui:advanced
					// +ui:label=Platform
					platform?: =~"^[a-z0-9]+/[a-z0-9]+(/[a-z0-9]+)?$"
					// +usage=How many of the newest versions to list for choosing in the UI. Default: Kargo's, 20
					// +ui:advanced
					// +ui:label=Discovery Limit
					discoveryLimit?: int & >=1 & <=100
				})
			}) | close({
				// +usage=Name of the subscription, unique in the Warehouse. Steps and the freight source find what it found by this name
				// +ui:label=Name
				name: =~"^[a-zA-Z0-9]([-_.a-zA-Z0-9]*[a-zA-Z0-9])?$"
				// +usage=A Git repository over https
				// +ui:label=Git Repository
				git: close({
					// +usage=The Git repository, such as https://github.com/example/deploy.git
					// +ui:label=Repository URL
					// +ui:placeholder=https://github.com/example/deploy.git
					repoURL: string & !=""
					// +usage=How the newest commit is chosen: NewestFromBranch, or by tag with SemVer, Lexical or NewestTag
					// +ui:label=Strategy
					strategy: *"NewestFromBranch" | "SemVer" | "Lexical" | "NewestTag"
					// +usage=Tags to consider, as a SemVer range such as ^1.4.0
					// +ui:label=Constraint
					constraint?: string & !=""
					// +usage=The branch to follow. Default: the repository's default branch
					// +ui:label=Branch
					branch?: string & !=""
					// +usage=Only commits touching these paths make new Freight. Paths, or glob: and regex: patterns
					// +ui:advanced
					// +ui:label=Include Paths
					includePaths?: [...string]
					// +usage=Commits touching only these paths make no new Freight
					// +ui:advanced
					// +ui:label=Exclude Paths
					excludePaths?: [...string]
					// +usage=Only tags matching one of these regular expressions
					// +ui:advanced
					// +ui:label=Allow Tags
					allowTagsRegexes?: [...string]
					// +usage=Tags matching one of these regular expressions are skipped
					// +ui:advanced
					// +ui:label=Ignore Tags
					ignoreTagsRegexes?: [...string]
					// +usage=How many of the newest commits or tags to list for choosing in the UI. Default: Kargo's, 20
					// +ui:advanced
					// +ui:label=Discovery Limit
					discoveryLimit?: int & >=1 & <=100
				})
			}) | close({
				// +usage=Name of the subscription, unique in the Warehouse. Steps and the freight source find what it found by this name
				// +ui:label=Name
				name: =~"^[a-zA-Z0-9]([-_.a-zA-Z0-9]*[a-zA-Z0-9])?$"
				// +usage=A chart repository, or an OCI chart
				// +ui:label=Chart
				chart: close({
					// +usage=The chart repository, such as https://charts.example.com, or the OCI chart itself, such as oci://ghcr.io/example/charts/shop
					// +ui:label=Repository URL
					// +ui:placeholder=https://charts.example.com
					repoURL: string & !=""
					// +usage=With an https repository, the chart's name. Leave it unset for an oci:// repoURL, which is the chart itself
					// +ui:label=Chart
					chart?: string & !=""
					// +usage=Versions to consider, as a SemVer range such as ^1.4.0
					// +ui:label=Constraint
					constraint?: string & !=""
					// +usage=How many of the newest versions to list for choosing in the UI. Default: Kargo's, 20
					// +ui:label=Discovery Limit
					discoveryLimit?: int & >=1 & <=100
				})
			})]
			// +usage=How often to look for new versions, as a duration such as 5m or 1h. A webhook receiver on the Project makes it look at once
			// +ui:label=Interval
			// +ui:type=Duration
			interval: *"5m" | =~"^([0-9]+(\\.[0-9]+)?(ns|us|ms|s|m|h))+$"
			// +usage=Automatic: make Freight as soon as new versions are found. Manual: only list them, for someone to make Freight from in the UI
			// +ui:label=Freight Creation
			freightCreation: *"Automatic" | "Manual"
			// +usage=A Kargo expression that must be true for Freight to be made from what was found, such as imageFrom('ghcr.io/example/shop').Tag == commitFrom('https://github.com/example/app.git').Tag
			// +ui:advanced
			// +ui:label=Freight Creation Criteria
			freightCreationCriteria?: string & !=""
		}
		// +usage=The stages, in order. Each takes Freight from the one before it unless after names others
		// +ui:label=Stages
		// +ui:itemLabel=name
		stages: [...{
			// +usage=Name of the stage, unique in the Project
			// +ui:label=Name
			name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" & =~"^.{1,63}$"
			// +usage=The earlier stages it takes Freight from. Default: the stage before it, or for the first, the Warehouse. Empty: straight from the Warehouse
			// +ui:label=After
			after?: [...string]
			// +usage=How long Freight must have been in each of those stages before this one may take it, as a duration such as 1h
			// +ui:advanced
			// +ui:label=Soak Time
			// +ui:type=Duration
			soakTime?: =~"^([0-9]+(\\.[0-9]+)?(ns|us|ms|s|m|h))+$"
			// +usage=With more than one stage to take from: All, Freight must have been through every one; OneOf, any one will do
			// +ui:advanced
			// +ui:label=Availability
			availability?: "All" | "OneOf"
			// +usage=Which Freight auto-promotion picks: NewestFreight, or MatchUpstream, whatever the stage before has
			// +ui:advanced
			// +ui:label=Auto-Promotion Selection
			autoPromotionSelection?: "NewestFreight" | "MatchUpstream"
			// +usage=Variables for this stage alone, after the pipeline's
			// +ui:advanced
			// +ui:label=Vars
			// +ui:itemLabel=name
			vars?: [...#Var]
			// +usage=Verify Freight once promoted into this stage, by running Argo Rollouts analysis. Needs the Argo Rollouts integration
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
		}]
		// +usage=Variables every stage's promotion reads under vars, by name
		// +ui:label=Vars
		// +ui:itemLabel=name
		vars?: [...#Var]
		// +usage=How Freight is promoted into each stage, where Kargo expressions read the stage as ctx.stage: the gitops preset, Kargo promotion steps as written, or one PromotionTask or ClusterPromotionTask. Leave it unset for a stage that promotes nothing, such as a gate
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
	}
}
