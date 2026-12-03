import "vela/test"

_store: {
	definition: "external-secrets/v1alpha1/store"
	context: {name: "vault", namespace: "shop"}
}

"a namespaced AWS Secrets Manager store, signing in with the account's workload identity": test.#ComponentRender & _store & {
	parameter: aws: {
		service: "SecretsManager"
		region:  "eu-west-1"
		auth: jwt: serviceAccountRef: name: "shop-secrets"
	}
	expect: output: {
		apiVersion: "external-secrets.io/v1"
		kind:       "SecretStore"
		metadata: name: "vault"
		spec: {
			provider: {
				aws: {
					service: "SecretsManager"
					region:  "eu-west-1"
					auth: {jwt: serviceAccountRef: name: "shop-secrets"} @exact()
				} @exact()
			} @exact()
			conditions?:      _|_
			refreshInterval?: _|_
		}
	}
}

"Parameter Store is the aws provider's other service": test.#ComponentRender & _store & {
	parameter: aws: {service: "ParameterStore", region: "us-east-1"}
	expect: output: spec: provider: aws: {service: "ParameterStore", region: "us-east-1", auth?: _|_}
}

"aws-access-key credentials fill in the references to the Config's Secret, in the store's namespace": test.#ComponentRender & _store & {
	parameter: {
		aws: {service: "SecretsManager", region: "eu-west-1"}
		credentials: {name: "shop-aws", type: "aws-access-key"}
	}
	expect: output: spec: provider: aws: auth: {
		secretRef: {
			accessKeyIDSecretRef: {name: "shop-aws", key: "access-key-id"} @exact()
			secretAccessKeySecretRef: {name: "shop-aws", key: "secret-access-key"} @exact()
		} @exact()
	} @exact()
}

"a cluster store names its credentials' namespace, the Application's by default, and limits who reads it": test.#ComponentRender & _store & {
	parameter: {
		scope: "cluster"
		aws: {service: "SecretsManager", region: "eu-west-1"}
		credentials: {name: "platform-aws", type: "aws-access-key"}
		allowedNamespaces: {names: ["shop", "billing"], selector: team: "payments"}
	}
	expect: output: {
		kind: "ClusterSecretStore"
		metadata: name: "vault"
		spec: {
			provider: aws: auth: secretRef: {
				accessKeyIDSecretRef: {name: "platform-aws", namespace: "shop", key: "access-key-id"}
				secretAccessKeySecretRef: {name: "platform-aws", namespace: "shop", key: "secret-access-key"}
			}
			conditions: [{
				namespaces: ["shop", "billing"]
				namespaceSelector: {matchLabels: team: "payments"} @exact()
				namespaceRegexes?: _|_
			}] @exact()
		}
	}
}

"a cluster store's credentials may come from another namespace": test.#ComponentRender & _store & {
	parameter: {
		scope:    "cluster"
		provider: "vault"
		vault: {server: "https://vault.example.com", path: "secret"}
		credentials: {name: "vault-token", type: "vault-token", namespace: "platform"}
		allowedNamespaces: regexes: ["^team-"]
	}
	expect: output: spec: {
		provider: vault: auth: tokenSecretRef: {name: "vault-token", namespace: "platform", key: "token"}
		conditions: [{namespaceRegexes: ["^team-"], namespaces?: _|_}]
	}
}

"vault with a token from a Config": test.#ComponentRender & _store & {
	parameter: {
		provider: "vault"
		vault: {server: "https://vault.example.com", path: "secret", version: "v2"}
		credentials: {name: "shop-vault", type: "vault-token"}
	}
	expect: output: spec: provider: {
		vault: {
			server:  "https://vault.example.com"
			path:    "secret"
			version: "v2"
			auth: {tokenSecretRef: {name: "shop-vault", key: "token"} @exact()} @exact()
		} @exact()
	} @exact()
}

"vault through Kubernetes auth needs no Config": test.#ComponentRender & _store & {
	parameter: {
		provider: "vault"
		vault: {
			server: "http://vault.vault.svc:8200"
			path:   "secret"
			auth: kubernetes: {mountPath: "kubernetes", role: "shop", serviceAccountRef: name: "shop"}
		}
	}
	expect: output: spec: provider: vault: auth: {
		kubernetes: {mountPath: "kubernetes", role: "shop", serviceAccountRef: name: "shop"} @exact()
	} @exact()
}

