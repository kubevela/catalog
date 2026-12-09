// Each case renders the YAML its docs/definitions/ page shows, character for character: change the two together.

import (
	"encoding/yaml"
	"vela/test"
)

_project: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-kargo
	  namespace: shop
	spec:
	  components:
	    - name: shop
	      type: kargo/v1alpha1/project
	      properties:
	        promotionPolicies:
	          - stage: dev
	        webhookReceivers:
	          - name: gitea
	            provider: gitea
	            secret: gitea-webhook
	"""#)

"the project page's example renders": test.#ComponentRender & {
	definition: _project.spec.components[0].type
	context: {name: _project.spec.components[0].name, namespace: _project.metadata.namespace}
	parameter: _project.spec.components[0].properties
	expect: {
		output: metadata: {name: "shop", annotations: "kargo.akuity.io/keep-namespace": "true"}
		outputs: config: spec: {
			promotionPolicies: [{stage: "dev", autoPromotionEnabled: true}]
			webhookReceivers: [{name: "gitea", gitea: secretRef: name: "gitea-webhook"}]
		}
	}
}

_warehouse: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-kargo
	  namespace: shop
	spec:
	  components:
	    - name: shop
	      type: kargo/v1alpha1/warehouse
	      properties:
	        subscriptions:
	          - name: web
	            image:
	              repoURL: ghcr.io/example/shop
	              constraint: ^1.0.0
	          - name: config
	            git:
	              repoURL: https://gitea.example.com/shop/deploy.git
	              branch: main
	              includePaths: ["base/"]
	"""#)

"the warehouse page's example renders": test.#ComponentRender & {
	definition: _warehouse.spec.components[0].type
	context: {name: _warehouse.spec.components[0].name, namespace: _warehouse.metadata.namespace}
	parameter: _warehouse.spec.components[0].properties
	expect: output: spec: subscriptions: [
		{name: "web", image: {imageSelectionStrategy: "SemVer", constraint: "^1.0.0"}},
		{name: "config", git: {commitSelectionStrategy: "NewestFromBranch", branch: "main", includePaths: ["base/"]}},
	]
}

_stage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-kargo
	  namespace: shop
	spec:
	  components:
	    - name: prod
	      type: kargo/v1alpha1/stage
	      properties:
	        requestedFreight:
	          - warehouse: shop
	            from: stages
	            stages: ["staging"]
	            soakTime: 1h
	        promotion:
	          gitops:
	            repoURL: https://gitea.example.com/shop/deploy.git
	            path: envs/prod/app.yaml
	            update: vela-app
	            images:
	              - repoURL: ghcr.io/example/shop
	                component: 0
	            argoCDApp: shop-prod
	"""#)

"the stage page's example renders": test.#ComponentRender & {
	definition: _stage.spec.components[0].type
	context: {name: _stage.spec.components[0].name, namespace: _stage.metadata.namespace}
	parameter: _stage.spec.components[0].properties
	expect: output: spec: {
		requestedFreight: [{sources: {stages: ["staging"], requiredSoakTime: "1h"}}]
		promotionTemplate: spec: steps: [{uses: "git-clone"}, {uses: "yaml-update"}, {uses: "git-commit"}, {uses: "git-push"}, {uses: "argocd-update"}]
	}
}

_pipeline: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-kargo
	  namespace: shop
	spec:
	  components:
	    - name: shop
	      type: kargo/v1alpha1/pipeline
	      properties:
	        warehouse:
	          subscriptions:
	            - name: web
	              image:
	                repoURL: ghcr.io/example/shop
	                constraint: ^1.0.0
	        promotion:
	          gitops:
	            repoURL: https://gitea.example.com/shop/deploy.git
	            path: envs/${{ ctx.stage }}/app.yaml
	            update: vela-app
	            images:
	              - repoURL: ghcr.io/example/shop
	                component: 0
	            argoCDApp: shop-${{ ctx.stage }}
	        stages:
	          - name: dev
	          - name: staging
	          - name: prod
	            soakTime: 1h
	"""#)

