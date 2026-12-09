// This file sorts first on purpose: vela def test's render cases leak the kinds they output into client-go's
// global scheme, and a step case patching one of those kinds afterwards (an ExternalSecret here) fails in the apply's
// strategic merge.
import (
	"encoding/yaml"
	"vela/test"
)

_sync: {
	definition: "external-secrets/v1alpha1/sync-secret"
	crds: ["crds/externalsecrets.yaml"]
	context: {appName: "shop", namespace: "shop"}
}

// _es is an ExternalSecret the shop Application made, synced as resource version _synced, with a force-sync annotation
// if _force is set.
_es: {
	_name:   string
	_app:    *"shop" | string
	_synced: *"1-aaa" | string
	_force:  *"" | string
	_ready:  *"True" | string
	_policy: *"" | string
	_every:  *"" | string
	out: {
		apiVersion: "external-secrets.io/v1"
		kind:       "ExternalSecret"
		metadata: {
			name: _name
			labels: "app.oam.dev/name": _app
			if _force != "" {annotations: "force-sync": _force}
		}
		spec: {
			if _policy != "" {refreshPolicy: _policy}
			if _every != "" {refreshInterval: _every}
			secretStoreRef: {name: "vault", kind: "SecretStore"}
			target: name: _name
			data: [{secretKey: "password", remoteRef: key: "shop/db"}]
		}
		status: {
			syncedResourceVersion: _synced
			refreshTime:           "2026-12-03T10:00:00Z"
			conditions: [{
				type:   "Ready"
				status: _ready
				if _ready == "True" {reason: "SecretSynced", message: "secret synced"}
				if _ready != "True" {reason: "SecretSyncedError", message: "could not get secret data from provider"}
			}]
		}
	}
}

"asks ESO to sync now, recording what it last synced, and waits": test.#WorkflowStepExec & _sync & {
	parameter: name: "shop-db"
	resources: [(_es & {_name: "shop-db"}).out]
	expect: {
		phase:   "running"
		message: =~"Waiting for External Secrets to sync shop-db"
		resources: [{apiVersion: "external-secrets.io/v1", kind: "ExternalSecret", metadata: {name: "shop-db", annotations: "force-sync": "test-step-id 1-aaa"}}]
	}
}

"succeeds once ESO has synced since the request": test.#WorkflowStepExec & _sync & {
	parameter: name: "shop-db"
	resources: [(_es & {_name: "shop-db", _force: "test-step-id 1-aaa", _synced: "1-bbb"}).out]
	expect: phase: "succeeded"
}

"keeps waiting while ESO hasn't synced since": test.#WorkflowStepExec & _sync & {
	parameter: name: "shop-db"
	resources: [(_es & {_name: "shop-db", _force: "test-step-id 1-aaa"}).out]
	expect: {
		phase: "running"
		resources: [{apiVersion: "external-secrets.io/v1", kind: "ExternalSecret", metadata: {name: "shop-db", annotations: "force-sync": "test-step-id 1-aaa"}}]
	}
}

"waits with ESO's message while the sync fails": test.#WorkflowStepExec & _sync & {
	parameter: name: "shop-db"
	resources: [(_es & {_name: "shop-db", _force: "test-step-id 1-aaa", _ready: "False"}).out]
	expect: {phase: "running", message: =~"shop-db: could not get secret data from provider"}
}

"an earlier run's request is replaced by this run's": test.#WorkflowStepExec & _sync & {
	parameter: name: "shop-db"
	resources: [(_es & {_name: "shop-db", _force: "run1 0-zzz", _synced: "1-ccc"}).out]
	expect: {
		phase: "running"
		resources: [{apiVersion: "external-secrets.io/v1", kind: "ExternalSecret", metadata: {name: "shop-db", annotations: "force-sync": "test-step-id 1-ccc"}}]
	}
}

