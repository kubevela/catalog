import (
	"list"
)

warehouse: {
	type:        "component"
	alias:       "Kargo Warehouse"
	description: "A Kargo Warehouse, which watches image repositories, Git repositories and charts for new versions, and makes Freight of each new set it finds for Stages to promote."
	attributes: {
		workload: {
			definition: {apiVersion: "kargo.akuity.io/v1alpha1", kind: "Warehouse"}
			type: "warehouses.kargo.akuity.io"
		}
		status: {
			healthPolicy: #"""
				_ready: [for c in *context.output.status.conditions | [] if c.type == "Ready" {c.status}, "Unknown"][0]
				isHealth: _ready == "True"
				"""#
			customStatus: #"""
				_ready: [for c in *context.output.status.conditions | [] if c.type == "Ready" {c}, {status: "Unknown"}][0]
				_last: *context.output.status.lastFreightID | ""
				message: [
					if _ready.status == "False" {"\(*_ready.reason | "NotReady"): \(*_ready.message | "")"},
					if _ready.status == "True" && _last != "" {"Ready, newest Freight \(_last)"},
					if _ready.status == "True" {"Ready, no Freight yet"},
					"Waiting for Kargo",
				][0]
				"""#
			details: #"""
				_found: *context.output.status.discoveredArtifacts | {}
				if context.output.status.lastFreightID != _|_ {lastFreight: context.output.status.lastFreightID}
				for k in ["images", "commits", "charts"] if _found[k] != _|_ {
					(k): "\(len([for a in _found[k] for r in *a.references | a.versions | a.commits | a.tags | [] {r}]))"
				}
				"""#
		}
	}
}

template: {
	let W = parameter

	output: {
		apiVersion: "kargo.akuity.io/v1alpha1"
		kind:       "Warehouse"
		metadata: {
			name:      context.name
			namespace: *parameter.project | context.namespace
		}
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

	errs: [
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
	]

	parameter: {
		// +usage=The Project it belongs to, by name. Default: the Project named for the Application's namespace
		// +ui:label=Project
		project?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" & =~"^.{1,63}$"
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
}
