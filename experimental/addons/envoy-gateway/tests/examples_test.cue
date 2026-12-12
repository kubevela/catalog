// Each case renders the YAML its docs/definitions/ page shows, character for character: change the two together.

import (
	"encoding/yaml"
	"vela/test"
)

_backends: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: backends
	  namespace: ai
	spec:
	  components:
	    - name: openai
	      type: agent-router/v1alpha1/backend
	      properties:
	        provider: openai
	        credentialsSecret: openai-key
	    - name: local
	      type: agent-router/v1alpha1/backend
	      properties:
	        provider: openai-compatible
	        host: vllm.models.svc.cluster.local
	        port: 8000
	"""#)

_chat: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: chat
	  namespace: ai
	spec:
	  components:
	    - name: chat
	      type: agent-router/v1alpha1/ai-route
	      properties:
	        gateway: ai
	        models:
	          - name: chat
	            backends:
	              - name: openai
	                model: gpt-4o-mini
	                weight: 3
	              - name: azure
	                model: gpt-4o-mini
	                weight: 1
	              - name: local
	                model: llama-3.1-8b
	                priority: 1
	        tokenCosts:
	          - key: llm_total_token
	            type: TotalToken
	"""#)

_tools: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: tools
	  namespace: ai
	spec:
	  components:
	    - name: tools
	      type: agent-router/v1alpha1/mcp-route
	      properties:
	        gateway: ai
	        servers:
	          - name: kubernetes-mcp
	            port: 8080
	            tools:
	              include: ["pods_list", "pods_log", "events_list"]
	          - name: docs-mcp
	            port: 3000
	            apiKeySecret: docs-mcp-key
	"""#)

"the backend page's examples render: OpenAI by its Secret, and a server in the cluster with no key": test.#ComponentRender & {
	definition: _backends.spec.components[0].type
	context: {name: _backends.spec.components[0].name, namespace: _backends.metadata.namespace}
	parameter: _backends.spec.components[0].properties
	expect: outputs: security: spec: apiKey: secretRef: name: "openai-key"
}

"the backend page's in-cluster server renders": test.#ComponentRender & {
	definition: _backends.spec.components[1].type
	context: {name: _backends.spec.components[1].name, namespace: _backends.metadata.namespace}
	parameter: _backends.spec.components[1].properties
	expect: outputs: {backend: spec: endpoints: [{fqdn: {hostname: "vllm.models.svc.cluster.local", port: 8000}}], security?: _|_}
}

"the ai-route page's example renders": test.#ComponentRender & {
	definition: _chat.spec.components[0].type
	context: {name: _chat.spec.components[0].name, namespace: _chat.metadata.namespace}
	parameter: _chat.spec.components[0].properties
	expect: output: spec: {
		rules: [{backendRefs: [{weight: 3}, {weight: 1}, {priority: 1, modelNameOverride: "llama-3.1-8b"}]}]
		llmRequestCosts: [{metadataKey: "llm_total_token", type: "TotalToken"}]
	}
}

"the mcp-route page's example renders": test.#ComponentRender & {
	definition: _tools.spec.components[0].type
	context: {name: _tools.spec.components[0].name, namespace: _tools.metadata.namespace}
	parameter: _tools.spec.components[0].properties
	expect: output: spec: backendRefs: [{toolSelector: include: ["pods_list", "pods_log", "events_list"]}, {securityPolicy: apiKey: secretRef: name: "docs-mcp-key"}]
}
