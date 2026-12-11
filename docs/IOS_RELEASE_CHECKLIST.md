# Fourcloud iOS release checklist

## Verification matrix

| Function | Status | Evidence |
| --- | --- | --- |
| Authorization and sign-out | API verified | PostgreSQL tests and a local HTTP smoke test cover single-use exchange, protected reads and revocation. Real provider sign-in needs an account. |
| New chat | Backend verified | The PostgreSQL regression creates a separate C and retains A and B. |
| Reopen existing chat | Backend verified | Authenticated HTTP reads return the selected conversation and only its messages. |
| Rapid chat switching | Simulator verified | XCTest exercises stale loads. XCUITest opens A and B, sends in B, returns to A, reopens B and creates C before restarting the app. |
| Send to the selected chat | Backend verified | PostgreSQL verifies that submitting to B writes in B and preserves A. Paid live provider requests were excluded from checks. |
| Markdown | Implemented | Text, headings, lists, common pipe tables and fenced code. Complex Markdown structures still need a device check. |
| Model catalog and selection | Implemented | The configured gateway catalog supplies model IDs, provider, descriptive text and prices. Verify live selection after signing. |
| Auto Router | Implemented | Server applies priority, allowed models and preferences. Explicit mentions take priority. Live provider selection still needs a device check. |
| History and archive | HTTP verified | Search, previews, pagination, owner isolation, hidden removal and retained records. Native controls still need an end-to-end account test. |
| Chains | Backend verified | Existing retry and context tests pass. Server estimates use the same stage-message construction as execution. |
| Chain execution | Backend verified | Retry, stage order and actual FC are covered by server tests. Run a complete paid chain on a test account before distribution. |
| FC | Backend verified | Reservation, settlement, refunds and caps are covered by PostgreSQL tests. |
| Plans | Read-only in iOS | Active entitlement, server-configured RUB price and included FC are returned by the existing account backend. |
| Settings and profile | Implemented | Keychain sessions and account-local state. Exercise controls and accessibility on physical hardware. |
| Light and dark themes | Implemented | Central Soft UI tokens, system typography and layout insets. Validate both themes and Dynamic Type visually. |
| GitHub Actions | Verified for development | The iOS tests and the device build use separate jobs. The API was built locally and on Vercel. |
| iOS device build | Artifact verified | Version 1.1.0, build 4. The IPA contains an ARM64 iPhoneOS binary and excludes the Debug-only UI test transport. |
| Signed iOS release | Pending signing | The development package supports manual signing. Store and TestFlight builds need distribution signing material. |

The UI tests run with an isolated Debug transport. PostgreSQL and HTTP checks verify the real API separately. Live identity-provider sign-in and paid generation need the physical-device pass below.

## Code map

- `ios/Fourcloud/App/`, `Core/`, `Models/`, `Networking/` and `Authentication/` contain the application shell, state, data models, API transport and Keychain sign-in.
- `ios/Fourcloud/Features/`, `DesignSystem/` and `ru.lproj/` contain the screens, Soft UI tokens and Russian localization.
- `app/api/mobile/history`, `app/api/mobile/account`, `app/api/workspace`, `app/api/chat` and `app/api/chains/estimate` contain the server changes. The additive Prisma migration adds the removal marker for conversations. FC and usage records stay linked to retained conversations.
- `ios/FourcloudTests/`, `ios/FourcloudUITests/` and `tests/mobile-conversation.postgres.test.mts` cover client state, iOS navigation and chat writes.
- `.github/workflows/validate.yml`, `ios-ci.yml` and `ios-release.yml` define the web checks, iOS simulator checks and IPA build.

## Physical-device pass

- Sign in with an existing account. Open A and B, send in B, reopen A, then create C and relaunch. Check that the selected tab, current conversation and drafts return.
- Try @mention and manual model selection. Compare the selected route with the displayed reason and settled provider cost.
- Run a chain, cancel a running request and retry a failed step. Confirm the editor budget and final FC agree with the server.
- Review layout on a small and a large iPhone, with the keyboard open, larger text, VoiceOver, Reduce Motion and poor connectivity.
- Verify universal links with the app association entitlement and configured Apple Team ID. Check the URL scheme and the signed provisioning profile.
- Submit only after reviewing privacy disclosures, account deletion, sign-in requirements and the StoreKit path for digital purchases. [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/).
