# Third-party material

The [MIT licence](LICENSE) covers the first-party Yaimbo code and documentation by Rob Linton. Third-party material retains its own terms and attribution.

## Included in this repository

| Material | Where | Terms |
| --- | --- | --- |
| Rust logo | [yaimbo-web/assets/images/rust-logo.png](yaimbo-web/assets/images/rust-logo.png), recoloured when displayed | Owned by the Rust Foundation and distributed under [CC BY](https://creativecommons.org/licenses/by/4.0/). Its use is subject to the [Rust trademark policy](https://rustfoundation.org/policy/rust-trademark-policy/) and implies no endorsement |
| Flutter project templates | Generated files in [fh-admin/web](fh-admin/web/) and [yaimbo-web/web](yaimbo-web/web/) | [BSD 3-Clause](https://github.com/flutter/flutter/blob/master/LICENSE), Copyright 2014 The Flutter Authors |

The [rule descriptions](fh-admin/lib/ui/screens/owasp/crs_rule_details.dart) in the dashboard are explanations of rules in the OWASP Core Rule Set. Rule numbers and category names come from that project.

## Downloaded at build or run time

These are not part of the repository. Each operator obtains them from the publisher and accepts its terms.

| Material | Used for | Terms |
| --- | --- | --- |
| [OWASP Core Rule Set](https://github.com/coreruleset/coreruleset) | The firewall rules, downloaded by the dashboard or the all-in-one image | Apache License 2.0 |
| [go-ftw](https://github.com/coreruleset/go-ftw) | Running the CRS regression tests | Apache License 2.0 |
| [MaxMind GeoLite2](https://www.maxmind.com/en/geolite2/eula) | Country and network lookups, with the operator's own MaxMind account | GeoLite2 End User License Agreement |
| [CARTO basemaps](https://carto.com/attributions) and [OpenStreetMap](https://www.openstreetmap.org/copyright) data | The map tiles behind the portal's attack map, which shows the attribution | The providers' terms, ODbL for the map data |
| [Google Fonts](https://fonts.google.com/) | Interface fonts fetched by the `google_fonts` package | The licence of each font |
| [s6-overlay](https://github.com/just-containers/s6-overlay) and container base images | The [Docker builds](deploy/docker/) | Each project's licence |

## Dependencies

Cargo, Dart, Flutter, npm and Go packages are maintained separately and are not relicensed here. See the [Rust manifest](fh-client/Cargo.toml), the [dashboard](fh-admin/pubspec.yaml) and [portal](yaimbo-web/pubspec.yaml) manifests, the [portal server manifest](yaimbo-web/server/pubspec.yaml) and the [test manifest](e2e/package.json).

OWASP, ModSecurity, Claude, Cloudflare, Redis, Stripe and other product names belong to their owners. They are used here to describe compatibility and do not imply endorsement.
