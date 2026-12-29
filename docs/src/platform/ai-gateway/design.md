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

## References

- <a href="https://github.com/kbntx-org/nexus/tree/main/platform/core/agent-gateway" target="_blank" rel="noopener"><code>platform/core/agent-gateway/</code></a>
  — controller, gateway and its ingress
- <a href="https://github.com/kbntx-org/nexus/tree/main/platform/core/gateway-api" target="_blank" rel="noopener"><code>platform/core/gateway-api/</code></a>
  — Gateway API resource types