"an approle Config fills the secret ID beside the role ID the store gives": test.#ComponentRender & _store & {
	parameter: {
		provider: "openBao"
		openBao: {server: "https://bao.example.com", auth: appRole: {path: "approle", roleId: "shop-role"}}
		credentials: {name: "shop-bao", type: "vault-approle"}
	}
	expect: output: spec: provider: openBao: auth: appRole: {
		path:   "approle"
		roleId: "shop-role"
		secretRef: {name: "shop-bao", key: "secret-id"} @exact()
	} @exact()
}

"a userpass Config fills the password beside the username": test.#ComponentRender & _store & {
	parameter: {
		provider: "vault"
		vault: {server: "https://vault.example.com", auth: userPass: {path: "userpass", username: "shop"}}
		credentials: {name: "shop-vault", type: "vault-userpass"}
	}
	expect: output: spec: provider: vault: auth: userPass: {
		path:     "userpass"
		username: "shop"
		secretRef: {name: "shop-vault", key: "password"}
	}
}

"azure-service-principal credentials sign in as a service principal": test.#ComponentRender & _store & {
	parameter: {
		provider: "azurekv"
		azurekv: {vaultUrl: "https://shop.vault.azure.net", tenantId: "00000000-0000-0000-0000-000000000000"}
		credentials: {name: "shop-azure", type: "azure-service-principal"}
	}
	expect: output: spec: provider: azurekv: {
		vaultUrl: "https://shop.vault.azure.net"
		tenantId: "00000000-0000-0000-0000-000000000000"
		authType: "ServicePrincipal"
		authSecretRef: {
			clientId: {name: "shop-azure", key: "client-id"}
			clientSecret: {name: "shop-azure", key: "client-secret"}
		} @exact()
	} @exact()
}

"gcp-service-account-key credentials read the key from the Config": test.#ComponentRender & _store & {
	parameter: {
		provider: "gcpsm"
		gcpsm: projectID: "shop-prod"
		credentials: {name: "shop-gcp", type: "gcp-service-account-key"}
	}
	expect: output: spec: provider: gcpsm: {
		projectID: "shop-prod"
		auth: {secretRef: {secretAccessKeySecretRef: {name: "shop-gcp", key: "secret-access-credentials"}} @exact()} @exact()
	}
}

"a kubernetes store reads Secrets from another namespace through a service account": test.#ComponentRender & _store & {
	parameter: {
		provider: "kubernetes"
		kubernetes: {
			remoteNamespace: "shared-secrets"
			server: caProvider: {type: "ConfigMap", name: "kube-root-ca.crt", key: "ca.crt"}
			auth: serviceAccount: name: "shop-reader"
		}
	}
	expect: output: spec: provider: {
		kubernetes: {
			remoteNamespace: "shared-secrets"
			server: caProvider: {type: "ConfigMap", name: "kube-root-ca.crt", key: "ca.crt"}
			auth: {serviceAccount: name: "shop-reader"} @exact()
		} @exact()
	} @exact()
}

"a kubernetes-token Config signs in to another cluster": test.#ComponentRender & _store & {
	parameter: {
		provider: "kubernetes"
		kubernetes: {remoteNamespace: "default", server: url: "https://spoke.example.com:6443"}
		credentials: {name: "spoke-token", type: "kubernetes-token"}
	}
	expect: output: spec: provider: kubernetes: auth: {token: bearerToken: {name: "spoke-token", key: "token"}} @exact()
}

"onepassword-service-account credentials sign 1Password in": test.#ComponentRender & _store & {
	parameter: {
		provider: "onepasswordSDK"
		onepasswordSDK: vault: "shop"
		credentials: {name: "shop-1password", type: "onepassword-service-account"}
	}
	expect: output: spec: provider: onepasswordSDK: {
		vault: "shop"
		auth: {serviceAccountSecretRef: {name: "shop-1password", key: "token"}} @exact()
	} @exact()
}

