---
title: ntfy
---

ntfy delivers notifications from the platform and from AI agents to your phone and to its web UI.
Outside the cluster, both reading and sending need WARP.

## Receive notifications

1. Install the <a href="https://docs.ntfy.sh/subscribe/phone/" target="_blank" rel="noopener">ntfy
   app</a>, or open the web UI and log in.
2. In the app's settings, set the default server to the ntfy URL and add your user.
3. Subscribe to a topic.

## Send a notification

```sh
curl https://ntfy.example.com/<topic> \
  -H "Authorization: Bearer $NTFY_TOKEN" \
  -H "Title: Weekly digest" \
  -H "Priority: low" \
  -H "Click: https://example.com/full-report" \
  -d "Three dependencies updated, one needs a review."
```

Keep the message to a short summary, and put the link to the full content in `Click`.

## Add a publisher (platform)

1. Generate a token with `ntfy token generate` and a password hash with `ntfy user hash`.
2. In ntfy's Vault key, append `<user>:<hash>:user` to `NTFY_AUTH_USERS` and `<user>:<token>` to
   `NTFY_AUTH_TOKENS`, separated by commas.
3. Append `<user>:<topic>:write-only` to `NTFY_AUTH_ACCESS` in the chart. Do this after step 2, or
   ntfy won't start.

ntfy reads Vault values only at start: restart it after changing them.

How it works: [ntfy design](design.md).

## References

- <a href="https://github.com/kbntx-org/nexus/blob/main/platform/services/ntfy/templates/stateful-set.yaml" target="_blank" rel="noopener"><code>ntfy/templates/stateful-set.yaml</code></a>
  — server settings and permissions

**External**:

- <a href="https://docs.ntfy.sh/publish/" target="_blank" rel="noopener">Publishing options</a>
