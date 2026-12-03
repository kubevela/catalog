project: {
	type:        "component"
	alias:       "Kargo Project"
	description: "A Kargo Project, the namespace its Warehouses, Stages and Freight live in, with its promotion policies, webhook receivers and links. Named for the Application's namespace by default, which must exist labelled kargo.akuity.io/project: \"true\"."
	attributes: {
		workload: {
			definition: {apiVersion: "kargo.akuity.io/v1alpha1", kind: "Project"}
			type: "projects.kargo.akuity.io"
		}
		status: {
			healthPolicy: #"""
				_ready: [for c in *context.output.status.conditions | [] if c.type == "Ready" {c.status}, "Unknown"][0]
				_config: [if context.outputs.config != _|_ for c in *context.outputs.config.status.conditions | [] if c.type == "Ready" && c.status == "False" {c}]
				isHealth: _ready == "True" && len(_config) == 0
				"""#
			customStatus: #"""
				_ready: [for c in *context.output.status.conditions | [] if c.type == "Ready" {c}, {status: "Unknown"}][0]
				_config: [if context.outputs.config != _|_ for c in *context.outputs.config.status.conditions | [] if c.type == "Ready" && c.status == "False" {c}]
				_stats: *context.output.status.stats | {}
				_w: *_stats.warehouses.count | 0
				_s: *_stats.stages.count | 0
				_h: *_stats.stages.health.healthy | 0
				message: [
					if _ready.status == "False" {"\(*_ready.reason | "NotReady"): \(*_ready.message | "")"},
					for c in _config {"ProjectConfig \(*c.reason | "NotReady"): \(*c.message | "")"},
					if _ready.status == "True" {"Ready: \(_w) warehouse\([if _w == 1 {""}, "s"][0]), \(_s) stage\([if _s == 1 {""}, "s"][0]) (\(_h) healthy)"},
					"Waiting for Kargo",
				][0]
				"""#
			details: #"""
				if context.output.status.stats != _|_ {
					warehouses:    "\(*context.output.status.stats.warehouses.count | 0)"
					stages:        "\(*context.output.status.stats.stages.count | 0)"
					healthyStages: "\(*context.output.status.stats.stages.health.healthy | 0)"
				}
				"""#
		}
	}
}

template: {
	_name: *parameter.name | context.namespace
	_config: [for k in ["promotionPolicies", "webhookReceivers", "freightLinks", "stageLinks"] if parameter[k] != _|_ {k}]

	output: {
		apiVersion: "kargo.akuity.io/v1alpha1"
		kind:       "Project"
		metadata: {
			name: _name
			// A Project named for the Application's namespace adopts it; Kargo would delete it with the Project.
			if _name == context.namespace {
				annotations: "kargo.akuity.io/keep-namespace": "true"
			}
		}
	}

	outputs: {
		if len(_config) > 0 {
			config: {
				apiVersion: "kargo.akuity.io/v1alpha1"
				kind:       "ProjectConfig"
				metadata: {name: _name, namespace: _name}
				spec: {
					if parameter.promotionPolicies != _|_ {
						promotionPolicies: [for p in parameter.promotionPolicies {
							if p.stage != _|_ {stage: p.stage}
							if p.stageSelector != _|_ {stageSelector: p.stageSelector}
							autoPromotionEnabled: p.autoPromotion
						}]
					}
					if parameter.webhookReceivers != _|_ {
						webhookReceivers: [for r in parameter.webhookReceivers {
							name: r.name
							(r.provider): secretRef: name: r.secret
						}]
					}
					if parameter.freightLinks != _|_ {freightLinks: parameter.freightLinks}
					if parameter.stageLinks != _|_ {stageLinks: parameter.stageLinks}
				}
			}
		}
	}

	errs: [
		if parameter.promotionPolicies != _|_ for i, p in parameter.promotionPolicies if (p.stage != _|_) == (p.stageSelector != _|_) {
			"promotion policy \(i) needs exactly one of stage or stageSelector"
		},
	]

	parameter: {
		// +usage=The Project's name, which is also its namespace. Default: the Application's namespace, which must exist labelled kargo.akuity.io/project: "true" and is kept when the Project goes. Another name makes a namespace Kargo deletes with the Project
		// +ui:label=Name
		name?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" & =~"^.{1,63}$"
		// +usage=Stages that promote new Freight on their own as it arrives. Each names one stage, or selects stages by name pattern or labels
		// +ui:label=Promotion Policies
		// +ui:itemLabel=stage
		promotionPolicies?: [...{
			// +usage=The stage it applies to
			// +ui:label=Stage
			stage?: string
			// +usage=The stages it applies to, by name (exact, or with a regex: or glob: prefix) and labels
			// +ui:label=Stage Selector
			stageSelector?: {
				// +usage=Stage name, or a regex: or glob: pattern
				// +ui:label=Name
				name?: string
				// +usage=Labels the stages must have
				// +ui:label=Match Labels
				matchLabels?: [string]: string
				// +usage=Label rules the stages must meet
				// +ui:label=Match Expressions
				// +ui:itemLabel=key
				matchExpressions?: [...{
					// +usage=Label to match
					key: string
					// +usage=How the label is matched
					operator: "In" | "NotIn" | "Exists" | "DoesNotExist"
					// +usage=Values for In and NotIn
					values?: [...string]
				}]
			}
			// +usage=Promote new Freight automatically
			// +ui:label=Auto-Promotion
			autoPromotion: *true | bool
		}]
		// +usage=Endpoints a Git host or registry calls on a push, so Warehouses look for new Freight at once rather than at their interval
		// +ui:label=Webhook Receivers
		// +ui:itemLabel=name
		webhookReceivers?: [...{
			// +usage=Name of the receiver, unique in the Project
			// +ui:label=Name
			name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
			// +usage=Who calls it
			// +ui:label=Provider
			// +ui:optionLabel=github:GitHub
			// +ui:optionLabel=gitlab:GitLab
			// +ui:optionLabel=gitea:Gitea
			// +ui:optionLabel=bitbucket:Bitbucket
			// +ui:optionLabel=dockerhub:Docker Hub
			// +ui:optionLabel=quay:Quay
			// +ui:optionLabel=harbor:Harbor
			// +ui:optionLabel=artifactory:Artifactory
			// +ui:optionLabel=azure:Azure Container Registry
			provider: "github" | "gitlab" | "gitea" | "bitbucket" | "dockerhub" | "quay" | "harbor" | "artifactory" | "azure"
			// +usage=Secret in the Project's namespace holding the receiver's token, under the key the provider's guide in Kargo's docs gives
			// +ui:label=Secret
			// +ui:type=SecretSelect
			secret: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
		}]
		// +usage=Links Kargo's UI shows on each piece of Freight
		// +ui:label=Freight Links
		// +ui:itemLabel=title
		freightLinks?: [...{
			// +usage=Text of the link
			// +ui:label=Title
			title: string & !=""
			// +usage=Where it goes. May hold Kargo expressions over the Freight or Stage
			// +ui:label=URL
			url: string & !=""
			// +usage=Tooltip text
			// +ui:label=Description
			description?: string
			// +usage=A Kargo expression; the link shows only where it is true
			// +ui:label=If
			if?: string
		}]
		// +usage=Links Kargo's UI shows on each stage
		// +ui:label=Stage Links
		// +ui:itemLabel=title
		stageLinks?: [...{
			// +usage=Text of the link
			// +ui:label=Title
			title: string & !=""
			// +usage=Where it goes. May hold Kargo expressions over the Freight or Stage
			// +ui:label=URL
			url: string & !=""
			// +usage=Tooltip text
			// +ui:label=Description
			description?: string
			// +usage=A Kargo expression; the link shows only where it is true
			// +ui:label=If
			if?: string
		}]
	}
}
