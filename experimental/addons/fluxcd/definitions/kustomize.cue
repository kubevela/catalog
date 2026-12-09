kustomize: {
	attributes: workload: type: "autodetects.core.oam.dev"
	description: "kustomize can fetching, building, updating and applying Kustomize manifests from Git repo or Bucket or OCI repo."
	type:        "component"
}

template: {
	output: {
		apiVersion: "kustomize.toolkit.fluxcd.io/v1"
		kind:       "Kustomization"
		metadata: {
			name:      context.name
			namespace: context.namespace
		}
		spec: {
			interval: parameter.pullInterval
			sourceRef: {
				if parameter.repoType == "git" {
					kind: "GitRepository"
				}
				if parameter.repoType == "oss" {
					kind: "Bucket"
				}
				if parameter.repoType == "oci" {
					kind: "OCIRepository"
				}
				if parameter.sourceName == _|_ {
					name: context.name
				}
				if parameter.sourceName != _|_ {
					name: parameter.sourceName
				}
				namespace: context.namespace
			}
			if parameter.decryption != _|_ {
				decryption: {
					provider: parameter.decryption.provider
					secretRef: {
						name: parameter.decryption.secretRef.name
					}
				}
			}
			path:    parameter.path
			suspend: parameter.suspend
			prune:   parameter.prune
			force:   parameter.force
			if parameter.targetNamespace != _|_ {
				targetNamespace: parameter.targetNamespace
			}
		}
	}

	outputs: {
		if parameter.sourceName == _|_ {
			repo: {
				metadata: {
					name:      context.name
					namespace: context.namespace
				}
				if parameter.repoType == "git" {
					apiVersion: "source.toolkit.fluxcd.io/v1"
					kind:       "GitRepository"
					spec: {
						url: parameter.url
						if parameter.git.branch != _|_ {
							ref: branch: parameter.git.branch
						}
						if parameter.git.commit != _|_ {
							ref: commit: parameter.git.commit
						}
						if parameter.git.name != _|_ {
							ref: name: parameter.git.name
						}
						if parameter.git.semver != _|_ {
							ref: semver: parameter.git.semver
						}
						if parameter.git.tag != _|_ {
							ref: tag: parameter.git.tag
						}
						_secret
						_sourceCommonArgs
					}
				}
				if parameter.repoType == "oss" {
					apiVersion: "source.toolkit.fluxcd.io/v1"
					kind:       "Bucket"
					spec: {
						endpoint:   parameter.url
						bucketName: parameter.oss.bucketName
						provider:   parameter.oss.provider
						if parameter.oss.region != _|_ {
							region: parameter.oss.region
						}
						_secret
						_sourceCommonArgs
					}
				}
				if parameter.repoType == "oci" {
					apiVersion: "source.toolkit.fluxcd.io/v1"
					kind:       "OCIRepository"
					spec: {
						url: parameter.url
						if parameter.oci.provider != _|_ {
							provider: parameter.oci.provider
						}
						if parameter.oci.tag != _|_ {
							ref: tag: parameter.oci.tag
						}
						if parameter.oci.semver != _|_ {
							ref: semver: parameter.oci.semver
						}
						if parameter.oci.digest != _|_ {
							ref: digest: parameter.oci.digest
						}
						_secret
						_sourceCommonArgs
					}
				}
			}
		}

		if parameter.imageRepository != _|_ {
			imageRepo: {
				apiVersion: "image.toolkit.fluxcd.io/v1"
				kind:       "ImageRepository"
				metadata: {
					name:      context.name
					namespace: context.namespace
				}
				spec: {
					image:    parameter.imageRepository.image
					interval: parameter.imageRepository.interval
					if parameter.imageRepository.secretRef != _|_ {
						secretRef: name: parameter.imageRepository.secretRef
					}
				}
			}

			imagePolicy: {
				apiVersion: "image.toolkit.fluxcd.io/v1"
				kind:       "ImagePolicy"
				metadata: {
					name:      context.name
					namespace: context.namespace
				}
				spec: {
					imageRepositoryRef: name: context.name
					policy: parameter.imageRepository.policy
					if parameter.imageRepository.filterTags != _|_ {
						filterTags: parameter.imageRepository.filterTags
					}
				}
			}

			imageUpdate: {
				apiVersion: "image.toolkit.fluxcd.io/v1"
				kind:       "ImageUpdateAutomation"
				metadata: {
					name:      context.name
					namespace: context.namespace
				}
				spec: {
					interval: parameter.imageRepository.interval
					sourceRef: {
						kind: "GitRepository"
						if parameter.sourceName == _|_ {
							name: context.name
						}
						if parameter.sourceName != _|_ {
							name: parameter.sourceName
						}
					}
					git: {
						checkout: ref: branch: parameter.git.branch
						commit: {
							author: {
								email: "kubevelabot@users.noreply.github.com"
								name:  "kubevelabot"
							}
							if parameter.imageRepository.commitMessage != _|_ {
								messageTemplate: "Update image automatically.\n" + parameter.imageRepository.commitMessage
							}
							if parameter.imageRepository.commitMessage == _|_ {
								messageTemplate: "Update image automatically."
							}
						}
						push: branch: parameter.git.branch
					}
					update: {
						path:     parameter.path
						strategy: "Setters"
					}
				}
			}
		}
	}

	_secret: {
		if parameter.secretRef != _|_ {
			secretRef: {
				name: parameter.secretRef
			}
		}
	}

	_sourceCommonArgs: {
		interval: parameter.pullInterval
		if parameter.timeout != _|_ {
			timeout: parameter.timeout
		}
	}
	parameter: {
		repoType: *"git" | "oss" | "oci"
		// +usage=The image repository for automatically update image to git
		imageRepository?: {
			// +usage=The image url
			image: string
			// +usage=The name of the secret containing authentication credentials
			secretRef?: string
			// +usage=Policy gives the particulars of the policy to be followed in selecting the most recent image.
			policy: {
				// +usage=Alphabetical set of rules to use for alphabetical ordering of the tags.
				alphabetical?: {
					// +usage=Order specifies the sorting order of the tags.
					// +usage=Given the letters of the alphabet as tags, ascending order would select Z, and descending order would select A.
					order?: "asc" | "desc"
				}
				// +usage=Numerical set of rules to use for numerical ordering of the tags.
				numerical?: {
					// +usage=Order specifies the sorting order of the tags.
					// +usage=Given the integer values from 0 to 9 as tags, ascending order would select 9, and descending order would select 0.
					order: "asc" | "desc"
				}
				// +usage=SemVer gives a semantic version range to check against the tags available.
				semver?: {
					// +usage=Range gives a semver range for the image tag; the highest version within the range that's a tag yields the latest image.
					range: string
				}
			}
			// +usage=FilterTags enables filtering for only a subset of tags based on a set of rules. If no rules are provided, all the tags from the repository will be ordered and compared.
			// +ui:advanced
			filterTags?: {
				// +usage=Extract allows a capture group to be extracted from the specified regular expression pattern, useful before tag evaluation.
				extract?: string
				// +usage=Pattern specifies a regular expression pattern used to filter for image tags.
				pattern?: string
			}
			// +usage=Text added to the commit message of each image update
			// +ui:advanced
			commitMessage?: string
			// +usage=Interval is the length of time to wait between scans of the image repository.
			// +ui:advanced
			interval: *"5m" | string
		}
		// +usage=The interval at which to check for repository/bucket and release updates, default to 5m
		// +ui:advanced
		pullInterval: *"5m" | string
		// +usage=The Git or Helm repository URL, OSS endpoint or OCI repo, accept HTTP/S or SSH address as git url
		url: string
		// +usage=The name of the secret containing authentication credentials
		secretRef?: string
		// +usage=The timeout for operations like download index/clone repository, optional
		// +ui:advanced
		timeout?: string
		// +usage=The name of the source already existed
		// +ui:advanced
		sourceName?: string

		// +ui:advanced
		decryption?: {
			// +usage=Determines which decrypt method to use. Defaults to sops
			provider: string
			secretRef: {
				// +usage=Decrypt secretRef to use
				name: string
			}
		}
		git?: {
			// +usage=The Git branch to checkout and monitor for changes, defaults to main branch
			branch?: *"main" | string
			// +usage=The Git commit to checkout and monitor for changes, takes precedence over all reference fields
			commit?: string
			// +usage=The Git reference name to checkout and monitor for changes, takes precendence over branch, tag and semver
			name?: string
			// +usage=Semver tag expression to checkout and monitor for changes, takes precedence over tag
			semver?: string
			// +usage=The Git tag to checkout and monitor for changes, takes precedence over branch
			tag?: string
		}
		oss?: {
			// +usage=The bucket's name, required if repoType is oss
			bucketName: string
			// +usage="generic" for Minio, Amazon S3, Google Cloud Storage, Alibaba Cloud OSS, "aws" for retrieve credentials from the EC2 service when credentials not specified, default "generic"
			provider: *"generic" | "aws"
			// +usage=The bucket region, optional
			region?: string
		}
		oci?: {
			// +usage=The OIDC provider used for authentication purposes.The generic provider can be used for public repositories or when static credentials are used for authentication, either with spec.secretRef or spec.serviceAccountName
			provider: *"generic" | "azure" | "aws" | "gcp"
			// +usage=The image tag
			tag?: string
			// +usage=The image digest, takes precedence over all fields.
			digest?: string
			// +usage=Semver tag expression to checkout and monitor for changes, takes precedence over tag
			semver?: string
		}
		//+usage=Path to the directory containing the kustomization.yaml file, or the set of plain YAMLs a kustomization.yaml should be generated for.
		path: string
		//+usage=Whether to delete objects that have already been applyed
		prune: *true | bool
		//+usage=This flag tells the controller to suspend subsequent kustomize executions, it does not apply to already started executions. Defaults to false.
		// +ui:advanced
		suspend: *false | bool
		//+usage=Force instructs the controller to recreate resources when patching fails due to an immutable field change.
		// +ui:advanced
		force: *false | bool
		//+usage=TargetNamespace sets or overrides the namespace in the kustomization.yaml file, optional
		targetNamespace?: string
	}
}
