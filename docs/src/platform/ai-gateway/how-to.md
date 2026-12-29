---
title: AI gateway
---

The AI gateway forwards Claude Code's model calls to Anthropic and records their usage. Connect WARP
before anything below.

## Send Claude Code through the gateway

1.  Set the gateway's URL, `https://` and the `ingressHost` in the chart values, in the gitignored
    `.claude/settings.local.json`. The terminal and the VS Code extension both read it:

    ```json
    {
      "env": {
        "ANTHROPIC_BASE_URL": "https://llm.example.com"
      }
    }
    ```

2.  Restart Claude Code. It keeps using your Claude login: don't set an API key or an auth token,
    which would replace it.

Claude Code turns Remote Control off while the variable is set.

## Go back to Anthropic directly

When the gateway or WARP is down, Claude Code can't reach a model. Set `ANTHROPIC_BASE_URL` to
`https://api.anthropic.com` in `.claude/settings.local.json` and restart it.

How it works: [AI gateway design](design.md).

## References

- <a href="https://github.com/kbntx-org/nexus/blob/main/platform/services/llm-gateway/values.yaml" target="_blank" rel="noopener"><code>llm-gateway/values.yaml</code></a>
  — host and request limit
