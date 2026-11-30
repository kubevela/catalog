import "vela/test"

// The identity a crate install stamps on each of the kaito crate's v1alpha1 definitions, which Applications name as
// kaito/v1alpha1/<name>.
_crate: {
	kind:  string
	_name: string
	metadata: {
		name: "kaito-v1alpha1-\(_name)"
		labels: {
			"definition.oam.dev/crate":             "kaito"
			"definition.oam.dev/crate-api-version": "v1alpha1"
			"definition.oam.dev/name":              _name
		}
		annotations: "definition.oam.dev/crate-full-name": "kaito-v1alpha1-\(_name)"
	}
	spec: {crate: "kaito", apiVersion: "v1alpha1"}
}

// The crate's install: an Application holding the v1alpha1 line's definitions.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-kaito"
	spec: components: [{
		name: "kaito-v1alpha1-defs"
		properties: objects: [
			_crate & {kind: "TraitDefinition", _name: "adapter"},
			_crate & {kind: "ComponentDefinition", _name: "model-set"},
			_crate & {kind: "ComponentDefinition", _name: "model"},
			_crate & {kind: "ComponentDefinition", _name: "tuning"},
		]
	}]
}]

// No component installs the chart.
_noChart: spec: components: [{type: "helmchart"}] @contains() @not()

"installs the pinned chart on bring-your-own GPU nodes": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "kaito-workspace": {
			type: "helmchart"
			properties: {
				chart: {source: "workspace", repoURL: "https://kaito-project.github.io/kaito/charts/kaito", version: "0.13.0"}
				release: {name: "kaito-workspace", namespace: "kaito-workspace"}
				values: {
					nodeProvisioner: "byo"
					featureGates: disableNodeAutoProvisioning: true
					cloudProviderName: "azure"
					clusterName:       "kaito"
					localCSIDriver: useLocalCSIDriver: false
					nvidiaDevicePlugin: enabled:       true
					"gpu-feature-discovery": {gfd: enabled: true, nfd: enabled: true}
					spotInstance: enabled: false
					logging: level:        "error"
					replicaCount:       1
					karpenterProvider?: _|_
					imagePullSecrets?:  _|_
				}
			}
		}
		components: "crate-kaito": _crateDefs
		definitions: {} @exact()
	}
}

"ships the resource topology, so the resource graph reaches the pods KAITO creates": test.#AddonRender & {
	addon: ".."
	expect: components: "kaito-resource-topology": {
		type: "k8s-objects"
		properties: objects: [{
			apiVersion: "v1"
			kind:       "ConfigMap"
			metadata: {
				name:      "kaito-topology"
				namespace: "vela-system"
				labels: {"rules.oam.dev/resources": "true", "rules.oam.dev/resource-format": "json"}
			}
			data: rules: =~#""kind":"Workspace""# & =~#""kind":"InferenceSet""# & =~#""kind":"StatefulSet""#
		}]
	}
}

"deploys to every cluster unless clusters are named": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		policies: [{type: "topology", properties: clusterLabelSelector: {}}] @contains()
	}
}

"deploys to the named clusters": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["local"]
	expect: application: spec: {
		policies: [{type: "topology", properties: clusters: ["local"]}] @contains()
	}
}

"chartInstall false installs no chart, but still ships the definitions and the topology": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		application: _noChart
		components: "kaito-resource-topology": type: "k8s-objects"
		components: "crate-kaito": _crateDefs
	}
}

"installWith flux renders a HelmRelease with the same values": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: components: "kaito-workspace": {
		type: "k8s-objects"
		properties: objects: [{
			kind: "HelmRepository"
			spec: url: "https://kaito-project.github.io/kaito/charts/kaito"
		}, {
			kind: "HelmRelease"
			spec: {
				releaseName:     "kaito-workspace"
				targetNamespace: "kaito-workspace"
				chart: spec: {chart: "workspace", version: "0.13.0"}
				values: {nodeProvisioner: "byo", featureGates: disableNodeAutoProvisioning: true}
				postRenderers: [{kustomize: patches: [{
					target: kind: "CustomResourceDefinition"
					patch: =~"helm.sh/resource-policy: keep"
				}]}]
			}
		}]
	}
}

"keepCRDs false installs with Flux without the keep post-renderer": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", keepCRDs: false}
	expect: components: "kaito-workspace": properties: objects: [_, {spec: postRenderers?: _|_}]
}

"installWith argo renders an Argo CD Application": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: components: "kaito-workspace": properties: objects: [{
		kind: "Application"
		spec: {
			source: {chart: "workspace", targetRevision: "0.13.0", helm: {releaseName: "kaito-workspace", values: =~"nodeProvisioner: byo"}}
			destination: namespace: "kaito-workspace"
		}
	}]
}

