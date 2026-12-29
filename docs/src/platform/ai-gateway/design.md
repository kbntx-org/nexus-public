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

Claude Code's model calls go through a gateway of their own, on the caller's Claude login:

- **The gateway holds no Anthropic key.** It forwards the login to Anthropic, so usage counts
  against the caller's subscription, and the costs it reports are API list prices, not what is
  billed.
- **It has no login of its own**: it is only reachable over WARP, and is of no use without a Claude
  login.
- **It logs models, tokens, cost, latency, errors and how much of the subscription's limits is
  used**, never prompts or logins. A Grafana dashboard shows the limits, costs and tokens.
- **It is separate from the MCP gateway** because long conversations need a larger request limit,
  which applies to a whole gateway.

Every caller uses the same MCP URLs, and each kind logs in its own way:

- **People** use Cloudflare Access, in their browser.
- **Agents in the cluster** send their pod's Kubernetes service account token in the
  `X-Kubernetes-Token` header, set up in `.mcp.agent.json`. It is short-lived, so they hold no
  long-lived secret. Only the service accounts listed in the gateway's values get in.
- **Anything else** sends an API key in the `X-Api-Key` header.

## Decisions and gotchas

- **Servers run in the cluster, or are hosted by their vendor** when they only serve public data,
  such as the OpenTofu registry. The gateway checks the caller's login and removes it before
  forwarding, so a vendor never sees it.
- **Servers run read-only**: agents make changes through Git, not through the gateway.

## References

- <a href="https://github.com/kbntx-org/nexus/tree/main/platform/core/agent-gateway" target="_blank" rel="noopener"><code>platform/core/agent-gateway/</code></a>
  — the controller, which runs every gateway
- <a href="https://github.com/kbntx-org/nexus/tree/main/platform/services/mcp-gateway" target="_blank" rel="noopener"><code>platform/services/mcp-gateway/</code></a>
  — the gateway for MCP servers, and its Cloudflare login
- <a href="https://github.com/kbntx-org/nexus/tree/main/platform/services/llm-gateway" target="_blank" rel="noopener"><code>platform/services/llm-gateway/</code></a>
  — the gateway for model calls
- <a href="https://github.com/kbntx-org/nexus/tree/main/platform/core/gateway-api" target="_blank" rel="noopener"><code>platform/core/gateway-api/</code></a>
  — Gateway API resource types
