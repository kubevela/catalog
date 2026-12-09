metadata: {
	name:        "s3-credentials"
	alias:       "S3 Credentials"
	description: "Credentials for an S3 bucket, or any S3-compatible store such as MinIO, for a TrainJob to fetch a dataset or model. Create it in the job's namespace and name it in the job's dataset or model credentials"
	sensitive:   true
	scope:       "project"
}

template: {
	// The Secret Trainer's initializers read through the TrainJob's secretRef, each key as an environment variable.
	output: {
		apiVersion: "v1"
		kind:       "Secret"
		metadata: {
			name:      context.name
			namespace: context.namespace
		}
		type: "Opaque"
		stringData: {
			ACCESS_KEY_ID:     parameter.accessKeyID
			SECRET_ACCESS_KEY: parameter.secretAccessKey
			if parameter.region != _|_ {REGION: parameter.region}
			if parameter.endpoint != _|_ {ENDPOINT: parameter.endpoint}
			if parameter.roleARN != _|_ {ROLE_ARN: parameter.roleARN}
		}
	}

	parameter: {
		// +usage=Access key ID
		// +ui:label=Access Key ID
		accessKeyID: =~"."
		// +usage=Secret access key
		// +ui:label=Secret Access Key
		// +ui:type=Password
		secretAccessKey: =~"."
		// +usage=The bucket's region, such as us-east-1
		// +ui:label=Region
		// +ui:placeholder=us-east-1
		region?: string
		// +usage=The store's endpoint, for one that isn't AWS, such as MinIO's
		// +ui:label=Endpoint
		// +ui:placeholder=http://minio.storage.svc:9000
		endpoint?: =~"^https?://"
		// +usage=An IAM role to assume with the keys
		// +ui:advanced
		// +ui:label=Role ARN
		roleARN?: =~"^arn:"
	}
}
