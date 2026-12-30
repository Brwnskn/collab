# CollabRater — internal repair candidate
**Date:** December 30, 2026. **Status:** source repairs written; build freeze remains.

## Baseline and scope
The repairs are based only on the supplied CollabRater-code (1)(1).zip, 526 files. The original was preserved. No newer GitHub revision, branch configuration or account permissions were verified. Reconcile any newer changes before applying.

The separate attached reviewing-help-guide transcript contains prior recommendations, not an authoritative updated repository. The five separate foundational architecture gaps (Section Three, WebRTC authentication/capabilities, BYOK vault persistence, offline conflict clocks, budget/auth boundary) are not certified by this CI/vault patch and remain separate verification work. No missing code was invented.

## Implemented in the local candidate
- Strict current-catalog simple ICU placeholders, counts and missing keys; cwd-independent. Complex plural/select/escaped-brace forms deliberately fail closed until the grammar is upgraded. Flutter gen-l10n remains required.
- Controlled server readiness and bounded EXIT cleanup, with original exit code retained. Windows and Android share the same helper.
- A single storage/key policy. Debug practice KEYS=false is memory-only; normal practice uses a namespaced secure store and separate workspace path. Production format/path unchanged. Internal persisted fixture has an additional safe ID. KEY=false is ignored outside debug practice. Fake AI test behavior requires explicit debug practice TEST_FAKE_AI=true, KEYS=true and CI_TEST_RUN; it cannot be enabled in release/profile. No production path reset.
- Both controlled device workflows run compiled storage mode tests with KEYS=false and KEYS=true (no fake AI), then persisted mock-conversation tests. Windows first/second use the same fixture ID.
- Exact Android test APK application ID validated, checksummed APK artifact. Windows executable/required DLL presence gate; separate screenshot artifacts, diagnostic failures preserved.
- Every workflow action pinned to official release commits. CI triage uses actual workflow names, read-only permissions, exact failed commit, separate notes and artifact manifest. It generates a candidate patch, not a PR or push.
- No real AI provider calls in the updated system test; mocked rejection of two representative providers. Existing other controlled tests are retained.
- Exact SHA approval guard on build-windows/build-android and opt-in CI triage. No remote variables were created.

## Verified pins
| Action | Version | Full commit |
|---|---|---|
| checkout | v7.0.1 | 3d3c42e5aac5ba805825da76410c181273ba90b1 |
| upload-artifact | v7.0.1 | 043fb46d1a93c77aae656e7c1c64a875d1fc6a0a |
| setup-node | v7.2.0 | 8fccf151e3ba8038c300f83b40c8fd1e94f9c5ce |
| setup-java | v6.2.0 | 77dd5b2ce225ea11469928ac317850245a74ae78 |
| download-artifact | v8.0.2 | 9000827ccba6bdab643e8b6fd33ac0654aef8333 |
| android-emulator-runner | v2.38.0 | a421e43855164a8197daf9d8d40fe71c6996bb0d |

Official source: each upstream GitHub release and linked commit. Existing Node 22 target and JDK 17 unchanged. Action runtime compatibility and runner SDK paths still need the approved controlled run.

## Local evidence
- 7/7 Python regressions passed: baseline, missing key, malformed brace, incorrect placeholder, duplicate placeholder, successful and failed test teardown.
- Actual local Node 24.24.0 server responded over HTTP twice, with simulated app exit 0 and 7; port closed both times and status preserved. This was not a Flutter integration test or WebRTC test.
- 12/12 workflow YAML documents parsed. Full SHA references verified structurally. Changed Android/Windows/triage POSIX shell blocks passed bash syntax checks.
- Three Dart storage unit test cases and compiled-mode integration tests added, NOT RUN (Flutter and Dart unavailable). Actual Windows/Android builds, generated package ID, DLLs, screenshots, PowerShell, installations, real secure storage, artifact downloads and GitHub guards NOT RUN.
- 33/33 locales written according to existing checker; 0/33 fluent review. No translation-quality/production readiness claim.

## Owner decisions and safe activation
1. Review candidate against latest repository; use the patch only if it applies cleanly. Do not blindly replace files changed after the archive.
2. Confirm Android distribution changes from the old android-download force-push to Actions artifact CollabRater-Android-test-copy. Existing users of the old branch need a new delivery route.
3. Existing practice files/keys are not migrated automatically. They remain untouched but will not appear in the new namespace. Decide whether and how to migrate them before giving updated copies to existing testers; no production keys should be copied.
4. Configure repository variables APPROVED_ANDROID_SHA or APPROVED_WINDOWS_SHA to the exact commit reviewed and authorized by Carl only. With unset variables or a mismatching SHA, check and downstream build skip. A skipped run is NOT a passing test. Remove the approval variable when done; re-running the same approved SHA is still possible while it remains set. Other preexisting workflow branches have not been made owner-gated. Branch protection and variables must be checked independently in GitHub.
5. ENABLE_CI_TRIAGE must equal true to allow failure triage; leave off until approved. The workflow must exist on the default branch for workflow_run triggers. The public repository may expose artifacts/logs to authorized viewers; separate engineering evidence from tester handoff, do not put real keys/accounts or personal data in logs.
6. Run local preflight first: python3 tools/test_preflight_repairs.py; python3 tools/check_languages.py. When Flutter is available, from app run flutter pub get, flutter gen-l10n, flutter analyze --no-fatal-infos and flutter test. The strict --release language check remains a pre-production gate requiring fluent review.
7. After explicit owner authorization, run Android controlled build once, inspect actual job results and artifact, then Windows once. SHA pinning precedes rather than follows testing. Do not report success for skipped jobs. Revalidate exact binaries and diagnostics.
8. Only after required controlled checks pass, issue independent beta copy and neutral tester instructions. Keep engineering results/expected outcomes separate.

**No repository commit, push, remote build, real-provider payment or independent user test was initiated.**

**Note, Dec 30, 2026, after joining:** decision 3 above no longer applies. A test copy's chats and keys stay in their old place and still open. See `CHATGPT_REPAIR.md`.
