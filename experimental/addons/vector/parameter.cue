parameter: {
	// +usage=Vector chart version, exact, at 0.63.0 or later. A range within one 0.x minor, such as ~0.63.0, upgrades Vector whenever a newer chart in it is published, which is why the default is exact
	// +ui:label=Version
	// +ui:placeholder=0.63.0
	// +ui:optionsFrom=chart:https://helm.vector.dev/vector
	version: *"0.63.0" | string
	// +usage=Deploy to the named clusters. Leave empty to deploy to every cluster
	// +ui:optionsFrom=clusters
	// +ui:label=Clusters
	clusters?: [...string]

	// +usage=What reads the pods' logs. vector runs Vector's own agent on every node. datadog-agent takes them from the Datadog Agent the platform already runs, which sends them to a Vector collector in the vector namespace, at http://vector.vector.svc:8282
	// +ui:label=Source
	source: *"vector" | "datadog-agent"

	// +usage=The Datadog Agent, with source datadog-agent
	// +ui:advanced
	// +ui:section=Datadog Agent
	// +ui:label=Datadog Agent
	// +ui:showWhen=source == "datadog-agent"
	datadogAgent: {
		// +usage=Namespace the Datadog Agent runs in. Only its pods may send logs to the collector
		// +ui:label=Namespace
		namespace: *"datadog" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=Labels on the Datadog Agent's node agent pods. Leave empty for what the Datadog Operator sets, agent.datadoghq.com/component: agent; check the pods for a Datadog Agent installed another way
		// +ui:label=Pod Labels
		podLabels?: [string]: string
		// +usage=Collector replicas. The Datadog Agent spreads its connections across them, so a multi-line message may arrive split when it reconnects
		// +ui:label=Replicas
		replicas: *2 | int & >=1
	}

	// +usage=The platform's sinks: where a team's logs trait, or an aggregator's platform sink, sends logs. They run in the relay, a Deployment in the vector namespace, so their credentials never reach a team's namespace or the node agents. Leave empty for no relay: teams then use their own aggregators alone
	// +ui:label=Platform Sinks
	// +ui:rowKey=name
	// +ui:itemLabel=name
	sinks?: [...#Sink]

	// +usage=Most events a second each namespace may send, at the node agent (or the collector) and again at the relay. A ceiling for a noisy namespace, not a quota: what passes it is dropped. Leave empty for no limit
	// +ui:label=Namespace Rate Limit
	// +ui:placeholder=2000
	namespaceRateLimit?: int & >=1

	// +usage=Redact these from every event at the relay, before it reaches any platform sink, whatever a team's VRL does. Each match, in any field, becomes [REDACTED]. Events teams send to sinks of their own, from an aggregator, aren't redacted
	// +ui:advanced
	// +ui:section=Redaction
	// +ui:label=Redact
	// +ui:type=SwitchMap
	redact?: {
		// +ui:label=Email Addresses
		emails: *false | bool
		// +ui:label=Card Numbers
		cards: *false | bool
		// +ui:label=JWTs
		jwts: *false | bool
		// +ui:label=Bearer Tokens
		bearerTokens: *false | bool
		// +ui:label=AWS Access Keys
		awsKeys: *false | bool
		// +ui:label=US Social Security Numbers
		usSsns: *false | bool
	}
	// +usage=More regular expressions to redact at the relay, in Rust's regex syntax, such as \bACME-[0-9]{8}\b
	// +ui:advanced
	// +ui:section=Redaction
	// +ui:label=Redact Patterns
	// +ui:placeholder=\bACME-[0-9]{8}\b
	redactPatterns?: [...=~"^[^'\n]+$" & !~"\\{\\{"]

	// +usage=Make a PodMonitor for the node agents (or the collector), so Prometheus scrapes the metrics the log-metrics trait makes from their port 9598, and with source datadog-agent the count of lines refused for claiming a namespace their log path doesn't match. Needs prometheus-operator's CRDs. The agents also carry prometheus.io/scrape annotations, for a Prometheus that reads those
	// +ui:advanced
	// +ui:label=Pod Monitor
	podMonitor: *false | bool

	// +usage=The relay that runs the platform's sinks
	// +ui:advanced
	// +ui:section=Relay
	// +ui:label=Relay
	relay: {
		// +usage=Relay replicas. The agents and aggregators spread their connections across them
		// +ui:label=Replicas
		replicas: *2 | int & >=1
		// +usage=Let teams' aggregators send to the platform's sinks through the relay, as well as the node agents
		// +ui:label=From Aggregators
		fromAggregators: *true | bool
	}

	// +usage=Namespaces whose logs a node agent of their own collects, apart from every other namespace's: for a team whose logs must never pass through the shared agent. Its own agent starts first; the shared agent lets go once it has run two minutes without a restart. Set a namespace false to hand it back the same way. Source vector only
	// +ui:advanced
	// +ui:section=Isolation
	// +ui:label=Dedicated Agents
	// +ui:type=SwitchMap
	dedicatedAgents?: [string]: bool

	// +usage=Refuse writes to the ConfigMaps the node agents read, other than KubeVela's, so a team can only change its logs through its Application. Needs Kubernetes 1.30 or later
	// +ui:advanced
	// +ui:section=Isolation
	// +ui:label=Admission Policy
	admissionPolicy: {
		// +usage=Install the ValidatingAdmissionPolicy
		// +ui:label=Enabled
		enabled: *true | bool
		// +usage=Users and service accounts allowed to write them, besides KubeVela's controller
		// +ui:label=Also Allowed
		// +ui:placeholder=system:serviceaccount:flux-system:kustomize-controller
		allowed?: [...string]
	}

	// +usage=CPU and memory for the node agent on each node, or each collector pod with source datadog-agent. Default: 50m and 64Mi requested, 512Mi at most, since Vector peaks well above its working size as it starts
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Resources
	resources?: {
		// +usage=What each agent is guaranteed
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
		// +usage=The most each agent may use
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
	// +usage=Run the node agent only on nodes with these labels. A node without one has no logs collected. With source datadog-agent, where the collector runs
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Taints the node agent tolerates, so it collects logs on nodes kept for other work too. With source datadog-agent, the collector's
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
	// +usage=Kubernetes affinity rules for the node agent, or the collector with source datadog-agent, as in a pod spec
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
	// +usage=PriorityClass for the node agent, or the collector with source datadog-agent, so it keeps running on a full node
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Priority Class
	priorityClassName?: string
	// +usage=Registry to pull Vector's images from, such as a mirror
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com/timberio
	imageRegistry?: string
	// +usage=Secrets in the vector namespace for pulling Vector's images from a private registry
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

// A platform sink. Credentials are keys of the Secret vector-sink-credentials in the vector namespace, which the
// platform team creates before enabling the addon.
#Sink: {
	// +usage=Name teams send to it by: in a logs trait's sinks, or an aggregator's platform sink
	// +ui:label=Name
	// +ui:placeholder=platform-loki
	name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	// +usage=Kind of sink
	// +ui:label=Type
	type: "loki" | "elasticsearch" | "http" | "s3" | "datadog" | "console"
	// +usage=Where to send: the Loki, Elasticsearch or HTTP endpoint
	// +ui:label=Endpoint
	// +ui:placeholder=http://loki.o11y:3100
	// +ui:showWhen=type in ["loki", "elasticsearch", "http"]
	endpoint?: string
	// +usage=S3 bucket
	// +ui:label=Bucket
	// +ui:showWhen=type == "s3"
	bucket?: string
	// +usage=S3 region
	// +ui:label=Region
	// +ui:showWhen=type == "s3"
	region?: string
	// +usage=Datadog site to send to, such as datadoghq.eu. Default: datadoghq.com
	// +ui:label=Site
	// +ui:placeholder=datadoghq.com
	// +ui:showWhen=type == "datadog"
	site?: string
	// +usage=Keys of the Secret vector-sink-credentials in the vector namespace holding the sink's credentials
	// +ui:label=Credentials
	credentials?: {
		// +usage=Key holding the user name, for basic auth on Loki, Elasticsearch or HTTP
		// +ui:label=User Key
		user?: string
		// +usage=Key holding the password, for basic auth
		// +ui:label=Password Key
		password?: string
		// +usage=Key holding the access key ID, for S3
		// +ui:label=Access Key ID Key
		accessKeyId?: string
		// +usage=Key holding the secret access key, for S3
		// +ui:label=Secret Access Key Key
		secretAccessKey?: string
		// +usage=Key holding the API key, for Datadog
		// +ui:label=API Key Key
		apiKey?: string
	}
}
