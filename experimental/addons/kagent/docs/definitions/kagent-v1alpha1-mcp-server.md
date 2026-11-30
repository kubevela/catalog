## stdio and HTTP servers

Most MCP servers started with `npx` or `uvx` speak MCP over their standard input and output. With `transport: stdio`,
kmcp starts the server under [agentgateway](https://agentgateway.dev), which serves it over HTTP, so
agents reach every server the same way. A server that serves MCP over HTTP itself takes `transport: http`, with its
`http.port` and `http.path`.

## Keys and tokens

`env` is for settings, and is stored in the Application as written. Put keys and tokens in a Secret, and name it in
`secretEnvFrom`: each key in the Secret becomes an environment variable.

```shell
kubectl -n team-a create secret generic github-mcp --from-literal=GITHUB_PERSONAL_ACCESS_TOKEN="$GITHUB_TOKEN"
```

```yaml
- name: github
  type: kagent/v1alpha1/mcp-server
  properties:
    image: node:22-alpine
    command: npx
    args: ["-y", "@modelcontextprotocol/server-github"]
    secretEnvFrom: [github-mcp]
```

An MCP server runs whatever image and command it's given, and an `npx` server pulls its code from npm each time it
starts. Pin the package version in `args`, and keep this definition to the teams you'd trust with a Deployment.
