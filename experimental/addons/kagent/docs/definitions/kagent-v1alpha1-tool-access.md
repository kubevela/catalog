## Finding a server's tools

kagent lists the tools of each server it can reach in the server's status:

```shell
kubectl -n team-a get remotemcpserver github -o jsonpath='{.status.discoveredTools[*].name}'
kubectl -n kagent get remotemcpserver kagent-shared-tool-server -o jsonpath='{.status.discoveredTools[*].name}'
```

For a `kagent/v1alpha1/mcp-server`, take the names from the server's own documentation, or from the tools kagent's UI lists for
it.
Name each tool the agent needs in `tools`: a server is never granted whole, and a tool left out isn't offered to the
agent at all. Tools in `requireApproval` pause the agent until a person approves the call in kagent's UI.

A server in another namespace must share itself with the agent's namespace (`shareWith` on
[`kagent/v1alpha1/remote-mcp-server`](/addons/catalog/kagent/definitions/kagent-v1alpha1-remote-mcp-server), or the addon's
`toolServer.shareWith` for kagent's built-in tools). If it doesn't, kagent refuses the agent, and the agent's health
says so.

One trait holds every grant: an agent with tools from another `kagent/v1alpha1/tool-access` trait is refused.