"the pipeline page's example renders": test.#ComponentRender & {
	definition: _pipeline.spec.components[0].type
	context: {name: _pipeline.spec.components[0].name, namespace: _pipeline.metadata.namespace}
	parameter: _pipeline.spec.components[0].properties
	expect: {
		output: kind: "Warehouse"
		outputs: {
			"stage-dev": spec: requestedFreight: [{sources: direct: true}]
			"stage-staging": spec: requestedFreight: [{sources: stages: ["dev"]}]
			"stage-prod": spec: requestedFreight: [{sources: {stages: ["staging"], requiredSoakTime: "1h"}}]
		}
	}
}

_promotionTask: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-kargo
	  namespace: shop
	spec:
	  components:
	    - name: kustomize-promote
	      type: kargo/v1alpha1/promotion-task
	      properties:
	        vars:
	          - name: repoURL
	          - name: image
	        steps:
	          - uses: git-clone
	            config:
	              repoURL: ${{ vars.repoURL }}
	              checkout:
	                - branch: main
	                  path: ./src
	          - uses: kustomize-set-image
	            as: update
	            config:
	              path: ./src/overlays/${{ ctx.stage }}
	              images:
	                - image: ${{ vars.image }}
	                  tag: ${{ imageFrom(vars.image).Tag }}
	          - uses: git-commit
	            config:
	              path: ./src
	              message: ${{ outputs.update.commitMessage }}
	          - uses: git-push
	            config:
	              path: ./src
	"""#)

"the promotion-task page's example renders": test.#ComponentRender & {
	definition: _promotionTask.spec.components[0].type
	context: {name: _promotionTask.spec.components[0].name, namespace: _promotionTask.metadata.namespace}
	parameter: _promotionTask.spec.components[0].properties
	expect: output: {kind: "PromotionTask", spec: steps: [{uses: "git-clone"}, {uses: "kustomize-set-image", as: "update"}, {uses: "git-commit"}, {uses: "git-push"}]}
}

_clusterPromotionTask: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: kargo-tasks
	  namespace: platform
	spec:
	  components:
	    - name: kustomize-promote
	      type: kargo/v1alpha1/cluster-promotion-task
	      properties:
	        vars:
	          - name: repoURL
	          - name: image
	        steps:
	          - uses: git-clone
	            config:
	              repoURL: ${{ vars.repoURL }}
	              checkout:
	                - branch: main
	                  path: ./src
	          - uses: kustomize-set-image
	            as: update
	            config:
	              path: ./src/overlays/${{ ctx.stage }}
	              images:
	                - image: ${{ vars.image }}
	                  tag: ${{ imageFrom(vars.image).Tag }}
	          - uses: git-commit
	            config:
	              path: ./src
	              message: ${{ outputs.update.commitMessage }}
	          - uses: git-push
	            config:
	              path: ./src
	"""#)

"the cluster-promotion-task page's example renders": test.#ComponentRender & {
	definition: _clusterPromotionTask.spec.components[0].type
	context: {name: _clusterPromotionTask.spec.components[0].name, namespace: _clusterPromotionTask.metadata.namespace}
	parameter: _clusterPromotionTask.spec.components[0].properties
	expect: output: {kind: "ClusterPromotionTask", spec: vars: [{name: "repoURL"}, {name: "image"}]}
}

