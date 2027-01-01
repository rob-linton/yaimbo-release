# Yaimbo security

## Scope

Security fixes target the current main branch. Yaimbo is a design experiment and has not been independently audited. Evaluate it with generated traffic on a network you control, and do not place it in front of a production service. The [known and planned](README.md#known-and-planned) list records the gaps that matter for security.

## Configuration

- Every hostname under `example.com`, address in a documentation range, email address and password in this repository is a placeholder. Replace them, and do not reuse the example values.
- Keep the Redis password, TLS private keys, the Claude API key, payment keys and database credentials outside the checkout and the container build context. Supply them at runtime. The `.env.example` files list the names.
- Set `JWT_SECRET` for the portal before exposing it. Without one, it falls back to a fixed development value.
- The licence public key in the control plane is a placeholder that matches no private key. Generate your own pair and set `YAIMBO_LICENSE_PUBLIC_KEY` if you use the portal.
- Redis holds configuration, credentials and recorded requests. Require a password and keep it off public networks.
- List only your own proxies in `trusted_proxies`. Forwarding headers from any other source can be forged.

## Traffic data and the model

Recorded requests can contain tokens, cookies, query parameters and personal data. When the assistant is configured, summaries of traffic, including some client addresses and matched data, are sent to the Claude API. Use synthetic traffic until you have reviewed [what the agent receives](README.md#the-agentic-control-plane) and [how it is contained](README.md#containing-the-agent).

## Report a security issue

Use **Security → Report a vulnerability** on GitHub when it is available. Otherwise contact Rob Linton privately. If you need a private channel, ask for one without describing the issue in public.

Include the revision, affected component and a minimal example using synthetic data. Keep credentials, personal data, captures and private logs out of public issues. Revoke any exposed credential at its issuer.
