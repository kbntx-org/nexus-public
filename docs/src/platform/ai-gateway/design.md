---
title: AI gateway design
---

The AI gateway is the single place model and MCP calls go through. It runs
<a href="https://agentgateway.dev/" target="_blank" rel="noopener">agentgateway</a>, which we picked
because it is:

- **Observable**: it records which models and tools are used, how long calls take and what fails.
- **Clear on costs**: tokens and their price are tracked per model.
- **One access point to MCP servers**, for people and agents alike, instead of each client setting
  up every server and its credentials.
- **Free and open source**, and it runs in our cluster.

Every caller uses the same MCP URLs, and each kind logs in its own way:

- **People** use Cloudflare Access, in their browser.
- **Pods in the cluster** send their Kubernetes service account token in the `X-Kubernetes-Token`
  header, so they hold no long-lived secret. Only the service accounts listed in the gateway's
  values get in.
- **Other agents** send an API key in the `X-Api-Key` header, set up in `.mcp.agent.json`.

## References

- <a href="https://github.com/kbntx-org/nexus/tree/main/platform/core/agent-gateway" target="_blank" rel="noopener"><code>platform/core/agent-gateway/</code></a>
  — the controller, which runs every gateway
- <a href="https://github.com/kbntx-org/nexus/tree/main/platform/services/mcp-gateway" target="_blank" rel="noopener"><code>platform/services/mcp-gateway/</code></a>
  — the gateway for MCP servers, and its Cloudflare login
- <a href="https://github.com/kbntx-org/nexus/tree/main/platform/core/gateway-api" target="_blank" rel="noopener"><code>platform/core/gateway-api/</code></a>
  — Gateway API resource types
