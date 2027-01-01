# Development history

This repository was prepared from a private one. The imported history contains 549 commits: 169 from December 2025, 374 from January 2026 and 6 from 1 January 2027. The commits after those prepared this edition.

## Reading the graph

- Every imported commit keeps its original author and committer timestamps, time zone offsets and parent order. The four merges and the 16 version tags, `v0.1.0` to `v0.1.15`, are preserved with their dates.
- Sanitisation changed the commit IDs. IDs quoted in messages were updated to match.
- Author and committer identities were unified under one public identity. A small number of messages were reworded where they named private systems or files that are no longer present.
- 20 commits no longer change any file, because their only content was removed. They remain as timeline entries.

## What was removed or replaced

- **Removed from every commit:** editor and assistant configuration, working notes and plans, an internal security review, environment files, personal photographs, test output and a script that published to another repository.
- **Replaced in every commit:** hostnames, server addresses, contact details, test passwords and webhook secrets now hold documentation values. The licence public key is a placeholder. Image metadata was stripped.

Some historical messages and documents therefore describe files that cannot be found here.

## Timeline

| Date | Milestone |
| --- | --- |
| 15 December 2025 | A minimal reverse proxy in Rust |
| 27 December 2025 | The OWASP CRS engine |
| 5 January 2026 | `v0.1.0` |
| 22 January 2026 | Adaptive trust |
| 23 January 2026 | The AI agent for firewall configuration |
| 30 January 2026 | `v0.1.15` |
| 1 January 2027 | Corrections to address resolution, rule scoring and agent limits, and the architecture document |

The name FrontHouse, and the `fh` prefix in code and Redis keys, come from the project's working title.
