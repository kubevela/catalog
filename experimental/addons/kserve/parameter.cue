parameter: {
	// +usage=KServe chart version, for every chart the addon installs: exact, or a range within one 0.x minor, such as ~v0.21.0, at v0.21.0 or later. A range upgrades KServe whenever a newer chart in it is published, and takes installWith flux or argo: the vela installer pulls KServe's OCI charts by exact version
	// +ui:label=Version
	// +ui:placeholder=v0.21.0, or a range such as ~v0.21.0
	version: *"v0.21.0" | string
	// +usage=Deploy to the named clusters. Leave empty to deploy to every cluster. cert-manager, which KServe needs, is enabled for the same clusters
	// +ui:optionsFrom=clusters
	// +ui:label=Clusters
	clusters?: [...string]
	// +usage=How a model runs when it names no mode of its own. Standard: a Deployment, a Service and a HorizontalPodAutoscaler per model, needing only cert-manager. Knative: scales to zero and keeps revisions, and needs Knative Serving and Istio already running
	// +ui:label=Deployment Mode
	deploymentMode: *"Standard" | "Knative"
	// +usage=Install KServe's serving runtimes for scikit-learn, XGBoost, LightGBM, TensorFlow, PyTorch, ONNX and Triton, Hugging Face, MLflow and more, so a model needs only its format
	// +ui:label=Serving Runtimes
	runtimes: *true | bool
	// +usage=Install the LLMInferenceService controller (llm-d) and its presets, and the kserve/v1alpha1/llm-inference-service component. Needs a Gateway API implementation (see gatewayAPI) and a Gateway. Needs installWith flux or argo for now
	// +ui:label=LLM Serving
	llm: *false | bool
	// +usage=Where the Gateway API comes from, with llm. envoy-gateway: the addon depends on the envoy-gateway addon, which brings the Gateway API CRDs and an implementation. existing: the cluster already runs one, such as k3s's Traefik or Istio
	// +ui:label=Gateway API
	gatewayAPI: *"envoy-gateway" | "existing"
	// +usage=Add Prometheus scrape annotations to each model's pods, with the model server's and KServe's metrics aggregated on one port
	// +ui:label=Monitoring
	monitoring: *false | bool
	// +usage=Keep KServe's CRDs, and so every model, when the addon is disabled
	// +ui:advanced
	// +ui:label=Keep CRDs
	keepCRDs: *true | bool

	// +usage=How models are reached from outside the cluster. none: inside the cluster only, at each model's Service. ingress: a Kubernetes Ingress per model, of ingressClassName. gateway: an HTTPRoute per model on a Gateway API gateway you name
	// +ui:section=Exposure
	// +ui:label=Expose With
	ingress: *"none" | "ingress" | "gateway"
	// Each shows in VelaUX only for its own choice of ingress.
	if ingress == "ingress" {
		// +usage=Ingress class for each model's Ingress, such as traefik or nginx. Default: istio
		// +ui:section=Exposure
		// +ui:label=Ingress Class
		// +ui:placeholder=istio
		ingressClassName?: string
	}
	if ingress == "gateway" {
		// +usage=Gateway API gateway each model's HTTPRoute attaches to, as namespace/name. The gateway must already exist
		// +ui:section=Exposure
		// +ui:label=Gateway
		// +ui:placeholder=envoy-gateway-system/kserve
		gateway?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?/[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	}
	// +usage=Domain each model's host name is made under: sklearn-iris in ml-demo becomes sklearn-iris-ml-demo.example.com
	// +ui:section=Exposure
	// +ui:label=Domain
	// +ui:placeholder=models.example.com
	domain: *"example.com" | string
	// +usage=Scheme of the URL each model reports in its status
	// +ui:section=Exposure
	// +ui:label=URL Scheme
	urlScheme: *"http" | "https"

	// +usage=CPU and memory for a model that names none of its own. Default: 1 CPU and 2Gi, requested and limited
	// +ui:advanced
	// +ui:section=Models
	// +ui:label=Default Model Resources
	defaultResources?: {
		// +usage=What each model is guaranteed
		// +ui:label=Requests
		requests?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:placeholder=1
			// +ui:label=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:placeholder=2Gi
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
		// +usage=The most each model may use
		// +ui:label=Limits
		limits?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:placeholder=1
			// +ui:label=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:placeholder=2Gi
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
	}

	// +usage=Where models with an s3:// storage URI are read from, if not AWS S3 itself, such as MinIO or another S3-compatible store. Credentials go on a model's service account
	// +ui:advanced
	// +ui:section=Storage
	// +ui:label=S3
	s3?: {
		// +usage=S3 endpoint, as host:port
		// +ui:label=Endpoint
		// +ui:placeholder=minio.minio.svc:9000
		endpoint?: string
		// +usage=S3 region
		// +ui:label=Region
		// +ui:placeholder=us-east-1
		region?: string
		// +usage=Reach the endpoint over HTTPS
		// +ui:label=Use HTTPS
		useHttps?: bool
		// +usage=Check the endpoint's TLS certificate
		// +ui:advanced
		// +ui:label=Verify SSL
		verifySSL?: bool
		// +usage=Address a bucket as a host name under the endpoint, rather than as the first part of the path
		// +ui:advanced
		// +ui:label=Virtual Bucket
		useVirtualBucket?: bool
		// +usage=Read public buckets without credentials
		// +ui:advanced
		// +ui:label=Anonymous Credentials
		useAnonymousCredential?: bool
	}

	// +usage=CPU and memory for each KServe controller. Default: 100m and 300Mi, requested and limited, so a request above that needs its limit raised too
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Resources
	resources?: {
		// +usage=What each controller is guaranteed
		// +ui:label=Requests
		requests?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:placeholder=100m
			// +ui:label=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:placeholder=300Mi
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
		// +usage=The most each controller may use
		// +ui:label=Limits
		limits?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:placeholder=100m
			// +ui:label=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:placeholder=300Mi
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
	}
	// +usage=Run the KServe controllers only on nodes with these labels. Models take their own
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Taints the KServe controllers tolerate, so they can run on nodes kept for them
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
	// +usage=Kubernetes affinity rules for the KServe controllers, as in a pod spec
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
	// +usage=Registry to pull KServe's own images from instead of Docker Hub, such as a mirror: the controllers, storage initializer, agent, router and the kserve/* runtimes. Third-party runtime images (TensorFlow Serving, Triton, MLServer, TorchServe, vLLM) and the LLM presets' images stay as they are; override them through values
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com
	imageRegistry?: string
	// +usage=Secrets in the kserve namespace holding the credentials to pull the KServe controllers' images. Models pull theirs with their own service account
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
