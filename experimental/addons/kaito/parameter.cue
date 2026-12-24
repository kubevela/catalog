parameter: {
	// +usage=KAITO workspace chart version, exact or a range within one 0.x minor such as ~0.13.0, at 0.13.0 or later. A range upgrades KAITO whenever a newer chart in it is published
	// +ui:label=Version
	// +ui:placeholder=0.13.0, or a range such as ~0.13.0
	version: *"0.13.0" | string
	// +usage=Namespace to install KAITO into
	// +ui:label=Namespace
	namespace: *"kaito-workspace" | string
	// +usage=Deploy to the named clusters. Leave empty to deploy to every cluster
	// +ui:optionsFrom=clusters
	// +ui:label=Clusters
	clusters?: [...string]

	// +usage=How KAITO gets GPU nodes. byo uses the nodes you already have, with GPU drivers installed, and finds them with GPU feature discovery. karpenter provisions them with Karpenter, which must be running first, on Azure or AWS. azure-gpu-provisioner is AKS only, and deprecated upstream
	// +ui:section=GPU Nodes
	// +ui:label=Node Provisioner
	nodeProvisioner: *"byo" | "karpenter" | "azure-gpu-provisioner"
	// +usage=Where the cluster runs: picks KAITO's table of GPU machine sizes, and which nodes the bundled device plugin runs on. arc for on-premises and any other cloud
	// +ui:section=GPU Nodes
	// +ui:label=Cloud Provider
	cloudProvider: *"azure" | "aws" | "arc"
	// +usage=The cluster's name, as KAITO uses it in labels and metrics and Karpenter uses it to find subnets and security groups. One name for every cluster the addon deploys to
	// +ui:section=GPU Nodes
	// +ui:label=Cluster Name
	clusterName: *"kaito" | string
	// +usage=Karpenter settings, with nodeProvisioner karpenter. On Azure the chart's two AKSNodeClasses are used as they are; on AWS the addon builds the EC2NodeClass upstream documents. Karpenter itself is installed separately
	// +ui:advanced
	// +ui:section=GPU Nodes
	// +ui:label=Karpenter
	karpenter?: {
		// +usage=The Karpenter provider running in the cluster
		// +ui:label=Provider
		provider: *"azure" | "aws"
		// +usage=The EC2NodeClass KAITO creates on AWS, as default
		// +ui:label=AWS
		aws?: {
			// +usage=IAM role for the nodes Karpenter launches, the KarpenterNodeRole-CLUSTER role from Karpenter's setup
			// +ui:label=Node Role
			// +ui:placeholder=KarpenterNodeRole-kaito
			nodeRole?: string
			// +usage=Root volume size of each GPU node, which holds the model images. Default: 300Gi
			// +ui:label=Volume Size
			// +ui:placeholder=300Gi
			volumeSize: *"300Gi" | string & =~"^[0-9]+([KMGTPE]i|[kMGTPE])?$"
		}
	}
	// +usage=Install GPU feature discovery and node feature discovery, which label the GPU nodes KAITO picks from. Only with nodeProvisioner byo. Set false beside the NVIDIA GPU Operator, which installs its own
	// +ui:section=GPU Nodes
	// +ui:label=GPU Feature Discovery
	gpuFeatureDiscovery: *true | bool
	// +usage=Install the NVIDIA device plugin, which advertises each node's GPUs to Kubernetes. Set false beside the NVIDIA GPU Operator, which installs its own
	// +ui:section=GPU Nodes
	// +ui:label=Device Plugin
	devicePlugin: *true | bool
	// +usage=Install the local NVMe CSI driver, so models load from the local NVMe disks some cloud GPU machines have. A privileged DaemonSet on every node
	// +ui:advanced
	// +ui:section=GPU Nodes
	// +ui:label=Local NVMe
	localNVMe: *false | bool
	// +usage=Let KAITO's pods run on Azure Spot node pools, by tolerating their taint. For spot capacity through Karpenter, set capacityType on the model instead
	// +ui:advanced
	// +ui:section=GPU Nodes
	// +ui:label=Spot Instances
	spotInstances: *false | bool

	// +usage=KAITO feature gates to turn on or off, such as enableMIG: true or ModelMirror: true. gatewayAPIInferenceExtension also installs Flux's source and helm controllers, which clash with a Flux already running
	// +ui:advanced
	// +ui:section=KAITO
	// +ui:label=Feature Gates
	featureGates?: [string]: bool
	// +usage=How much the controller logs
	// +ui:advanced
	// +ui:section=KAITO
	// +ui:label=Log Level
	logLevel: *"error" | "warn" | "info" | "debug"
	// +usage=Replicas of the KAITO controller, which elects a leader. Models keep serving while it is down
	// +ui:advanced
	// +ui:section=KAITO
	// +ui:label=Replicas
	replicas: *1 | int & >=1
	// +usage=Keep KAITO's CRDs, and so every model and tuning job, when the addon is disabled with the vela installer or Flux. Argo CD leaves them either way
	// +ui:advanced
	// +ui:section=KAITO
	// +ui:label=Keep CRDs
	keepCRDs: *true | bool

	// +usage=CPU and memory for the KAITO controller
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Resources
	resources?: {
		// +usage=What the controller is guaranteed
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
		// +usage=The most the controller may use
		// +ui:label=Limits
		limits?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:placeholder=500m
			// +ui:label=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:placeholder=128Mi
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
	}
	// +usage=Run the KAITO controller only on nodes with these labels, beside the chart's kubernetes.io/os: linux
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Taints the KAITO controller tolerates, so it can run on nodes kept for it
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
	// +usage=Kubernetes affinity rules for the KAITO controller, as in a pod spec
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Affinity
	affinity?: {
		// +usage=Nodes the pods may run on
		// +ui:label=Node Affinity
		nodeAffinity?: {
			// +usage=Node rules that must hold; a node matching any one term will do
			// +ui:label=Required
			requiredDuringSchedulingIgnoredDuringExecution?: {
				// +usage=Terms, any one of which a node must match
				// +ui:label=Node Selector Terms
				nodeSelectorTerms: [...{
					// +usage=Node labels that must match
					// +ui:label=Match Expressions
					matchExpressions?: [...{
						// +usage=Label to match
						key: string
						// +usage=How the label is matched
						operator: "In" | "NotIn" | "Exists" | "DoesNotExist" | "Gt" | "Lt"
						// +usage=Values for In and NotIn, or one number for Gt and Lt
						values?: [...string]
					}]
					// +usage=Node fields that must match, such as metadata.name
					// +ui:label=Match Fields
					matchFields?: [...{
						// +usage=Node field to match, such as metadata.name
						key: string
						// +usage=How the field is matched
						operator: "In" | "NotIn" | "Exists" | "DoesNotExist" | "Gt" | "Lt"
						// +usage=Values for In and NotIn, or one number for Gt and Lt
						values?: [...string]
					}]
				}]
			}
			// +usage=Node rules the scheduler tries to meet, each with a weight
			// +ui:label=Preferred
			preferredDuringSchedulingIgnoredDuringExecution?: [...{
				// +usage=Weight, from 1 to 100
				weight: int & >=1 & <=100
				// +usage=The node rule
				preference: {
					// +usage=Node labels that must match
					// +ui:label=Match Expressions
					matchExpressions?: [...{
						// +usage=Label to match
						key: string
						// +usage=How the label is matched
						operator: "In" | "NotIn" | "Exists" | "DoesNotExist" | "Gt" | "Lt"
						// +usage=Values for In and NotIn, or one number for Gt and Lt
						values?: [...string]
					}]
					// +usage=Node fields that must match, such as metadata.name
					// +ui:label=Match Fields
					matchFields?: [...{
						// +usage=Node field to match, such as metadata.name
						key: string
						// +usage=How the field is matched
						operator: "In" | "NotIn" | "Exists" | "DoesNotExist" | "Gt" | "Lt"
						// +usage=Values for In and NotIn, or one number for Gt and Lt
						values?: [...string]
					}]
				}
			}]
		}
		// +usage=Pods to run alongside
		// +ui:label=Pod Affinity
		podAffinity?: {
			// +usage=Rules that must hold to schedule a pod
			// +ui:label=Required
			requiredDuringSchedulingIgnoredDuringExecution?: [...{
				// +usage=Pods to place relative to
				// +ui:label=Label Selector
				labelSelector?: {
					// +usage=Labels the pods must have
					// +ui:label=Match Labels
					matchLabels?: [string]: string
					// +usage=Label rules the pods must meet
					// +ui:label=Match Expressions
					matchExpressions?: [...{
						// +usage=Label to match
						key: string
						// +usage=How the label is matched
						operator: "In" | "NotIn" | "Exists" | "DoesNotExist"
						// +usage=Values for In and NotIn
						values?: [...string]
					}]
				}
				// +usage=Node label that defines the domain, such as kubernetes.io/hostname or topology.kubernetes.io/zone
				// +ui:label=Topology Key
				topologyKey: string
				// +usage=Namespaces of those pods; leave empty for this pod's own
				namespaces?: [...string]
			}]
			// +usage=Rules the scheduler tries to meet, each with a weight
			// +ui:label=Preferred
			preferredDuringSchedulingIgnoredDuringExecution?: [...{
				// +usage=Weight, from 1 to 100
				weight: int & >=1 & <=100
				// +usage=The rule
				// +ui:label=Rule
				podAffinityTerm: {
					// +usage=Pods to place relative to
					// +ui:label=Label Selector
					labelSelector?: {
						// +usage=Labels the pods must have
						// +ui:label=Match Labels
						matchLabels?: [string]: string
						// +usage=Label rules the pods must meet
						// +ui:label=Match Expressions
						matchExpressions?: [...{
							// +usage=Label to match
							key: string
							// +usage=How the label is matched
							operator: "In" | "NotIn" | "Exists" | "DoesNotExist"
							// +usage=Values for In and NotIn
							values?: [...string]
						}]
					}
					// +usage=Node label that defines the domain, such as kubernetes.io/hostname or topology.kubernetes.io/zone
					// +ui:label=Topology Key
					topologyKey: string
					// +usage=Namespaces of those pods; leave empty for this pod's own
					namespaces?: [...string]
				}
			}]
		}
		// +usage=Pods to keep away from, such as other replicas
		// +ui:label=Pod Anti-Affinity
		podAntiAffinity?: {
			// +usage=Rules that must hold to schedule a pod
			// +ui:label=Required
			requiredDuringSchedulingIgnoredDuringExecution?: [...{
				// +usage=Pods to place relative to
				// +ui:label=Label Selector
				labelSelector?: {
					// +usage=Labels the pods must have
					// +ui:label=Match Labels
					matchLabels?: [string]: string
					// +usage=Label rules the pods must meet
					// +ui:label=Match Expressions
					matchExpressions?: [...{
						// +usage=Label to match
						key: string
						// +usage=How the label is matched
						operator: "In" | "NotIn" | "Exists" | "DoesNotExist"
						// +usage=Values for In and NotIn
						values?: [...string]
					}]
				}
				// +usage=Node label that defines the domain, such as kubernetes.io/hostname or topology.kubernetes.io/zone
				// +ui:label=Topology Key
				topologyKey: string
				// +usage=Namespaces of those pods; leave empty for this pod's own
				namespaces?: [...string]
			}]
			// +usage=Rules the scheduler tries to meet, each with a weight
			// +ui:label=Preferred
			preferredDuringSchedulingIgnoredDuringExecution?: [...{
				// +usage=Weight, from 1 to 100
				weight: int & >=1 & <=100
				// +usage=The rule
				// +ui:label=Rule
				podAffinityTerm: {
					// +usage=Pods to place relative to
					// +ui:label=Label Selector
					labelSelector?: {
						// +usage=Labels the pods must have
						// +ui:label=Match Labels
						matchLabels?: [string]: string
						// +usage=Label rules the pods must meet
						// +ui:label=Match Expressions
						matchExpressions?: [...{
							// +usage=Label to match
							key: string
							// +usage=How the label is matched
							operator: "In" | "NotIn" | "Exists" | "DoesNotExist"
							// +usage=Values for In and NotIn
							values?: [...string]
						}]
					}
					// +usage=Node label that defines the domain, such as kubernetes.io/hostname or topology.kubernetes.io/zone
					// +ui:label=Topology Key
					topologyKey: string
					// +usage=Namespaces of those pods; leave empty for this pod's own
					namespaces?: [...string]
				}
			}]
		}
	}
	// +usage=Registry to pull KAITO's images from instead of mcr.microsoft.com, such as a mirror keeping each image's path: the controller, the model images, the device plugin and feature discovery
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com
	imageRegistry?: string
	// +usage=Secrets in KAITO's namespace holding the credentials to pull its images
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
