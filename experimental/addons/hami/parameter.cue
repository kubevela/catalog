parameter: {
	// +usage=HAMi chart version, exact or a range such as ~2.11.0, at 2.11.0 or later. Keep a range within one minor: HAMi's values can move between minors. A range upgrades HAMi whenever a newer chart in it is published
	// +ui:label=Version
	// +ui:placeholder=2.11.0, or a range such as ~2.11.0
	version: *"2.11.0" | string
	// +usage=Namespace to install HAMi into
	// +ui:label=Namespace
	namespace: *"hami-system" | string
	// +usage=Deploy to the named clusters. Leave empty to deploy to every cluster
	// +ui:optionsFrom=clusters
	// +ui:label=Clusters
	clusters?: [...string]
	// +usage=Replicas of the HAMi scheduler. One leads at a time; above 1 the chart adds a PodDisruptionBudget
	// +ui:label=Replicas
	replicas: *1 | int & >=1
	// +usage=Expose HAMi's scheduler and device metrics to Prometheus with ServiceMonitors, where the Prometheus operator's CRDs are installed
	// +ui:label=Monitoring
	monitoring: *false | bool
	// +usage=Labels of the GPU nodes HAMi manages: its device plugin runs only on nodes with all of them. Default: gpu=on, so label your GPU nodes with it
	// +ui:label=GPU Node Labels
	gpuNodeLabels?: [string]: string
	// +usage=How many vGPUs each card offers, so how many pods can share one
	// +ui:label=Split Count
	splitCount: *10 | int & >=1
	// +usage=How a pod's node is chosen: binpack fills a node before the next, spread shares pods across nodes
	// +ui:label=Node Policy
	nodePolicy: *"binpack" | "spread"
	// +usage=How a pod's card is chosen on a node: spread shares pods across cards, binpack fills a card first, topology-aware keeps a pod's cards close together
	// +ui:label=GPU Policy
	gpuPolicy: *"spread" | "binpack" | "topology-aware"

	// +usage=Memory each card offers, as a multiple of what it has: above 1 oversubscribes it, spilling into host memory
	// +ui:advanced
	// +ui:section=GPUs
	// +ui:label=Memory Scaling
	memoryScaling: *1 | number & >0
	// +usage=MiB a vGPU gets when a pod asks for none. 0 gives it the whole card's memory
	// +ui:advanced
	// +ui:section=GPUs
	// +ui:label=Default Memory
	defaultMemory: *0 | int & >=0
	// +usage=Percent of a card's compute a vGPU gets when a pod asks for none. 0 leaves it unlimited
	// +ui:advanced
	// +ui:section=GPUs
	// +ui:label=Default Cores
	defaultCores: *0 | int & >=0 & <=100
	// +usage=How a pod's cores are capped: default caps it while others share the card, force always caps it, disable never does
	// +ui:advanced
	// +ui:section=GPUs
	// +ui:label=Core Policy
	corePolicy: *"default" | "force" | "disable"
	// +usage=Run HAMi's own device plugin for NVIDIA cards. Turn off to run the scheduler beside another vendor's device plugin
	// +ui:advanced
	// +ui:section=GPUs
	// +ui:label=Device Plugin
	devicePlugin: *true | bool
	// +usage=Taints the device plugin tolerates on GPU nodes. Default: the chart's, nvidia.com/gpu with operator Exists and effect NoSchedule
	// +ui:advanced
	// +ui:section=GPUs
	// +ui:label=Device Plugin Tolerations
	devicePluginTolerations?: [...{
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
	// +usage=Name of HAMi's scheduler, which its webhook sets on every pod asking for HAMi's resources
	// +ui:advanced
	// +ui:section=Scheduler
	// +ui:label=Scheduler Name
	schedulerName: *"hami-scheduler" | string
	// +usage=Namespaces HAMi's webhook leaves alone, so their pods keep the default scheduler
	// +ui:advanced
	// +ui:section=Scheduler
	// +ui:label=Exclude Namespaces
	excludeNamespaces?: [...string]

	// +usage=CPU and memory for each of the scheduler's two containers, kube-scheduler and HAMi's extender
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Resources
	resources?: {
		// +usage=What each container is guaranteed
		// +ui:label=Requests
		requests?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:placeholder=10m
			// +ui:label=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:placeholder=64Mi
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
		// +usage=The most each container may use
		// +ui:label=Limits
		limits?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:placeholder=100m
			// +ui:label=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:placeholder=256Mi
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
	}
	// +usage=Run the HAMi scheduler only on nodes with these labels
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Taints the HAMi scheduler tolerates, so it can run on nodes kept for it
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
	// +usage=Registry to pull HAMi's images from instead of docker.io and registry.k8s.io, such as a mirror
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com
	imageRegistry?: string
	// +usage=Secrets in HAMi's namespace holding the credentials to pull its images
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
}
