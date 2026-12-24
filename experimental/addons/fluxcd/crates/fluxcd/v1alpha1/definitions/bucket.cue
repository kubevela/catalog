bucket: {
	type:        "component"
	description: "An S3-compatible, Google Cloud Storage or Azure Blob Storage bucket Flux pulls, for Kustomizations or HelmReleases to share by sourceRef."
	attributes: {
		workload: {
			definition: {
				apiVersion: "source.toolkit.fluxcd.io/v1"
				kind:       "Bucket"
			}
			type: "buckets.source.toolkit.fluxcd.io"
		}
		status: {
			healthPolicy: #"""
				_ready: [if context.output.status.conditions != _|_ for c in context.output.status.conditions if c.type == "Ready" {c}]
				isHealth: len([for c in _ready if c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				_ready: [if context.output.status.conditions != _|_ for c in context.output.status.conditions if c.type == "Ready" {c}]
				message: [
					for c in _ready if c.status == "True" {"Ready"},
					for c in _ready if c.message != _|_ if c.message != "" {c.message},
					for c in _ready if c.reason != _|_ {c.reason},
					"Waiting for Flux",
				][0]
				"""#
			details: #"""
				if context.output.status.artifact.revision != _|_ {revision: context.output.status.artifact.revision}
				if context.output.status.artifact.lastUpdateTime != _|_ {updated: context.output.status.artifact.lastUpdateTime}
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "source.toolkit.fluxcd.io/v1"
		kind:       "Bucket"
		metadata: name: context.name
		spec: {
			bucketName: parameter.bucketName
			endpoint:   parameter.endpoint
			interval:   parameter.interval
			if parameter.provider != "generic" {provider: parameter.provider}
			if parameter.region != _|_ {region: parameter.region}
			if parameter.prefix != _|_ {prefix: parameter.prefix}
			if parameter.insecure {insecure: true}
			if parameter.secretRef != _|_ {secretRef: name: parameter.secretRef}
			if parameter.ignore != _|_ {ignore: parameter.ignore}
			if parameter.suspend {suspend: true}
		}
	}

	parameter: {
		// +usage=Name of the bucket
		// +ui:label=Bucket Name
		// +ui:placeholder=manifests
		bucketName: string
		// +usage=Storage endpoint, a host and optional port without a scheme, such as s3.amazonaws.com or minio.minio.svc:9000
		// +ui:label=Endpoint
		// +ui:placeholder=s3.amazonaws.com
		endpoint: =~"^[^/:]+(:[0-9]+)?$"
		// +usage=Which storage API to use and how to sign in: generic for any S3-compatible store with a Secret, or aws, gcp or azure for the cloud's own, with the cloud identity when no Secret is given
		// +ui:label=Provider
		provider: *"generic" | "aws" | "gcp" | "azure"
		// +usage=Bucket region, where the provider needs one
		// +ui:label=Region
		region?: string
		// +usage=Fetch only the objects under this prefix
		// +ui:label=Prefix
		prefix?: string
		// +usage=Secret in the component's namespace with the credentials: accesskey and secretkey for S3, serviceaccount for GCP, or the Azure account keys
		// +ui:label=Secret
		// +ui:type=SecretSelect
		secretRef?: string
		// +usage=Connect over plain HTTP instead of HTTPS
		// +ui:advanced
		// +ui:label=Insecure
		insecure: *false | bool
		// +usage=How often Flux pulls the bucket, such as 5m
		// +ui:label=Interval
		// +ui:placeholder=5m
		interval: *"5m" | =~"^([0-9]+(\\.[0-9]+)?(h|m|s|ms))+$"
		// +usage=Paths to leave out of the artifact, in .gitignore format
		// +ui:advanced
		// +ui:label=Ignore
		ignore?: string
		// +usage=Stop pulling the bucket, keeping the last artifact
		// +ui:advanced
		// +ui:label=Suspend
		suspend: *false | bool
	}
}
