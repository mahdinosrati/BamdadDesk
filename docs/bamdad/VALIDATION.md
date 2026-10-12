# BamdadDesk — validation and regression surface

Date: 2026-10-09. Status: pilot; not a production deployment certification.

Final Windows x64 portable artifact: 26,289,152 bytes. SHA256: `AE8C80BC6FEF4638CC4A63496605CFCB3975D1AA7D1E311BAED3771965F96325`.

## Verified locally

- Panel: 10 pytest integration tests pass. They cover interactive first-admin/bootstrap policy setup, authentication, CSRF, admin permissions and revocation, enrollment limits, signed policies, device/group overrides, optimistic concurrency, release publication/download verification, login throttling, request-size limits and the shared option catalog.
- Native client: 5 Rust tests pass with `flutter,bamdad`, including Python-to-Rust signature compatibility, device binding/replay/tamper rejection, unsupported options/HTTP rejection, password protection during IPC synchronization and rejection of files owned by an ordinary user.
- Rust library check and release compilation succeed; Flutter desktop release and portable packaging are exercised by `branding/bamdad/build.ps1`. The final package checksum is recorded next to the EXE.
- Focused Dart analysis reports no errors or warnings; 9 informational deprecation notices remain, including the theme background property used by this Flutter baseline.
- Panel English and Persian navigation, RTL layout, policy form and empty-device dashboard inspected in a browser. Screenshots are in `screenshots/`; they show a local test database, not organization devices.
- PowerShell scripts parsed successfully; Linux installer and backup scripts pass Bash syntax checks. Syntax checks do not prove a clean-machine installation.

## Not yet verified

No Linux server installation, public DNS/TLS issuance, Docker cold install, two-device remote session, actual installed-service enrollment over HTTPS, managed update installation or backup restoration has been performed. The existing Windows service has not been replaced. Run these acceptance checks on a pilot Windows machine and a disposable Ubuntu server before organization-wide rollout.

The EXE is not Authenticode-signed. Remote printer and virtual-display drivers are not bundled; enabling a policy does not install an absent driver. The application and management agent report BamdadDesk 1.6.0, based on the upstream 1.5.0 source. Future releases must advance the agent version as documented. This panel manages enrolled clients; it does not supply an in-browser remote desktop viewer or replace hbbs/hbbr.

Disabling a device revokes its management API access; it does not terminate its remote desktop service or erase its last policy. Removing a password override restores inheritance. A locally configured password takes precedence over the build preset on unmanaged devices; a managed password policy is authoritative after successful application. Re-enrollment and signing-key replacement require administrator handling as described in the panel guide.

## Mandatory minimization review

The following existing runtime paths change for the requested features. New management logic remains in dedicated modules. Eight existing-file diffs were compared with upstream commit `fada664df7a294d1d1a9ca3e7cd3637069122f17`; review artifacts are local under `.bamdad-build/upstream-review`. The original bootstrap hooks are also documented below. No unrelated cleanup or legacy Sciter rewrite was introduced.

| Existing file / path | Necessary change |
| --- | --- |
| `Cargo.toml`, `src/lib.rs` | Add and gate the BamdadDesk feature/module on Windows. |
| `src/core_main.rs` | Thin startup hook loads product defaults and verified cached management policy. |
| `src/lang.rs` | Feature-gated replacement of displayed brand and website text. |
| `src/rendezvous_mediator.rs` | Thin service-start hook launches the opt-in management worker. |
| `src/ipc.rs`, `src/server.rs` | Three configuration-sync hooks prevent an older local UI password from overriding an active managed password. Other configuration fields are retained. |
| `src/platform/windows.rs` | Register the dedicated Windows ownership/ACL verifier. Message-box brand text is staged only during the product build. |
| `src/flutter_ffi.rs` and generated bridge files | Expose management status and user-confirmed update launch. Unsupported builds use inert fallback methods. |
| `flutter/lib/main.dart` | Apply only the Vazirmatn font when `BAMDAD_BRANDING` is enabled. |
| `flutter/lib/desktop/pages/desktop_home_page.dart` | Original layout and colors restored, while the staged product logo and managed status/update card remain. The feature-off path retains the original theme/logo/content. |
| `flutter/pubspec.yaml`, resolved lock/generated files | Bundle Vazirmatn fonts and build the Flutter/bridge dependencies. |
| Build-staged Flutter link/tab files, Windows Runner resources, portable metadata/assets | Replace visible brand, URLs, icons and package name; `build.ps1` restores original source files in `finally`. |

