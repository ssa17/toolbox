# Security Policy

## Scope

`Toolbox` is a local, offline macOS utility suite for macOS 14+ (Apple Silicon). By design it:

- runs all features locally on-device (including Apple Vision OCR and screenshot secret redaction), with **no accounts**, **no analytics**, and **no telemetry**
- stores user settings in `~/.config/toolbox/config.json` and only accesses macOS permissions (Accessibility, Screen Recording, Automation) required by the specific modules you enable
- performs **no network access** except optional Sparkle 2 update checks and downloads from GitHub Releases, verified with EdDSA signatures and Apple Developer ID code signing and notarization

Any change that would introduce telemetry, unverified update execution, or unintended data exfiltration is considered a security regression and should be reported as one.

## Reporting a vulnerability

Please use GitHub's **private vulnerability reporting** for `ssa17/toolbox` when available. Otherwise, open a public issue with minimal detail and ask for a private contact channel.

Include wherever possible:

- Toolbox version and macOS version
- enabled modules
- a minimal reproduction

## Supported versions

| Version | Supported |
| ------- | --------- |
| 1.6.x   | ✅        |
| < 1.6   | ❌        |

Fixes are handled best-effort; there is no bug bounty.