"syncs every ExternalSecret the Application made when none is named": test.#WorkflowStepExec & _sync & {
	resources: [(_es & {_name: "shop-db"}).out, (_es & {_name: "shop-api"}).out, (_es & {_name: "billing-db", _app: "billing"}).out]
	expect: {
		phase: "running"
		resources: [
			{apiVersion: "external-secrets.io/v1", kind: "ExternalSecret", metadata: {name: "shop-db", annotations: "force-sync": "test-step-id 1-aaa"}},
			{apiVersion: "external-secrets.io/v1", kind: "ExternalSecret", metadata: {name: "shop-api", annotations: "force-sync": "test-step-id 1-aaa"}},
			{apiVersion: "external-secrets.io/v1", kind: "ExternalSecret", metadata: {name: "billing-db", annotations?: _|_}},
		]
	}
}

"fails on an ExternalSecret ESO never syncs again": test.#WorkflowStepExec & _sync & {
	parameter: name: "shop-db"
	resources: [(_es & {_name: "shop-db", _policy: "CreatedOnce"}).out]
	expect: {phase: "failed", message: =~"shop-db refreshes CreatedOnce, so ESO never syncs it again"}
}

"fails on a Periodic ExternalSecret with no interval, which ESO syncs once": test.#WorkflowStepExec & _sync & {
	parameter: name: "shop-db"
	resources: [(_es & {_name: "shop-db", _policy: "Periodic", _every: "0s"}).out]
	expect: {phase: "failed", message: =~"shop-db refreshes never, its refreshInterval being 0"}
}

"syncs an OnChange ExternalSecret, which a request changes": test.#WorkflowStepExec & _sync & {
	parameter: name: "shop-db"
	resources: [(_es & {_name: "shop-db", _policy: "OnChange", _force: "test-step-id 1-aaa", _synced: "2-bbb"}).out]
	expect: phase: "succeeded"
}

"fails when the ExternalSecret named isn't there": test.#WorkflowStepExec & _sync & {
	parameter: name: "shop-db"
	expect: {phase: "failed", message: =~"No ExternalSecret shop-db in shop"}
}

"succeeds with nothing to sync when the Application made none": test.#WorkflowStepExec & _sync & {
	expect: {phase: "succeeded", message: =~"No ExternalSecret in shop to sync"}
}

// The Application's dispatcher records what kube.#Patch applies as the object's last-applied configuration, and a
// resourceVersion recorded there fails the Application's next deploy of the ExternalSecret. The step's patch replaces
// metadata with the object's own, without what the server sets; only a real cluster shows the deploy after.
"patches metadata as read, without the fields the server sets": test.#WorkflowStepExec & _sync & {
	parameter: name: "shop-db"
	resources: [(_es & {_name: "shop-db"}).out & {metadata: annotations: "example.com/owner": "team-a"}]
	expect: {
		phase: "running"
		calls: "vela/kube": "#Patch": [{$params: patch: metadata: {
			name:      "shop-db"
			namespace: "shop"
			labels: {"app.oam.dev/name": "shop"} @exact()
			annotations: {"force-sync": "test-step-id 1-aaa", "example.com/owner": "team-a"} @exact()
		} @exact()}]
	}
}

// The sync-secret page's example, character for character: change the two together.
_exSync: yaml.Unmarshal(#"""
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
	        data:
	          - key: password
	            remoteKey: shop/db
	            property: password
	    - name: shop
	      type: webservice
	      properties:
	        image: ghcr.io/example/shop:1.4.0
	  workflow:
	    steps:
	      - name: secrets
	        type: apply-component
	        properties:
	          component: shop-db
	      - name: sync
	        type: external-secrets/v1alpha1/sync-secret
	        properties:
	          name: shop-db
	      - name: shop
	        type: apply-component
	        properties:
	          component: shop
	"""#)

"the sync-secret page's example: the step succeeds once ESO has synced shop-db": test.#WorkflowStepExec & _sync & {
	parameter: _exSync.spec.workflow.steps[1].properties
	resources: [(_es & {_name: "shop-db", _force: "test-step-id 1-aaa", _synced: "2-bbb"}).out]
	expect: phase: "succeeded"
}
