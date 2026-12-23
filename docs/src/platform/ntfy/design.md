---
title: ntfy design
---

<a href="https://docs.ntfy.sh/" target="_blank" rel="noopener">ntfy</a> sends push notifications to
a phone or browser. We host it so that anything able to make an HTTP request, such as an AI agent,
can reach us in one place, with the messages stored on our side.

## How it's set up

1. A publisher posts a message to a topic over HTTPS, with its own token.
2. ntfy stores it and pushes it to every subscribed app and browser.
3. For iPhones, it also asks the public ntfy.sh server to wake the app, which then fetches the
   message from our server.

## Decisions and gotchas

- **Reachable over WARP only**: nothing is exposed to the internet, at the cost of a phone getting
  its notifications only while WARP is on. Those it missed arrive once it reconnects, if they
  haven't expired. ntfy's own login still applies: every topic is denied by default.
- **One write-only user per publisher**: a leaked token can post to its topic but read nothing.
- **Users and tokens come from Vault, permissions from the chart**: ntfy applies both when it
  starts, so users created by hand aren't needed. It refuses to start if a permission names a user
  missing from Vault.
- **ntfy.sh sees that a message exists, not what it says**: Apple only delivers instantly through
  the app's own server, so an iPhone would otherwise get messages late.
- **Messages are deleted after a few days**: ntfy delivers, it doesn't archive. The volume has no
  backup.
- **It runs on the cluster it reports on**, so an outage of the whole cluster sends nothing. We
  accept that over depending on an external service.

## References

- <a href="https://github.com/kbntx-org/nexus/tree/main/platform/services/ntfy" target="_blank" rel="noopener"><code>platform/services/ntfy/</code></a>
  — the chart, with topics and permissions in its StatefulSet
