parameter: {
	// +usage=Dapr version, exact, at 1.17.0 or later within 1.x: the chart's, its images', and the release whose CRDs the addon applies. A range is refused on every installer, since the CRDs come from one release. Dapr upgrades one minor at a time, so an upgrade that skips a minor is refused
	// +ui:label=Dapr Version
	// +ui:placeholder=1.19.3
	// +ui:optionsFrom=chart:https://dapr.github.io/helm-charts/dapr
	version: *"1.19.3" | string
	// +usage=Where the CRDs Job downloads Dapr's CRDs, as this URL, then /v and the version, then /charts/dapr/crds/ and each file. Default: the dapr repository on GitHub. Set a mirror holding the same layout where clusters can't reach GitHub
	// +ui:advanced
	// +ui:label=CRDs URL
	// +ui:placeholder=https://raw.githubusercontent.com/dapr/dapr
	crdsURL: *"https://raw.githubusercontent.com/dapr/dapr" | =~"^https?://"
	// +usage=Namespace Dapr's control plane runs in. Default: dapr-system, Dapr's own
	// +ui:label=Namespace
	// +ui:placeholder=dapr-system
	namespace: *"dapr-system" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	// +usage=Deploy to the named clusters. Leave empty to deploy to every cluster, as Dapr runs beside the apps
	// +ui:optionsFrom=clusters
	// +ui:label=Clusters
	clusters?: [...string]
	// +usage=Run three replicas of each control plane service, spread across zones, with a PodDisruptionBudget each. Needs nodes in more than one zone to be worth it
	// +ui:label=High Availability
	highAvailability: *false | bool
	// +usage=Mutual TLS between sidecars, and between sidecars and the control plane, with certificates from Dapr's Sentry. Default: on
	// +ui:advanced
	// +ui:label=Mutual TLS
	mtls: *true | bool
	// +usage=Where the scheduler keeps actor reminders, workflow timers and scheduled jobs. persistent: a volume per scheduler replica, which Kubernetes keeps when the addon is disabled, until deleted in its namespace with kubectl delete pvc -l app=dapr-scheduler-server. in-memory: lost whenever a scheduler pod restarts
	// +ui:label=Scheduler Storage
	// +ui:optionLabel=persistent:Persistent
	// +ui:optionLabel=in-memory:In Memory
	schedulerStorage: *"persistent" | "in-memory"
	if schedulerStorage == "persistent" {
		// +usage=Size of each scheduler replica's volume, set at the first install: the scheduler keeps the size its volumes were made with. Default: the chart's, 16Gi
		// +ui:advanced
		// +ui:label=Scheduler Volume Size
		// +ui:type=Memory
		// +ui:placeholder=16Gi
		schedulerStorageSize?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		// +usage=StorageClass for the scheduler's volumes, set at the first install. Default: the cluster's default class
		// +ui:advanced
		// +ui:label=Scheduler Storage Class
		schedulerStorageClass?: string
	}
	// +usage=Have Prometheus scrape Dapr's control plane and sidecars, by the prometheus.io annotations on their pods. Default: on, as the chart
	// +ui:label=Monitoring
	monitoring: *true | bool
	// +usage=How much the control plane services log: debug, info, warn or error
	// +ui:advanced
	// +ui:label=Log Level
	logLevel: *"info" | "debug" | "warn" | "error"
	// +usage=Log as JSON rather than text, for a log pipeline that parses it
	// +ui:advanced
	// +ui:label=JSON Logs
	jsonLogs: *false | bool
	// +usage=CPU and memory for each control plane service: the operator, placement, scheduler, sentry and sidecar injector. Default: none set. Sidecars take theirs from the sidecar trait
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Resources
	resources?: {
		// +usage=What each is guaranteed
		// +ui:label=Requests
		requests?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:label=CPU
			// +ui:type=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:label=Memory
			// +ui:type=Memory
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
		// +usage=The most each may use
		// +ui:label=Limits
		limits?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:label=CPU
			// +ui:type=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:label=Memory
			// +ui:type=Memory
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
	}
	// +usage=Run the control plane only on nodes with these labels. The chart always keeps it on Linux nodes and sets no other affinity
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Taints the control plane tolerates, so it can run on nodes kept for it
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Tolerations
	tolerations?: [...{
		// +usage=Taint key; leave empty with operator Exists to tolerate every taint
		key?: string
		// +usage=Equal matches the taint's value; Exists matches any value
		operator: *"Equal" | "Exists"
		// +usage=Taint value, with operator Equal
		value?: string
		// +usage=Taint effect to tolerate; leave empty for every effect
		effect?: "NoSchedule" | "PreferNoSchedule" | "NoExecute"
		// +usage=With effect NoExecute, how long the pod stays on a node after the taint appears
		// +ui:label=Toleration Seconds
		tolerationSeconds?: int
	}]
	// +usage=PriorityClass for the control plane
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Priority Class
	priorityClassName?: string
	// +usage=Registry to pull Dapr's images from instead of ghcr.io/dapr, such as a mirror holding them under the same names (operator, placement, scheduler, sentry, injector, daprd). Sidecars pull from it too
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com/dapr
	imageRegistry?: string
	// +usage=Secrets in the install namespace holding the credentials to pull Dapr's control plane images
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Pull Secrets
	imagePullSecrets?: [...string]

	// --- shared install parameters: synced from hack/addon-install/parameter.cue, do not edit ---
// +usage=Install the chart. Set false for the definitions alone, beside a tool you already run another way
// +ui:advanced
// +ui:section=Install
// +ui:label=Install the Chart
chartInstall: *true | bool
// +usage=What installs the chart: vela (the built-in helmchart component, the default), flux (a HelmRelease; needs the fluxcd addon 4.0.0 or later, Flux 2.3 or later) or argo (an Argo CD Application; needs the argocd addon 1.0.0 or later, Argo CD 3.1 or later). Changing it on a running addon reinstalls the chart, keeping its CRDs and custom resources; argo to vela is refused, as Helm won't take over what Argo CD applied
// +ui:advanced
// +ui:section=Install
// +ui:label=Install With
installWith: *"vela" | "flux" | "argo"
// +usage=Helm release to install or take over, if not the addon's own name. Upgrading from an addon that installed through the fluxcd addon, name its release after its namespace and the addon, joined by a hyphen, such as cert-manager-cert-manager for cert-manager in its default namespace. Refused on an addon that installs more than one chart, whose releases keep their charts' names
// +ui:advanced
// +ui:section=Install
// +ui:label=Release Name
releaseName?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$" & =~"^.{1,53}$"
// +usage=Install the chart from a mirror of its repository
// +ui:advanced
// +ui:section=Install
// +ui:label=Chart Override
chart?: {
	// +usage=Chart repository to install from instead of the chart's own, such as a mirror
	// +ui:label=Repository URL
	// +ui:placeholder=https://charts.example.com/mirror
	repoURL?: string
}
// +usage=Free-form override of the chart's values, applied over what the parameters above set. On an addon that installs more than one chart, keyed by chart name. Nothing checks them, so use it at your own risk
// +ui:hidden
// +ui:label=Overrides
values?: {...}
	// --- end shared install parameters ---
	// --- migrations: generated by hack/addon-migrate/sync.sh from migrations/, do not edit ---
	// +usage=What an upgrade does about what an earlier version left behind. Its checks always run; its migrations, which change things, only when enabled
	// +ui:advanced
	// +ui:section=Upgrade
	// +ui:label=Migrations
	migration: {
		// +usage=Run the migrations an upgrade needs, such as taking over a release an earlier version installed
		// +ui:label=Run Migrations
		enabled: *false | bool
		// +usage=ConfigMaps in vela-system holding migrations of your own, labelled addons.oam.dev/migrations-for: dapr
		// +ui:label=Your Migrations
		// +ui:advanced
		attach?: [...string]
		// +usage=Image that runs the migrations, such as a mirror's copy of ghcr.io/kubevela/addon-migrate
		// +ui:label=Image
		// +ui:advanced
		image?: string
	}
	// A field after migration, so the end marker below is no field's trailing comment, which joins its help.
	_migrationEnd: true
	// --- end migrations ---
}
