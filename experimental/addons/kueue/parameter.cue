parameter: {
	// +usage=Kueue chart version, exact, at 0.20.0 or later. The chart is in an OCI registry, which the vela installer pulls by exact version; with installWith flux or argo a range within one minor, such as ~0.20.0, also works, and upgrades Kueue whenever a newer chart in it is published
	// +ui:label=Version
	// +ui:placeholder=0.20.8
	version: *"0.20.8" | string
	// +usage=Namespace to install Kueue into. Kueue never manages workloads in it
	// +ui:label=Namespace
	namespace: *"kueue-system" | string
	// +usage=Deploy to the named clusters. Leave empty to deploy to every cluster
	// +ui:optionsFrom=clusters
	// +ui:label=Clusters
	clusters?: [...string]
	// +usage=Replicas of the Kueue controller. One leads at a time; the others take over if it goes
	// +ui:label=Replicas
	replicas: *1 | int & >=1
	// +usage=Keep the Kueue controller available through node drains, with a PodDisruptionBudget. Needs replicas of 2 or more
	// +ui:label=High Availability
	highAvailability: *false | bool
	// +usage=Expose Kueue's metrics to Prometheus with a ServiceMonitor. Needs the Prometheus operator's CRDs
	// +ui:label=Monitoring
	monitoring: *false | bool
	// +usage=Run KueueViz, Kueue's dashboard of queues and workloads, without an ingress: reach it with kubectl port-forward
	// +ui:label=Dashboard
	dashboard: *false | bool
	// +usage=Count HAMi's per-vGPU memory and cores as totals Kueue can put a quota on: nvidia.com/total-gpumem and nvidia.com/total-gpucores. For sharing GPUs with the HAMi addon
	// +ui:label=HAMi Quotas
	hamiQuotas: *false | bool
	// +usage=Keep Kueue's CRDs, and so every queue and workload record, when the addon is disabled with installWith vela or flux. Argo CD leaves them either way
	// +ui:advanced
	// +ui:label=Keep CRDs
	keepCRDs: *true | bool
	// +usage=Have cert-manager issue Kueue's webhook and metrics certificates, rather than Kueue rotating its own. Needs cert-manager running, such as the cert-manager addon
	// +ui:advanced
	// +ui:label=cert-manager Certificates
	certManager: *false | bool

	// +usage=CPU and memory for the Kueue controller. Default: the chart's, 500m and 512Mi requested
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Resources
	resources?: {
		// +usage=What the controller is guaranteed
		// +ui:label=Requests
		requests?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:placeholder=500m
			// +ui:label=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:placeholder=512Mi
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
		// +usage=The most the controller may use
		// +ui:label=Limits
		limits?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:placeholder=2
			// +ui:label=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:placeholder=512Mi
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
	}
	// +usage=Run the Kueue controller only on nodes with these labels
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Taints the Kueue controller tolerates, so it can run on nodes kept for it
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
	// +usage=Kubernetes affinity rules for the Kueue controller, as in a pod spec. Needs Kueue 0.20 or later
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
	// +usage=PriorityClass for the Kueue controller
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Priority Class
	priorityClassName?: string
	// +usage=Registry to pull Kueue's images from instead of registry.k8s.io, such as a mirror. The images keep their paths under it, kueue/kueue and kueue/kueueviz-*
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com
	imageRegistry?: string
	// +usage=Secrets in Kueue's namespace holding the credentials to pull its images
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Pull Secrets
	imagePullSecrets?: [...string]

	// +usage=Job frameworks Kueue manages. Default: the chart's list. A framework whose CRDs are missing is skipped. Listing sparkoperator.k8s.io/sparkapplication turns on its alpha feature gate
	// +ui:advanced
	// +ui:section=Kueue
	// +ui:label=Integrations
	integrations: *["batch/job", "kubeflow.org/mpijob", "ray.io/rayjob", "ray.io/rayservice", "ray.io/raycluster", "jobset.x-k8s.io/jobset", "workload.codeflare.dev/appwrapper", "trainer.kubeflow.org/trainjob", "pod", "deployment", "statefulset", "leaderworkerset.x-k8s.io/leaderworkerset"] | [...("batch/job" | "pod" | "deployment" | "statefulset" | "jobset.x-k8s.io/jobset" | "kubeflow.org/mpijob" | "kubeflow.org/paddlejob" | "kubeflow.org/pytorchjob" | "kubeflow.org/tfjob" | "kubeflow.org/xgboostjob" | "kubeflow.org/jaxjob" | "trainer.kubeflow.org/trainjob" | "ray.io/rayjob" | "ray.io/rayservice" | "ray.io/raycluster" | "workload.codeflare.dev/appwrapper" | "leaderworkerset.x-k8s.io/leaderworkerset" | "sparkoperator.k8s.io/sparkapplication")]
	// +usage=Hold every workload without a queue label in the namespaces Kueue manages, until it is given one
	// +ui:advanced
	// +ui:section=Kueue
	// +ui:label=Manage Workloads Without a Queue
	manageJobsWithoutQueueName: *false | bool
	// +usage=Namespaces Kueue leaves alone, beside kube-system, its own and vela-system, which it always does. Its webhooks refuse new pods in a managed namespace while Kueue is down
	// +ui:advanced
	// +ui:section=Kueue
	// +ui:label=Exclude Namespaces
	excludeNamespaces?: [...string]
	// +usage=Resource transformations Kueue applies before counting a workload against its quota, after the HAMi ones
	// +ui:advanced
	// +ui:section=Kueue
	// +ui:label=Resource Transformations
	resourceTransformations?: [...{
		// +usage=Resource the workload asks for, such as nvidia.com/mig-4g.5gb
		// +ui:label=Input
		input: string
		// +usage=Retain counts the input as well as the outputs; Replace counts the outputs alone
		// +ui:label=Strategy
		strategy: *"Retain" | "Replace"
		// +usage=Resource whose amount the outputs are multiplied by, such as nvidia.com/gpu
		// +ui:label=Multiply By
		multiplyBy?: string
		// +usage=Resources counted for each unit of the input, with their amounts, such as example.com/accelerator-memory: 5Gi
		// +ui:label=Outputs
		outputs: [string]: string
	}]
	// +usage=Admit a workload only once every pod of the one before it is running, so gang jobs are admitted all or nothing
	// +ui:advanced
	// +ui:section=Kueue
	// +ui:label=Wait for Pods Ready
	waitForPodsReady?: {
		// +usage=How long a workload's pods have to become ready before it is evicted and queued again
		// +ui:label=Timeout
		// +ui:placeholder=5m
		timeout: *"5m" | =~"^([0-9]+(\\.[0-9]+)?(h|m|s|ms))+$"
		// +usage=Admit nothing else while an admitted workload's pods are not yet ready
		// +ui:label=Block Admission
		blockAdmission: *false | bool
	}
	// +usage=Share quota in a cohort by fair share, preempting workloads of queues above their share
	// +ui:advanced
	// +ui:section=Kueue
	// +ui:label=Fair Sharing
	fairSharing: *false | bool
	// +usage=Kueue feature gates to turn on or off, such as TopologyAwareScheduling: true
	// +ui:advanced
	// +ui:section=Kueue
	// +ui:label=Feature Gates
	featureGates?: [string]: bool
	// +usage=Keys of Kueue's manager configuration, merged over what the addon writes
	// +ui:hidden
	// +ui:label=Manager Config
	managerConfig?: {...}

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
