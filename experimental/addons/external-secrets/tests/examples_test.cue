// Each case renders the YAML its docs/definitions/ page shows, character for character: change the two together.

import (
	"encoding/yaml"
	"vela/test"
)

_ex1: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-secrets
	  namespace: shop
	spec:
	  components:
	    - name: shop-secrets
	      type: external-secrets/v1alpha1/store
	      properties:
	        provider:
	          kubernetes:
	            remoteNamespace: platform-secrets
	            server:
	              caProvider:
	                type: ConfigMap
	                name: kube-root-ca.crt
	                key: ca.crt
	            auth:
	              serviceAccount:
	                name: eso-reader
	"""#)

"the store page's example renders: a namespace's store, reading another namespace on the same cluster": test.#ComponentRender & {
	definition: _ex1.spec.components[0].type
	context: {name: _ex1.spec.components[0].name, namespace: _ex1.metadata.namespace}
	parameter: _ex1.spec.components[0].properties
	expect: output: {
		kind: "SecretStore"
		spec: provider: kubernetes: {
			remoteNamespace: "platform-secrets"
			server: caProvider: {type: "ConfigMap", name: "kube-root-ca.crt", key: "ca.crt"}
			auth: serviceAccount: name: "eso-reader"
		}
	}
}

_ex2: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: platform-secrets
	  namespace: vela-system
	spec:
	  components:
	    - name: aws
	      type: external-secrets/v1alpha1/store
	      properties:
	        scope: cluster
	        provider:
	          aws:
	            service: SecretsManager
	            region: eu-west-1
	        credentials:
	          name: aws-eso
	          type: aws-access-key
	        allowedNamespaces:
	          selector:
	            team: shop
	"""#)

"the store page's example renders: a cluster store on AWS Secrets Manager, signing in with a Config": test.#ComponentRender & {
	definition: _ex2.spec.components[0].type
	context: {name: _ex2.spec.components[0].name, namespace: _ex2.metadata.namespace}
	parameter: _ex2.spec.components[0].properties
	expect: output: {
		kind: "ClusterSecretStore"
		spec: {
			provider: aws: {
				service: "SecretsManager"
				region:  "eu-west-1"
				auth: secretRef: {
					accessKeyIDSecretRef: {name: "aws-eso", namespace: "vela-system", key: "access-key-id"}
					secretAccessKeySecretRef: {name: "aws-eso", namespace: "vela-system", key: "secret-access-key"}
				}
			}
			conditions: [{namespaceSelector: matchLabels: team: "shop"}]
		}
	}
}

_ex3: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: shop-db
	      type: external-secrets/v1alpha1/external-secret
	      properties:
	        store:
	          name: shop-secrets
	        refreshInterval: 15m
	        data:
	          - key: password
	            remoteKey: shop/db
	            property: password
	"""#)

"the external-secret page's example renders: a database password, read every 15 minutes": test.#ComponentRender & {
	definition: _ex3.spec.components[0].type
	context: {name: _ex3.spec.components[0].name, namespace: _ex3.metadata.namespace}
	parameter: _ex3.spec.components[0].properties
	expect: output: spec: {
		secretStoreRef: {name: "shop-secrets", kind: "SecretStore"}
		refreshInterval: "15m"
		target: name: "shop-db"
		data: [{secretKey: "password", remoteRef: {key: "shop/db", property: "password"}}]
	}
}

_ex4: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: registry-pull
	  namespace: vela-system
	spec:
	  components:
	    - name: registry-pull
	      type: external-secrets/v1alpha1/external-secret
	      properties:
	        store:
	          name: platform
	          kind: ClusterSecretStore
	        secretType: kubernetes.io/dockerconfigjson
	        data:
	          - key: .dockerconfigjson
	            remoteKey: registry/pull
	        namespaces:
	          selector:
	            team: present
	"""#)

"the external-secret page's example renders: the same Secret in every team namespace": test.#ComponentRender & {
	definition: _ex4.spec.components[0].type
	context: {name: _ex4.spec.components[0].name, namespace: _ex4.metadata.namespace}
	parameter: _ex4.spec.components[0].properties
	expect: output: {
		kind: "ClusterExternalSecret"
		spec: {
			namespaceSelectors: [{matchLabels: team: "present"}]
			externalSecretSpec: {
				secretStoreRef: {name: "platform", kind: "ClusterSecretStore"}
				target: template: type: "kubernetes.io/dockerconfigjson"
			}
		}
	}
}

_ex5: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: shop-db-password
	      type: external-secrets/v1alpha1/password
	      properties:
	        length: 32
	        digits: 4
	"""#)

"the password page's example renders: a password the database and the service share": test.#ComponentRender & {
	definition: _ex5.spec.components[0].type
	context: {name: _ex5.spec.components[0].name, namespace: _ex5.metadata.namespace}
	parameter: _ex5.spec.components[0].properties
	expect: {
		outputs: generator: spec: {length: 32, digits: 4}
		output: spec: {refreshPolicy: "CreatedOnce", target: {name: "shop-db-password", immutable: true}}
	}
}

_ex6: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: shop-db-password-copy
	      type: external-secrets/v1alpha1/push-secret
	      properties:
	        stores:
	          - name: platform
	            kind: ClusterSecretStore
	        secret: shop-db-password
	        data:
	          - key: password
	            remoteKey: shop/db-admin
	"""#)

"the push-secret page's example renders: saving the generated password in the platform store": test.#ComponentRender & {
	definition: _ex6.spec.components[0].type
	context: {name: _ex6.spec.components[0].name, namespace: _ex6.metadata.namespace}
	parameter: _ex6.spec.components[0].properties
	expect: output: spec: {
		secretStoreRefs: [{name: "platform", kind: "ClusterSecretStore"}]
		selector: secret: name: "shop-db-password"
		data: [{match: {secretKey: "password", remoteRef: remoteKey: "shop/db-admin"}}]
	}
}

_ex7: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: shop
	      type: webservice
	      properties:
	        image: ghcr.io/example/shop:1.4.0
	      traits:
	        - type: external-secrets/v1alpha1/secret-env
	          properties:
	            store:
	              name: shop-secrets
	            data:
	              - key: DB_USER
	                remoteKey: shop/db
	                property: username
	              - key: DB_PASSWORD
	                remoteKey: shop/db
	                property: password
	"""#)

"the secret-env page's example renders: database credentials in the service's environment": test.#TraitRender & {
	definition: _ex7.spec.components[0].traits[0].type
	context: {name: _ex7.spec.components[0].name, namespace: _ex7.metadata.namespace}
	parameter: _ex7.spec.components[0].traits[0].properties
	workload: {
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: name: "shop"
		spec: template: spec: containers: [{name: "shop", image: _ex7.spec.components[0].properties.image}]
	}
	expect: {
		outputs: "secret-env": spec: data: [{secretKey: "DB_USER"}, {secretKey: "DB_PASSWORD"}]
		context: output: spec: template: spec: containers: [{name: "shop", envFrom: [{secretRef: name: "shop-secret-env"}]}]
	}
}
