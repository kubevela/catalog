parameter: {
	// +usage=flux2 chart version, from the Flux community's chart repository: exact, or a range within one major such as ^2, which upgrades Flux whenever a newer chart in it is published, hence the exact default. 2.17.0 (Flux 2.7) or later. Not used with operator
	// +ui:label=Flux Chart Version
	// +ui:placeholder=2.20.0
	version: *"2.20.0" | string
	// +usage=Install Flux with the Flux Operator: its chart, and a FluxInstance named flux that it installs Flux's controllers from, in place of the flux2 chart. Switching a running install either way needs migration.enabled=true
	// +ui:label=Install with the Flux Operator
	operator: *false | bool
	if operator {
		// +usage=flux-operator chart version, from oci://ghcr.io/controlplaneio-fluxcd/charts. Exact: the vela installer pulls an OCI chart by its exact version, so a range is refused
		// +ui:label=Operator Version
		// +ui:placeholder=0.64.0
		operatorVersion: *"0.64.0" | string
		// +usage=Flux version the operator installs, the FluxInstance's distribution.version: exact, or a range such as 2.10.x, which lets the operator follow patches, taking the newest the running operator ships
		// +ui:label=Flux Version
		// +ui:placeholder=2.10.1
		fluxVersion: *"2.10.1" | string
		// +usage=Free-form fields of the FluxInstance's spec, applied over what the parameters above set, as values is for the chart. Nothing checks them, so use it at your own risk
		// +ui:hidden
		// +ui:label=FluxInstance Overrides
		fluxInstance?: {...}
	}
	// +usage=Namespace to install Flux into
	// +ui:label=Namespace
	namespace: *"flux-system" | string
	// +usage=Deploy to the named clusters. Leave empty to deploy to every cluster
	// +ui:optionsFrom=clusters
	// +ui:label=Clusters
	clusters?: [...string]
	// +usage=Install the source and helm controllers alone: enough for HelmReleases, and for other addons installing with Flux. Leaves out the kustomize, notification and image controllers, and the definitions that need them
	// +ui:label=Helm Only
	onlyHelmComponents: *false | bool
	// +usage=Run the notification controller, and install the provider, alert and receiver definitions, for Flux's alerts and webhook receivers. Ignored with onlyHelmComponents
	// +ui:label=Notifications
	notifications: *true | bool
	// +usage=Run the source watcher, which composes artifacts from other sources for Kustomizations and HelmReleases, and install the artifact-generator definition. Runs with onlyHelmComponents too
	// +ui:label=Source Watcher
	sourceWatcher: *false | bool
	// +usage=Have Prometheus scrape the Flux controllers, with a PodMonitor. Needs the Prometheus operator's CRDs
	// +ui:label=Monitoring
	monitoring: *false | bool
	// +usage=Keep Flux's CRDs, and so every Flux object, when the addon is disabled. Removing them deletes every HelmRelease, Kustomization and source in the cluster
	// +ui:advanced
	// +ui:label=Keep CRDs
	keepCRDs: *true | bool

	// +usage=CPU and memory for each Flux controller. Default: the chart's for each, 100m and 64Mi requested
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Resources
	resources?: {
		// +usage=What it is guaranteed
		// +ui:label=Requests
		requests?: {
			// +usage=CPU, in cores (0.5) or millicores (500m), checked when the addon is enabled
			// +ui:placeholder=100m
			// +ui:label=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:placeholder=64Mi
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
		// +usage=The most it may use
		// +ui:label=Limits
		limits?: {
			// +usage=CPU, in cores (0.5) or millicores (500m), checked when the addon is enabled
			// +ui:label=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
	}
	// +usage=Run each Flux controller, and with operator the operator too, only on nodes with these labels
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Taints each Flux controller, and with operator the operator too, tolerates, so it can run on nodes kept for it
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
	// +usage=Kubernetes affinity rules for each Flux controller, and with operator the operator too, as in a pod spec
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
	// +usage=PriorityClass for each Flux controller, and with operator the operator too
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Priority Class
	priorityClassName?: string
	// +usage=Registry to pull Flux's images from instead of ghcr.io, such as a mirror. The images keep their paths under it, such as fluxcd/source-controller, and with operator controlplaneio-fluxcd/flux-operator
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com
	imageRegistry?: string
	// +usage=Secrets in Flux's namespace holding the credentials to pull its images, the operator's included
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Pull Secrets
	imagePullSecrets?: [...string]

	// +usage=Extra arguments for the helm controller, such as --concurrent=10
	// +ui:advanced
	// +ui:section=Controllers
	// +ui:label=Helm Controller Arguments
	helmControllerOptions?: [...string]
	// +usage=Extra arguments for the source controller
	// +ui:advanced
	// +ui:section=Controllers
	// +ui:label=Source Controller Arguments
	sourceControllerOptions?: [...string]
	// +usage=Extra arguments for the kustomize controller
	// +ui:advanced
	// +ui:section=Controllers
	// +ui:label=Kustomize Controller Arguments
	kustomizeControllerOptions?: [...string]
	// +usage=Extra arguments for the image reflector controller
	// +ui:advanced
	// +ui:section=Controllers
	// +ui:label=Image Reflector Controller Arguments
	imageReflectorControllerOptions?: [...string]
	// +usage=Extra arguments for the image automation controller
	// +ui:advanced
	// +ui:section=Controllers
	// +ui:label=Image Automation Controller Arguments
	imageAutomationControllerOptions?: [...string]
	// +usage=Where an upgrade from 3.x downloads the CRDs of Flux 2.6 and 2.7, which 3.x's objects pass through to reach the storage versions today's CRDs serve, as this URL, then /CONTROLLER/releases/download/VERSION/CONTROLLER.crds.yaml. Default: GitHub releases. Set a mirror holding the same layout where clusters can't reach GitHub
	// +ui:advanced
	// +ui:section=Upgrade
	// +ui:label=Flux Releases URL
	// +ui:placeholder=https://github.com/fluxcd
	fluxReleasesURL: *"https://github.com/fluxcd" | =~"^https?://"
	// +usage=Accepted from fluxcd 3.x, and used as imageRegistry when that is not set. Use imageRegistry
	// +ui:hidden
	// +ui:label=Registry
	registry?: string

	// --- shared install parameters: synced from hack/addon-install/parameter.cue, do not edit ---
// +usage=Install the chart. Set false for the definitions alone, beside a tool you already run another way
// +ui:advanced
// +ui:section=Install
// +ui:label=Install the Chart
chartInstall: *true | bool
// +usage=What installs Flux: vela (the built-in helmchart component, the default) or argo (an Argo CD Application; needs the argocd addon 1.0.0 or later, Argo CD 3.1 or later). Not flux, as Flux can't install itself. Changing it on a running Flux reinstalls it, keeping its CRDs and custom resources; argo to vela is refused, as Helm won't take over what Argo CD applied. Don't pair argo with the argocd addon on installWith flux: each then runs the other, so neither can be disabled until argocd goes back to installWith vela, and if both go down, neither can bring the other back
// +ui:advanced
// +ui:section=Install
// +ui:label=Install With
installWith: *"vela" | "argo"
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
		// +usage=ConfigMaps in vela-system holding migrations of your own, labelled addons.oam.dev/migrations-for: fluxcd
		// +ui:label=Your Migrations
		// +ui:advanced
		attach?: [...string]
		// +usage=Image that runs the migrations, such as a mirror's copy of ghcr.io/kubevela/addon-migrate
		// +ui:label=Image
		// +ui:advanced
		image?: string
		// +usage=Deletes 3.x's ServiceAccounts, ClusterRoles and bindings, and its source controller Service, none holding state. Leaves the CRDs and the namespace
		// +ui:label=Clean Up 3.x
		"clean-up-3x"?: {
			// +usage=Run this migration, or leave it to one of your own. It runs unless switched off here
			// +ui:label=Enabled
			enabled: *true | bool
		}
		// +usage=Marks each object the flux2 chart installed helm.sh/resource-policy keep, so moving the release to the operator's chart deletes none of them before the FluxInstance takes them over in place
		// +ui:label=Keep Chart Objects
		"keep-chart-objects"?: {
			// +usage=Run this migration, or leave it to one of your own. It runs unless switched off here
			// +ui:label=Enabled
			enabled: *true | bool
		}
		// +usage=Once the FluxInstance is Ready, removes the keep marks keep-chart-objects set from the objects it took over, and deletes the chart's objects it installs under other names, such as the cluster-reconciler binding
		// +ui:label=Release Chart Objects
		"release-chart-objects"?: {
			// +usage=Run this migration, or leave it to one of your own. It runs unless switched off here
			// +ui:label=Enabled
			enabled: *true | bool
		}
		// +usage=Deletes 3.x's controllers. They run without leader election under other names, so they would reconcile beside the chart's, and stop working once the CRDs no longer serve their APIs
		// +ui:label=Stop 3.x
		"stop-3x"?: {
			// +usage=Run this migration, or leave it to one of your own. It runs unless switched off here
			// +ui:label=Enabled
			enabled: *true | bool
		}
		// +usage=Turns off the FluxInstance's reconciliation and deletes it, which then uninstalls nothing, and waits for it to go, so Flux keeps running until the flux2 chart adopts it
		// +ui:label=Stop Operator
		"stop-operator"?: {
			// +usage=Run this migration, or leave it to one of your own. It runs unless switched off here
			// +ui:label=Enabled
			enabled: *true | bool
		}
		// +usage=Stamps Helm's ownership on 3.x's CRDs and its cluster-reconciler binding, which the chart renders under the same names, so the chart's install adopts them in place
		// +ui:label=Take Over 3.x
		"takeover-3x"?: {
			// +usage=Run this migration, or leave it to one of your own. It runs unless switched off here
			// +ui:label=Enabled
			enabled: *true | bool
		}
		// +usage=Stamps Helm's ownership for the flux2 release on the objects the FluxInstance installed, which the chart renders under the same names, so the chart's install adopts them in place
		// +ui:label=Take Over Operator
		"takeover-operator"?: {
			// +usage=Run this migration, or leave it to one of your own. It runs unless switched off here
			// +ui:label=Enabled
			enabled: *true | bool
		}
	}
	// A field after migration, so the end marker below is no field's trailing comment, which joins its help.
	_migrationEnd: true
	// --- end migrations ---
}
