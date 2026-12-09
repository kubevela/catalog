package main

_install: {
	name:      "kaito-workspace"
	namespace: parameter.namespace
	chart: {
		source:  "workspace"
		repoURL: "https://kaito-project.github.io/kaito/charts/kaito"
		version: parameter.version
		// 0.13.0 moved an InferenceSet's node selector to template.resource, which kaito/v1alpha1/model-set writes.
		minVersion: "0.13.0"
	}
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		nodeProvisioner: *parameter.nodeProvisioner | _
		// The controller reads byo from the gate, and the chart installs GPU feature discovery on it.
		featureGates: disableNodeAutoProvisioning: *(parameter.nodeProvisioner == "byo") | _
		if parameter.featureGates != _|_ {
			featureGates: {for k, v in parameter.featureGates {"\(k)": *v | _}}
		}
		cloudProviderName: *parameter.cloudProvider | _
		clusterName:       *parameter.clusterName | _
		if parameter.karpenter != _|_ {
			karpenterProvider: *parameter.karpenter.provider | _
			if parameter.karpenter.provider == "aws" if parameter.karpenter.aws.nodeRole != _|_ {
				let Discovery = [{tags: "karpenter.sh/discovery": parameter.clusterName}]
				karpenterProviders: aws: *{
					group:        "karpenter.k8s.aws"
					kind:         "EC2NodeClass"
					version:      "v1"
					resourceName: "ec2nodeclasses"
					nodeClasses: [{
						name:    "default"
						default: true
						spec: {
							role: parameter.karpenter.aws.nodeRole
							amiSelectorTerms: [{alias: "al2023@latest"}]
							blockDeviceMappings: [{
								deviceName: "/dev/xvda"
								ebs: {volumeSize: parameter.karpenter.aws.volumeSize, volumeType: "gp3", deleteOnTermination: true}
							}]
							subnetSelectorTerms:        Discovery
							securityGroupSelectorTerms: Discovery
						}
					}]
				} | _
			}
		}
		"gpu-feature-discovery": {
			gfd: enabled: *parameter.gpuFeatureDiscovery | _
			nfd: enabled: *parameter.gpuFeatureDiscovery | _
		}
		nvidiaDevicePlugin: enabled:       *parameter.devicePlugin | _
		localCSIDriver: useLocalCSIDriver: *parameter.localNVMe | _
		spotInstance: enabled:             *parameter.spotInstances | _
		logging: level:                    *parameter.logLevel | _
		replicaCount: *parameter.replicas | _
		if parameter.resources != _|_ {
			resources: *parameter.resources | _
		}
		if parameter.nodeSelector != _|_ {
			nodeSelector: *parameter.nodeSelector | _
		}
		if parameter.tolerations != _|_ {
			tolerations: *parameter.tolerations | _
		}
		if parameter.affinity != _|_ {
			affinity: *parameter.affinity | _
		}
		if parameter.imageRegistry != _|_ {
			// Each image keeps its path under the mirror; the device plugin's value is a whole reference, tag included.
			let R = parameter.imageRegistry
			image: repository: *"\(R)/aks/kaito/workspace" | _
			presetRegistryName: *"\(R)/aks/kaito" | _
			nvidiaDevicePlugin: image: *"\(R)/oss/v2/nvidia/k8s-device-plugin:v0.20.1-5" | _
			"gpu-feature-discovery": {
				image: repository: *"\(R)/oss/v2/nvidia/k8s-device-plugin" | _
				nfd: image: repository: *"\(R)/oss/v2/kubernetes-sigs/node-feature-discovery" | _
			}
		}
		if parameter.imagePullSecrets != _|_ {
			let S = [for n in parameter.imagePullSecrets {name: n}]
			imagePullSecrets: *S | _
			"gpu-feature-discovery": {
				imagePullSecrets: *S | _
				nfd: imagePullSecrets: *S | _
			}
		}
	}
	// The chart has no CRD keep setting of its own, so only the vela installer keeps them.
	keepCRDs: parameter.keepCRDs
}

// Addon templates take no errs: the first problem is refused as a conflict whose path is the message.
_problems: [
	if parameter.featureGates.disableNodeAutoProvisioning != _|_ {
		"set nodeProvisioner instead: byo turns node auto-provisioning off"
	},
	if (parameter.featureGates.ModelStreaming & true) != _|_ if (parameter.featureGates.ModelMirror & true) == _|_ {
		"ModelStreaming needs ModelMirror: the controller refuses to start without it"
	},
	if parameter.karpenter != _|_ if parameter.nodeProvisioner != "karpenter" {
		"karpenter applies only with nodeProvisioner karpenter"
	},
	if parameter.karpenter != _|_ if parameter.nodeProvisioner == "karpenter" if parameter.karpenter.provider == "aws" if parameter.karpenter.aws.nodeRole == _|_ {
		"Karpenter on AWS needs karpenter.aws.nodeRole, the KarpenterNodeRole-<cluster> role"
	},
	if parameter.karpenter != _|_ if parameter.nodeProvisioner == "karpenter" if parameter.karpenter.provider == "aws" if parameter.cloudProvider != "aws" {
		"Karpenter on AWS needs cloudProvider aws"
	},
	if parameter.spotInstances && parameter.cloudProvider != "azure" {
		"spotInstances is the Azure Spot toleration; for Karpenter spot, set capacityType on the model"
	},
]
if len(_problems) > 0 {
	_refuse: "\(_problems[0])": true & false
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}, resourceTopology]
		policies: [for p in _install.policies {p}, {
			type: "topology"
			name: "deploy-kaito"
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusterLabelSelector: {}}
			}
		}]
	}
}