"any other provider, typed, under other": test.#ComponentRender & _store & {
	parameter: {
		provider: "other"
		other: akeyless: {
			akeylessGWApiURL: "https://api.akeyless.io"
			authSecretRef: secretRef: {
				accessID: {name: "akeyless", key: "access-id"}
				accessType: {name: "akeyless", key: "access-type"}
				accessTypeParam: {name: "akeyless", key: "access-type-param"}
			}
		}
	}
	expect: output: spec: provider: {
		akeyless: {akeylessGWApiURL: "https://api.akeyless.io", authSecretRef: secretRef: accessID: name: "akeyless"}
	} @exact()
}

"the fake provider serves fixed values, for tests": test.#ComponentRender & _store & {
	parameter: {
		provider: "other"
		other: fake: data: [{key: "/shop/db", value: "not-a-secret"}]
	}
	expect: output: spec: provider: {fake: data: [{key: "/shop/db", value: "not-a-secret"}]} @exact()
}

"refuses other with no provider set": test.#ComponentRender & _store & {
	parameter: provider: "other"
	expect: error: =~"provider other needs exactly one provider under other, and has 0"
}

"refuses other with two providers set, naming them": test.#ComponentRender & _store & {
	parameter: {
		provider: "other"
		other: {
			doppler: auth: secretRef: dopplerToken: name: "doppler"
			fake: data: [{key: "a", value: "b"}]
		}
	}
	expect: error: =~"has 2: doppler, fake"
}

"refuses credentials of a type the provider can't read": test.#ComponentRender & _store & {
	parameter: {
		aws: {service: "SecretsManager", region: "eu-west-1"}
		credentials: {name: "shop-vault", type: "vault-token"}
	}
	expect: error: =~"credentials of type vault-token are for the vault or openBao provider, not aws"
}

"refuses a credentials namespace on a namespaced store": test.#ComponentRender & _store & {
	parameter: {
		aws: {service: "SecretsManager", region: "eu-west-1"}
		credentials: {name: "shop-aws", type: "aws-access-key", namespace: "platform"}
	}
	expect: error: =~"credentials.namespace is for a cluster store"
}

"refuses Vault headers, which would keep a token in the Application": test.#ComponentRender & _store & {
	parameter: {
		provider: "vault"
		vault: {server: "https://vault.example.com", headers: "X-Vault-Token": "s.abc"}
	}
	expect: error: =~"vault.headers would keep a secret's value in the Application"
}

"refuses a provider's inline value beside its secretRef": test.#ComponentRender & _store & {
	parameter: {
		provider: "other"
		other: scaleway: {
			region:    "fr-par"
			projectId: "p"
			accessKey: value: "SCWXXXX"
			secretKey: secretRef: {name: "scw", key: "secret-key"}
		}
	}
	expect: error: =~"other.scaleway.accessKey.value would keep a secret's value in the Application"
}

"refuses a provider the schema doesn't have": test.#ComponentRender & _store & {
	parameter: provider: "lastpass"
	expect: error: =~"lastpass"
}

"healthy once ESO has validated the store, with what it can do": test.#ComponentStatus & _store & {
	parameter: aws: {service: "SecretsManager", region: "eu-west-1"}
	observed: output: {
		kind: "SecretStore"
		status: {
			capabilities: "ReadWrite"
			conditions: [{type: "Ready", status: "True", reason: "Valid", message: "store validated"}]
		}
	}
	expect: {healthy: true, message: "Valid", details: {kind: "SecretStore", capabilities: "ReadWrite"}}
}

"not healthy when the store can't sign in, with ESO's reason": test.#ComponentStatus & _store & {
	parameter: aws: {service: "SecretsManager", region: "eu-west-1"}
	observed: output: {
		kind: "SecretStore"
		status: conditions: [{type: "Ready", status: "False", reason: "ValidationFailed", message: "unable to validate store: AccessDenied"}]
	}
	expect: {healthy: false, message: "ValidationFailed: unable to validate store: AccessDenied"}
}

"waiting before ESO has looked at it": test.#ComponentStatus & _store & {
	parameter: {scope: "cluster", aws: {service: "SecretsManager", region: "eu-west-1"}}
	observed: output: kind: "ClusterSecretStore"
	expect: {healthy: false, message: "Waiting for External Secrets to validate the store", details: kind: "ClusterSecretStore"}
}
