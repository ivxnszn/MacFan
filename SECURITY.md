# Security and hardware safety

Please do not report private fan-control keys, helper credentials, or machine-specific telemetry in a public issue.

MacFan uses a deliberately narrow, local root helper. It accepts validated semantic fan requests, authenticates the local app and user, clamps requests to discovered hardware limits, and restores macOS/System control when its heartbeat expires.

The helper answers one app only: the exact build that was installed with it. macOS checks the signature of every message against that build, so rebuilding or replacing MacFan disconnects it from the helper until the installer runs again. Release builds are signed with the hardened runtime and refuse debuggers; `Scripts/check-signing.sh` verifies both before anything is installed.

MacFan is signed without an Apple developer identity, so macOS cannot tell you who built a copy. Get it from this repository, and check it with `gh attestation verify MacFan.zip --repo ivxnszn/MacFan`.

Apple Silicon fan writes use private, unsupported interfaces. Hardware behavior can change across macOS and firmware releases. The helper is best-effort. On some Macs, monitoring stays available while fan control remains unverified or unavailable.

For a suspected safety or security issue, open a private GitHub security advisory instead of posting reproduction details publicly. Include the macOS version, MacFan version, and a sanitized description; never include your telemetry database or administrator password.
