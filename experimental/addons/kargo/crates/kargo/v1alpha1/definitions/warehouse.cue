import (
	"list"
	"strings"
)

warehouse: {
	type:        "component"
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
				if s.type == "image" {
					image: {
						repoURL:                s.repoURL
						imageSelectionStrategy: *s.strategy | "SemVer"
						if s.constraint != _|_ {constraint: s.constraint}
						for k in ["allowTagsRegexes", "ignoreTagsRegexes", "platform", "discoveryLimit"] if s[k] != _|_ {(k): s[k]}
					}
				}
				if s.type == "git" {
					git: {
						repoURL:                 s.repoURL
						commitSelectionStrategy: *s.strategy | "NewestFromBranch"
						if s.constraint != _|_ {semverConstraint: s.constraint}
						for k in ["branch", "includePaths", "excludePaths", "allowTagsRegexes", "ignoreTagsRegexes", "discoveryLimit"] if s[k] != _|_ {(k): s[k]}
					}
				}
				if s.type == "chart" {
					chart: {
						repoURL: s.repoURL
						if s.chart != _|_ {name: s.chart}
						if s.constraint != _|_ {semverConstraint: s.constraint}
						if s.discoveryLimit != _|_ {discoveryLimit: s.discoveryLimit}
					}
				}
			}]
		}
	}

	// The subscription fields each type takes, beyond name, type and repoURL.
	_fieldTypes: {
		strategy: ["image", "git"]
		allowTagsRegexes: ["image", "git"]
		ignoreTagsRegexes: ["image", "git"]
		discoveryLimit: ["image", "git", "chart"]
		platform: ["image"]
		branch: ["git"]
		includePaths: ["git"]
		excludePaths: ["git"]
		chart: ["chart"]
	}
	_strategies: {
		image: ["SemVer", "Lexical", "Digest", "NewestBuild"]
		git: ["NewestFromBranch", "SemVer", "Lexical", "NewestTag"]
		chart: []
	}

	errs: [
		if len(W.subscriptions) == 0 {"subscriptions needs at least one image, Git repository or chart to watch"},
		for i, s in W.subscriptions if list.Contains([for x in list.Slice(W.subscriptions, 0, i) {x.name}], s.name) {
			"subscription name \(s.name) is used twice"
		},
		for s in W.subscriptions for k, types in _fieldTypes if s[k] != _|_ if !list.Contains(types, s.type) {
			"subscription \(s.name) is \([if s.type == "image" {"an"}, "a"][0]) \(s.type) subscription: \(k) is for \(strings.Join(types, " and "))"
		},
		for s in W.subscriptions if s.strategy != _|_ if !list.Contains(_strategies[s.type], s.strategy) {
			"subscription \(s.name) is \([if s.type == "image" {"an"}, "a"][0]) \(s.type) subscription: strategy \(s.strategy) is not one of \(strings.Join(_strategies[s.type], ", "))"
		},
		for s in W.subscriptions if s.type == "git" if s.repoURL !~ "^https?://" {
			"subscription \(s.name): \(s.repoURL) is not an https URL, and Kargo is dropping ssh"
		},
		for s in W.subscriptions if s.type == "chart" if s.repoURL =~ "^oci://" if s.chart != _|_ {
			"subscription \(s.name): an oci:// repoURL is the chart itself: leave chart unset"
		},
		for s in W.subscriptions if s.type == "chart" if s.repoURL !~ "^oci://" if s.chart == _|_ {
			"subscription \(s.name): an https chart repository needs chart, the chart's name"
		},
	]

	parameter: {
		// +usage=The Project it belongs to, by name. Default: the Project named for the Application's namespace
		// +ui:label=Project
		project?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" & =~"^.{1,63}$"
		// +usage=What the Warehouse watches for new versions: images, Git repositories or charts. Each new combination of the newest versions it finds is a piece of Freight
		// +ui:label=Subscriptions
		subscriptions: [...{
			// +usage=Name of the subscription, unique in the Warehouse. Steps and the freight source find what it found by this name
			// +ui:label=Name
			name: =~"^[a-zA-Z0-9]([-_.a-zA-Z0-9]*[a-zA-Z0-9])?$"
			// +usage=What it watches: image (an image repository), git (a Git repository over https) or chart (a chart repository, or an OCI chart)
			// +ui:label=Type
			type: *"image" | "git" | "chart"
			// +usage=The image repository, such as ghcr.io/example/shop; the Git repository, such as https://github.com/example/deploy.git; or the chart repository, such as https://charts.example.com, or OCI chart, such as oci://ghcr.io/example/charts/shop
			// +ui:label=Repository URL
			repoURL: string & !=""
			// +usage=How the newest version is chosen. image: SemVer (default), Lexical, Digest (the newest digest of one tag, the constraint) or NewestBuild. git: NewestFromBranch (default), SemVer, Lexical or NewestTag (tags)
			// +ui:label=Strategy
			strategy?: "SemVer" | "Lexical" | "Digest" | "NewestBuild" | "NewestFromBranch" | "NewestTag"
			// +usage=Versions to consider: a SemVer range such as ^1.4.0, or with strategy Digest the tag to follow
			// +ui:label=Constraint
			constraint?: string & !=""
			// +usage=For image and git: only tags matching one of these regular expressions
			// +ui:label=Allow Tags
			allowTagsRegexes?: [...string]
			// +usage=For image and git: tags matching one of these regular expressions are skipped
			// +ui:label=Ignore Tags
			ignoreTagsRegexes?: [...string]
			// +usage=For image: the platform of a multi-platform image to pick, such as linux/amd64
			// +ui:label=Platform
			platform?: =~"^[a-z0-9]+/[a-z0-9]+(/[a-z0-9]+)?$"
			// +usage=For git: the branch to follow. Default: the repository's default branch
			// +ui:label=Branch
			branch?: string & !=""
			// +usage=For git: only commits touching these paths make new Freight. Paths, or glob: and regex: patterns
			// +ui:label=Include Paths
			includePaths?: [...string]
			// +usage=For git: commits touching only these paths make no new Freight
			// +ui:label=Exclude Paths
			excludePaths?: [...string]
			// +usage=For chart, with an https repository: the chart's name. Leave it unset for an oci:// repoURL, which is the chart itself
			// +ui:label=Chart
			chart?: string & !=""
			// +usage=How many of the newest versions to list for choosing in the UI. Default: Kargo's, 20
			// +ui:label=Discovery Limit
			discoveryLimit?: int & >=1 & <=100
		}]
		// +usage=How often to look for new versions, as a duration such as 5m or 1h. A webhook receiver on the Project makes it look at once
		// +ui:label=Interval
		interval: *"5m0s" | =~"^([0-9]+(\\.[0-9]+)?(ns|us|ms|s|m|h))+$"
		// +usage=Automatic: make Freight as soon as new versions are found. Manual: only list them, for someone to make Freight from in the UI
		// +ui:label=Freight Creation
		freightCreation: *"Automatic" | "Manual"
		// +usage=A Kargo expression that must be true for Freight to be made from what was found, such as imageFrom('ghcr.io/example/shop').Tag == commitFrom('https://github.com/example/app.git').Tag
		// +ui:advanced
		// +ui:label=Freight Creation Criteria
		freightCreationCriteria?: string & !=""
	}
}