"leaves CRDs to Flux, so no keep policy": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: application: spec: {
		policies: [{name: "kaito-workspace-keep-crds"}] @contains() @not()
	}
}

"keeps the CRDs, and every Workspace, when the addon is disabled": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		policies: [{
			name: "kaito-workspace-keep-crds"
			type: "garbage-collect"
			properties: rules: [{
				selector: {componentNames: ["kaito-workspace"], resourceTypes: ["CustomResourceDefinition"]}
				strategy: "never"
			}]
		}] @contains()
	}
}

"the vela installer replaces the chart's CRDs rather than patching them, since a patch records a last-applied annotation": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		policies: [{
			name: "kaito-workspace-replace-crds"
			type: "resource-update"
			properties: rules: [{
				selector: {componentNames: ["kaito-workspace"], resourceTypes: ["CustomResourceDefinition"]}
				strategy: op: "replace"
			}]
		}] @contains()
	}
}

"Flux gets no replace policy": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: application: spec: {
		policies: [{name: "kaito-workspace-replace-crds"}] @contains() @not()
	}
}

"the chart comes from KAITO's HTTP repository, by name": test.#AddonRender & {
	addon: ".."
	expect: components: "kaito-workspace": properties: {
		chart: {
			source:  "workspace"
			repoURL: "https://kaito-project.github.io/kaito/charts/kaito"
			version: "0.13.0"
		} @exact()
	}
}

"keepCRDs false lets disabling remove the CRDs": test.#AddonRender & {
	addon: ".."
	parameter: keepCRDs: false
	expect: application: spec: {
		policies: [{name: "kaito-workspace-keep-crds"}] @contains() @not()
	}
}

"an exact version and a mirror override the pinned ones": test.#AddonRender & {
	addon: ".."
	parameter: {version: "0.13.1", chart: repoURL: "https://charts.example.com/kaito"}
	expect: components: "kaito-workspace": properties: chart: {
		source:  "workspace"
		repoURL: "https://charts.example.com/kaito"
		version: "0.13.1"
	}
}

"takes a range, passed to the installer as written": test.#AddonRender & {
	addon: ".."
	parameter: version: "~0.13.0"
	expect: components: "kaito-workspace": properties: chart: version: "~0.13.0"
}

"refuses a range that spans more than one 0.x minor": test.#AddonRender & {
	addon: ".."
	parameter: {version: ">=0.13 <1", installWith: "flux"}
	expect: error: =~"version >=0.13 <1 spans more than one 0.x minor"
}

"refuses a chart older than 0.13.0": test.#AddonRender & {
	addon: ".."
	parameter: version: "0.12.2"
	expect: error:      =~"version 0.12.2 is older than 0.13.0, the oldest this addon supports"
}

"refuses a version it cannot read": test.#AddonRender & {
	addon: ".."
	parameter: version: "latest"
	expect: error:      =~"version latest is not a chart version or a range"
}

"releaseName adopts a release installed by the chart README's name": test.#AddonRender & {
	addon: ".."
	parameter: releaseName: "workspace"
	expect: components: "kaito-workspace": properties: release: {name: "workspace", namespace: "kaito-workspace"}
}

"the release follows the namespace": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "ai-system"
	expect: components: "kaito-workspace": properties: release: namespace: "ai-system"
}

"nodeProvisioner karpenter turns node auto-provisioning on": test.#AddonRender & {
	addon: ".."
	parameter: nodeProvisioner: "karpenter"
	expect: components: "kaito-workspace": properties: values: {
		nodeProvisioner: "karpenter"
		featureGates: disableNodeAutoProvisioning: false
		karpenterProvider?: _|_
	}
}

"nodeProvisioner azure-gpu-provisioner turns node auto-provisioning on": test.#AddonRender & {
	addon: ".."
	parameter: nodeProvisioner: "azure-gpu-provisioner"
	expect: components: "kaito-workspace": properties: values: {
		nodeProvisioner: "azure-gpu-provisioner"
		featureGates: disableNodeAutoProvisioning: false
	}
}

"refuses a node provisioner KAITO does not have": test.#AddonRender & {
	addon: ".."
	parameter: nodeProvisioner: "cluster-autoscaler"
	expect: error:              =~"nodeProvisioner"
}

"cloudProvider picks KAITO's GPU table": test.#AddonRender & {
	addon: ".."
	parameter: cloudProvider: "arc"
	expect: components: "kaito-workspace": properties: values: cloudProviderName: "arc"
}

