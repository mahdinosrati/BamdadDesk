# BamdadDesk — validation and regression surface

Date: 2026-10-09. Status: pilot; not a production deployment certification.

Final Windows x64 portable artifact: 26,287,616 bytes. SHA256: `661D0358B0A49DDFBC1198C959DD2F96749D7060D8808058D73A8D0DBF05CB41`.

## Verified locally

- Panel: 7 pytest integration tests pass. They cover interactive first-admin/bootstrap policy setup, authentication, CSRF, admin permissions and revocation, enrollment limits, signed policies, device/group overrides, optimistic concurrency, release publication/download verification, login throttling, request-size limits and the shared option catalog.
- Native client: 4 Rust tests pass with `flutter,bamdad`, including Python-to-Rust signature compatibility, device binding/replay/tamper rejection, unsupported options/HTTP rejection, password protection during IPC synchronization and rejection of files owned by an ordinary user.
- Rust library check and release compilation succeed; Flutter desktop release and portable packaging are exercised by `branding/bamdad/build.ps1`. The final package checksum is recorded next to the EXE.
- Focused Dart analysis reports no errors or warnings; 10 informational deprecation notices remain, including the theme background property used by this Flutter baseline.
- Panel English and Persian navigation, RTL layout, policy form and empty-device dashboard inspected in a browser. Screenshots are in `screenshots/`; they show a local test database, not organization devices.
- PowerShell scripts parsed successfully; Linux installer and backup scripts pass Bash syntax checks. Syntax checks do not prove a clean-machine installation.

## Not yet verified

No Linux server installation, public DNS/TLS issuance, Docker cold install, two-device remote session, actual installed-service enrollment over HTTPS, managed update installation or backup restoration has been performed. The existing Windows service has not been replaced. Run these acceptance checks on a pilot Windows machine and a disposable Ubuntu server before organization-wide rollout.

The EXE is not Authenticode-signed. Remote printer and virtual-display drivers are not bundled; enabling a policy does not install an absent driver. The management agent reports version 1.5.1; the upstream application core remains 1.5.0. Future releases must advance the agent version as documented. This panel manages enrolled clients; it does not supply an in-browser remote desktop viewer or replace hbbs/hbbr.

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
| `flutter/lib/main.dart` | Apply the product theme when `BAMDAD_BRANDING` is enabled. |
| `flutter/lib/desktop/pages/desktop_home_page.dart` | Product logo, glass surface and managed status/update card. The feature-off path retains the original theme/logo/content. |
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