_authorizedStage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-deploy
	  namespace: shop
	spec:
	  components:
	    - name: shop-prod
	      type: argocd/v1alpha1/application
	      properties:
	        repoURL: https://gitea.example.com/shop/deploy.git
	        path: envs/prod
	      traits:
	        - type: kargo/v1alpha1/authorized-stage
	          properties:
	            stage: prod
	"""#)

// The component is the argocd addon's, which a fixture stands in for.
"the authorized-stage page's example renders": test.#ComponentRender & {
	definition: "fixtures/argocd-application"
	context: {name: _authorizedStage.spec.components[0].name, namespace: _authorizedStage.metadata.namespace}
	parameter: _authorizedStage.spec.components[0].properties
	traits: [{definition: _authorizedStage.spec.components[0].traits[0].type, parameter: _authorizedStage.spec.components[0].traits[0].properties}]
	expect: output: metadata: annotations: "kargo.akuity.io/authorized-stage": "shop:prod"
}

_freight: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	  annotations: {app.oam.dev/cel-expressions: "true"}
	spec:
	  sources:
	    - name: release
	      type: kargo/v1alpha1/freight
	      autoUpdate: true
	      properties:
	        stage: prod
	  components:
	    - name: shop
	      type: webservice
	      properties:
	        image: '$(has(source.release.images.web.reference) ? source.release.images.web.reference : "ghcr.io/example/shop:1.4.0")'
	        port: 8080
	"""#)

// The admission webhook refuses an expression that may be absent feeding a required parameter, and a key of images
// may be, so the example guards it. Without autoUpdate the binding resolves once per workflow run, so a promotion
// never reaches the component. Either missing, the case names no definition and fails.
_freightGuarded: _freight.spec.components[0].properties.image =~ "^\\$\\(has\\(source\\.release\\.images\\.web\\.reference\\) \\? "
_freightLive:    [if _freight.spec.sources[0].autoUpdate != _|_ {_freight.spec.sources[0].autoUpdate}, false][0]

"the freight page's example resolves": test.#SourceExec & {
	definition: [if _freightGuarded if _freightLive {_freight.spec.sources[0].type}, "the example needs has() on the image and autoUpdate on the source"][0]
	context: {name: _freight.spec.sources[0].name, namespace: _freight.metadata.namespace}
	parameter: _freight.spec.sources[0].properties
	crds: ["crds/kargo.yaml"]
	resources: [{
		apiVersion: "kargo.akuity.io/v1alpha1"
		kind:       "Stage"
		metadata: name: "prod"
		spec: requestedFreight: [{origin: {kind: "Warehouse", name: "shop"}, sources: direct: true}]
		status: freightHistory: [{items: "Warehouse/shop": {name: "f7e3a1", images: [{repoURL: "ghcr.io/example/shop", tag: "1.4.2", subscriptionName: "web"}]}}]
	}]
	expect: output: images: web: reference: "ghcr.io/example/shop:1.4.2"
}

_waitForFreight: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-checks
	  namespace: shop
	spec:
	  components:
	    - name: smoke-tests
	      type: webservice
	      properties:
	        image: ghcr.io/example/shop-smoke:latest
	  workflow:
	    steps:
	      - name: wait-for-staging
	        type: kargo/v1alpha1/wait-for-freight
	        properties:
	          stage: staging
	      - name: deploy
	        type: deploy
	        properties:
	          policies: []
	"""#)

"the wait-for-freight page's example runs": test.#WorkflowStepExec & {
	definition: _waitForFreight.spec.workflow.steps[0].type
	context: namespace: _waitForFreight.metadata.namespace
	parameter: _waitForFreight.spec.workflow.steps[0].properties
	crds: ["crds/kargo.yaml"]
	resources: [{
		apiVersion: "kargo.akuity.io/v1alpha1"
		kind:       "Warehouse"
		metadata: name: "shop"
		spec: subscriptions: [{image: repoURL: "ghcr.io/example/shop"}]
		status: lastFreightID: "f2"
	}, {
		apiVersion: "kargo.akuity.io/v1alpha1"
		kind:       "Stage"
		metadata: name: "staging"
		spec: requestedFreight: [{origin: {kind: "Warehouse", name: "shop"}, sources: direct: true}]
		status: {
			freightHistory: [{items: "Warehouse/shop": name: "f2"}]
			conditions: [{type: "Verified", status: "True", reason: "Verified"}]
		}
	}]
	expect: phase: "succeeded"
}