"clusterName names the cluster to KAITO": test.#AddonRender & {
	addon: ".."
	parameter: clusterName: "prod-eu"
	expect: components: "kaito-workspace": properties: values: clusterName: "prod-eu"
}

"karpenter on Azure keeps the chart's node classes": test.#AddonRender & {
	addon: ".."
	parameter: {nodeProvisioner: "karpenter", karpenter: provider: "azure"}
	expect: components: "kaito-workspace": properties: values: {
		karpenterProvider:   "azure"
		karpenterProviders?: _|_
	}
}

"karpenter on AWS builds the EC2NodeClass upstream documents": test.#AddonRender & {
	addon: ".."
	parameter: {
		nodeProvisioner: "karpenter"
		cloudProvider:   "aws"
		clusterName:     "prod"
		karpenter: {provider: "aws", aws: nodeRole: "KarpenterNodeRole-prod"}
	}
	expect: components: "kaito-workspace": properties: values: {
		karpenterProvider: "aws"
		karpenterProviders: aws: {
			group:        "karpenter.k8s.aws"
			kind:         "EC2NodeClass"
			version:      "v1"
			resourceName: "ec2nodeclasses"
			nodeClasses: [{
				name:    "default"
				default: true
				spec: {
					role: "KarpenterNodeRole-prod"
					amiSelectorTerms: [{alias: "al2023@latest"}]
					blockDeviceMappings: [{deviceName: "/dev/xvda", ebs: {volumeSize: "300Gi", volumeType: "gp3", deleteOnTermination: true}}]
					subnetSelectorTerms: [{tags: "karpenter.sh/discovery": "prod"}]
					securityGroupSelectorTerms: [{tags: "karpenter.sh/discovery": "prod"}]
				}
			}]
		}
	}
}

"karpenter on AWS takes a volume size": test.#AddonRender & {
	addon: ".."
	parameter: {
		nodeProvisioner: "karpenter"
		cloudProvider:   "aws"
		karpenter: {provider: "aws", aws: {nodeRole: "KarpenterNodeRole-kaito", volumeSize: "500Gi"}}
	}
	expect: components: "kaito-workspace": properties: values: karpenterProviders: aws: nodeClasses: [{spec: blockDeviceMappings: [{ebs: volumeSize: "500Gi"}]}]
}

"refuses karpenter settings without nodeProvisioner karpenter": test.#AddonRender & {
	addon: ".."
	parameter: karpenter: provider: "azure"
	expect: error: =~"karpenter applies only with nodeProvisioner karpenter"
}

"refuses Karpenter on AWS without a node role": test.#AddonRender & {
	addon: ".."
	parameter: {nodeProvisioner: "karpenter", cloudProvider: "aws", karpenter: provider: "aws"}
	expect: error: =~"Karpenter on AWS needs karpenter.aws.nodeRole, the KarpenterNodeRole-<cluster> role"
}

"refuses Karpenter on AWS with another cloud provider": test.#AddonRender & {
	addon: ".."
	parameter: {nodeProvisioner: "karpenter", karpenter: {provider: "aws", aws: nodeRole: "KarpenterNodeRole-kaito"}}
	expect: error: =~"Karpenter on AWS needs cloudProvider aws"
}

"gpuFeatureDiscovery false leaves discovery to the GPU Operator": test.#AddonRender & {
	addon: ".."
	parameter: gpuFeatureDiscovery: false
	expect: components: "kaito-workspace": properties: values: "gpu-feature-discovery": {gfd: enabled: false, nfd: enabled: false}
}

"devicePlugin false leaves the device plugin to the GPU Operator": test.#AddonRender & {
	addon: ".."
	parameter: devicePlugin: false
	expect: components: "kaito-workspace": properties: values: nvidiaDevicePlugin: enabled: false
}

"localNVMe installs the local CSI driver": test.#AddonRender & {
	addon: ".."
	parameter: localNVMe: true
	expect: components: "kaito-workspace": properties: values: localCSIDriver: useLocalCSIDriver: true
}

"spotInstances adds the Azure Spot toleration": test.#AddonRender & {
	addon: ".."
	parameter: spotInstances: true
	expect: components: "kaito-workspace": properties: values: spotInstance: enabled: true
}

"refuses spotInstances off Azure": test.#AddonRender & {
	addon: ".."
	parameter: {cloudProvider: "aws", spotInstances: true}
	expect: error: =~"spotInstances is the Azure Spot toleration; for Karpenter spot, set capacityType on the model"
}

"featureGates merge over the chart's": test.#AddonRender & {
	addon: ".."
	parameter: featureGates: {enableMIG: true, ModelMirror: true}
	expect: components: "kaito-workspace": properties: values: featureGates: {
		disableNodeAutoProvisioning: true
		enableMIG:                   true
		ModelMirror:                 true
	}
}

