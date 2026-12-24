# Security policy

## Reporting a vulnerability

Report vulnerabilities privately: on GitHub, Security → Report a vulnerability.

Include a reproduction against the latest release. There is no bug bounty.

## Supported versions

Security fixes are released for the latest version only.

## Out of scope

- the test apps in `test/support` and the `benchmark` directory
- misconfiguration, e.g. the `none` algorithm, a weak signing key, or an attacker-controlled Redis or configuration
- behaviour documented in the README, e.g. `payload` without an authorization helper