`src/bamdad.rs`, `src/bamdad/management.rs`, `src/platform/windows/bamdad_management.rs`, `flutter/lib/bamdad/`, `bamdad-control/`, branding scripts and documentation contain the feature-specific additions. The shared `hbb_common` submodule remains at exact commit `229b904508364c8997aad0fb5af57effac859f60` without internal edits. Capture, codecs, input injection and the remote authentication algorithm are not rewritten.

## Repeatable checks

```powershell
. ./branding/bamdad/environment.ps1
cargo +stable test --locked --lib --features flutter,bamdad bamdad -- --test-threads=1
Push-Location bamdad-control
../.bamdad-build/control-venv/Scripts/python.exe -m pytest -q
Pop-Location
Push-Location flutter
dart analyze lib/bamdad lib/main.dart lib/desktop/pages/desktop_home_page.dart
Pop-Location
```

Follow `BUILD.fa.md` for a fresh toolchain and `PANEL.fa.md` for a deployment acceptance run. Private build configuration, panel data, tokens, signing keys and generated portable payloads are excluded from source publication.

## Changes in 1.6.0 and regression surface

- `bamdad-control/control/app.py`: existing admin, inventory, enrollment, policy and audit routes now enforce group scopes; heartbeat adds platform/user metadata. These changes are required to prevent direct-ID access outside a scoped administrator's groups. Existing administrators retain global scope; new `devices.connect` permission is not granted automatically.
- `control/storage.py`: additive tables for scopes, device details and events, plus an audit group column. The upgrade test preserves an old audit row and verifies new group-aware writes. Back up data before upgrade; downgrade requires the matching old backup.
- `control/catalog.py`: adds the desktop-launch permission. The remote-policy option schema is unchanged.
- `static/app.js` and `static/style.css`: new dashboard, event pages, device detail form and scope controls; English/Persian navigation and RTL charts inspected with synthetic DEMO data. Event timestamps are client-reported; list order is receipt order. Closed events show duration only when a matching authorization in the same group is recorded.
- `src/server/connection.rs`: one feature-gated hook in the existing audit path queues events for enrolled clients. The existing upstream audit path is retained unchanged when the feature is disabled; before enrollment the new function is inert.
- `src/bamdad.rs` and `src/bamdad/management.rs`: register the dedicated audit module, start its worker after enrollment, and include OS/user metadata in heartbeat.
- `flutter/lib/bamdad/theme.dart` and `flutter/lib/desktop/pages/desktop_home_page.dart`: remove glass/color/shape overrides at the owner's request. The default logo loader uses the BamdadDesk build asset; font and management functionality remain.
- `Cargo.toml`, `Cargo.lock`, `flutter/pubspec.yaml`: release number only; no dependency upgrades.

Each existing-file change above was inspected for necessity. New logic stays in `scopes.py`, `reporting.py` and `src/bamdad/audit.rs`; there is no submodule bump or unrelated refactor.

## Temporary password investigation

The previous portable build and the final 1.6.0 portable EXE both displayed a generated temporary password locally with both-password mode and password approval enabled. No password-generation code was changed: the reported dash has not been reproduced under those settings. A dash is expected for permanent-only verification, click-only approval or a stopped remote service. The reporting user's exact approval mode remains to be confirmed. Do not infer the portable build's state from an older installed client. Two-device authentication with the displayed password is still an acceptance test, not claimed here.

Connection events use a bounded memory queue (512 waiting events plus a pending batch). Service restarts or long outages may lose events; missing close events never establish that a session is still active. Peer ID/name are not verified panel-admin identities. Device/group policy permissions control the panel, not manual connections made independently with a valid remote password. No in-browser viewer was added; that feature was explicitly deferred.

## Client 1.7 / Control 1.2 — 2026-10-12

Five native Bamdad module tests passed, including signed management-address validation. Windows release packaging completed. SHA256: B94CB09342D96AED14C89F92559716D8621D09B895BF1119BF157C659901D57E. Public panel CI run 38240095109 passed API, NSIS, Docker, RustDesk restart/key persistence and HTTP/HTTPS-proxy installer checks. No production/test server was contacted. Real Windows service installation and public ACME issuance remain untested.

Regression surface: src/bamdad/management.rs adds signed API migration and refreshes the update endpoint; src/bamdad/audit.rs refreshes the event endpoint. Both are confined to managed Bamdad operation. Cargo.toml, Cargo.lock and flutter/pubspec.yaml update release metadata. No ordinary remote desktop transport or unmanaged runtime path was changed.