"refuses disableNodeAutoProvisioning as a feature gate": test.#AddonRender & {
	addon: ".."
	parameter: featureGates: disableNodeAutoProvisioning: false
	expect: error: =~"set nodeProvisioner instead: byo turns node auto-provisioning off"
}

"refuses ModelStreaming without ModelMirror": test.#AddonRender & {
	addon: ".."
	parameter: featureGates: ModelStreaming: true
	expect: error: =~"ModelStreaming needs ModelMirror: the controller refuses to start without it"
}

"accepts ModelStreaming with ModelMirror": test.#AddonRender & {
	addon: ".."
	parameter: featureGates: {ModelStreaming: true, ModelMirror: true}
	expect: components: "kaito-workspace": properties: values: featureGates: {ModelStreaming: true, ModelMirror: true}
}

"logLevel sets the controller's logging": test.#AddonRender & {
	addon: ".."
	parameter: logLevel: "debug"
	expect: components: "kaito-workspace": properties: values: logging: level: "debug"
}

"replicas sets the controller's": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 2
	expect: components: "kaito-workspace": properties: values: replicaCount: 2
}

"refuses no replicas": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 0
	expect: error:       =~"parameter.replicas"
}

"resources apply to the controller": test.#AddonRender & {
	addon: ".."
	parameter: resources: {requests: {cpu: "20m", memory: "96Mi"}, limits: memory: "256Mi"}
	expect: components: "kaito-workspace": properties: values: resources: {requests: {cpu: "20m", memory: "96Mi"}, limits: memory: "256Mi"}
}

"refuses memory that is not a quantity": test.#AddonRender & {
	addon: ".."
	parameter: resources: limits: memory: "1 GB"
	expect: error: =~#"invalid value "1 GB""#
}

"placement applies to the controller": test.#AddonRender & {
	addon: ".."
	parameter: {
		nodeSelector: pool: "system"
		tolerations: [{key: "dedicated", value: "system", effect: "NoSchedule"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool", operator: "In", values: ["system"]}]}]
	}
	expect: components: "kaito-workspace": properties: values: {
		nodeSelector: pool: "system"
		tolerations: [{key: "dedicated", operator: "Equal", value: "system", effect: "NoSchedule"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool", operator: "In", values: ["system"]}]}]
	}
}

"refuses a toleration effect Kubernetes does not have": test.#AddonRender & {
	addon: ".."
	parameter: tolerations: [{key: "dedicated", effect: "NoRun"}]
	expect: error: =~"parameter tolerations.0.effect: .*conflicting values"
}

"imageRegistry moves every image to the mirror, keeping each path": test.#AddonRender & {
	addon: ".."
	parameter: imageRegistry: "registry.example.com"
	expect: components: "kaito-workspace": properties: values: {
		image: repository: "registry.example.com/aks/kaito/workspace"
		presetRegistryName: "registry.example.com/aks/kaito"
		nvidiaDevicePlugin: image: "registry.example.com/oss/v2/nvidia/k8s-device-plugin:v0.20.1-5"
		"gpu-feature-discovery": {
			image: repository: "registry.example.com/oss/v2/nvidia/k8s-device-plugin"
			nfd: image: repository: "registry.example.com/oss/v2/kubernetes-sigs/node-feature-discovery"
		}
	}
}

"imagePullSecrets reach the controller and the discovery pods": test.#AddonRender & {
	addon: ".."
	parameter: imagePullSecrets: ["mirror"]
	expect: components: "kaito-workspace": properties: values: {
		imagePullSecrets: [{name: "mirror"}]
		"gpu-feature-discovery": {
			imagePullSecrets: [{name: "mirror"}]
			nfd: imagePullSecrets: [{name: "mirror"}]
		}
	}
}

"values override what the parameters set": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, values: {replicaCount: 3, featureGates: vLLM: false}}
	expect: components: "kaito-workspace": properties: values: {
		replicaCount: 3
		featureGates: {vLLM: false, disableNodeAutoProvisioning: true}
	}
}

"values override a feature gate the parameter sets": test.#AddonRender & {
	addon: ".."
	parameter: {featureGates: enableMIG: true, values: featureGates: enableMIG: false}
	expect: components: "kaito-workspace": properties: values: featureGates: enableMIG: false
}

"refuses installWith without chartInstall": test.#AddonRender & {
	addon: ".."
	parameter: {chartInstall: false, installWith: "argo"}
	expect: error: =~"installWith has no effect with chartInstall false"
}
