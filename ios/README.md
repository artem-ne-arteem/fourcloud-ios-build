# Fourcloud for iPhone

See the [architecture audit](../docs/IOS_AUDIT.md), [build guide](../docs/IOS_BUILD.md), and [release checklist](../docs/IOS_RELEASE_CHECKLIST.md).

Fourcloud runs as a native SwiftUI client for iOS 17 and later. Its API origin is `https://fourcloud.vercel.app`. Next.js stays the source of truth for Auth.js, PostgreSQL, model access, FC, chain execution and Platega on the web.

## Architecture

WKWebView and Capacitor would reuse more web components. Both would keep the Next.js deployment because the workspace requires server routes, authentication and persistent data. SwiftUI gives Fourcloud native navigation, keyboard handling, sharing and accessibility, while the app uses the existing JSON and NDJSON endpoints.

Authentication uses `ASWebAuthenticationSession` with the hosted Fourcloud login, a single-use PKCE-bound code (90 seconds), and a revocable 30-day bearer token stored in the device-only Keychain. The server stores hashes. The native app uses the same ownership checks and FC accounting as the web workspace.

- `Fourcloud/` contains the SwiftUI screens, URLSession client, model settings, security code, localization and assets.
- `FourcloudTests/` contains XCTest cases for request encoding, streaming events, sign-in state and deep links.
- `project.yml` generates the shared Xcode project and scheme via XcodeGen.
- `scripts/export-ipa.sh` uses signing material supplied by GitHub Actions.
- `/api/mobile/session` exchanges or revokes the native session; `/api/mobile/account` returns the authenticated user’s balance and usage.
- `/api/workspace`, `/api/chat` and `/api/credits/reconcile` are shared with the web client.

Chains support up to three sequential stages and optional automatic handoffs to team models. The timeline displays persisted results and provider-confirmed FC; a reservation can remain pending while the provider reconciles usage. Editing instructions, roles and context is supported per stage. Drafts are device-local. Files are currently unavailable because the existing chat API accepts text. History search covers the list returned by the existing API.

Pro includes 3,000 FC per period, capped at 9,000 FC. Ultra includes 10,000 FC, capped at 30,000 FC. The requested web prices are ₽590 and ₽1,690 respectively. iOS presents the existing balance and entitlements; it has no purchase controls or payment links.

## Run locally

On macOS with Xcode 26 and an iOS Simulator runtime installed:

```bash
brew install xcodegen
cd ios
xcodegen generate
open Fourcloud.xcodeproj
```

Select the Fourcloud scheme and an iPhone Simulator. Run with Cmd+R or test with Cmd+U. For a physical device select your development team and enable automatic signing for the local debug build. Use a developer-owned bundle ID if the default is unavailable and update all signing references together.

For a separate backend, set the HTTPS origin in `Service.swift` and apply `npx prisma migrate deploy` in the web project. For Apple login on the hosted page, configure `AUTH_APPLE_ID` as the Apple Services ID and `AUTH_APPLE_SECRET` as the Apple client-secret JWT. Register the HTTPS return URL `https://fourcloud.vercel.app/api/auth/callback/apple` and associate the Services ID with the app’s primary Apple App ID. Rotate the JWT before expiry. Existing Lingo/GitHub authentication uses the web project's configuration. Keep all provider secrets on the server.

Custom links use `fourcloud://chat?id=CONVERSATION_ID`. Shared links use the authenticated HTTPS workspace. To enable Universal Links, register Associated Domains on the App ID, regenerate its provisioning profile, set `FOURCLOUD_APPLE_TEAM_ID` in Vercel and set the GitHub Actions repository variable `FOURCLOUD_ENABLE_UNIVERSAL_LINKS=true`. The app uses `Fourcloud.entitlements` and the server publishes the association at `/.well-known/apple-app-site-association`. Test with a signed physical device.

## GitHub Actions and IPA

The Soft Premium workspace keeps five native tabs. Chat can open the same searchable history in a sheet, with drafts, model and Auto mode stored per conversation on the device. Chain confirmations show the actual stage order, wallet balance, run limit and any fetched estimate. The server currently supports three sequential or automatically delegated stages. Manual approval gates, background completion notifications, provider speed and context-length filters, and direct FC pack purchases require additional service support. The app prices passes through StoreKit using the storefront price returned by Apple.

The simulator validation includes light and dark screenshots for all five tabs. They are stored in the test result bundle in the GitHub Actions validation artifact. Verify native keyboard behavior, VoiceOver and motion on a physical device before App Store submission.

`validate.yml` checks lint, TypeScript, PostgreSQL tests and the production web build. `ios-ci.yml` tests the native scheme on an iPhone Simulator. `ios-release.yml` builds on a version tag and can be dispatched manually. With incomplete signing configuration, it uploads a simulator ZIP. Use `xcrun simctl install booted Fourcloud.app` after unzipping. A simulator ZIP runs only on a compatible simulator.

To sign a physical-device build yourself, select `unsigned-device` when dispatching `ios-release.yml`. Download **Fourcloud-iPhone-Unsigned-IPA** and extract `Fourcloud-Unsigned.ipa`. Sign it with your Apple Development identity and a matching iOS App Development provisioning profile containing your registered device. The default bundle identifier is `app.fourcloud.mobile`. See [Apple's development provisioning guide](https://developer.apple.com/help/account/provisioning-profiles/create-a-development-provisioning-profile/).

In Apple Developer, register `app.fourcloud.mobile`, create an Apple Distribution certificate, export the certificate and private key as an encrypted `.p12`, and create an App Store provisioning profile for that app. Add these values under GitHub repository Settings → Secrets and variables → Actions:

| Secret | Value |
| --- | --- |
| `APPLE_CERTIFICATE_BASE64` | `base64 -i distribution.p12 \| tr -d '\\n'` |
| `APPLE_CERTIFICATE_PASSWORD` | Password for the `.p12` export |
| `APPLE_PROVISIONING_PROFILE_BASE64` | `base64 -i Fourcloud.mobileprovision \| tr -d '\\n'` |
| `APPLE_TEAM_ID` | Apple Developer Team ID matching the profile |

Deploy the compatible Next.js API first. Push the branch to the intended GitHub repository, then create and push a tag such as `v1.0.0`. Download **Fourcloud-App-Store-IPA** from the workflow run or its GitHub Release. This is a distribution export for App Store Connect and TestFlight. To install on a tester's personal iPhone, upload it to TestFlight; alternatively build a development version from Xcode.

## App Store publication

1. Create the app in App Store Connect using the registered bundle ID. Upload the signed export with Transporter or Xcode and verify the build in TestFlight. Provide review credentials with usable credits and access to a chat and chain.
2. Complete App Privacy, privacy/support URLs and appropriate data-disclosure text for the deployed model gateways and providers. The app asks before any prompt is sent. Publish and verify the account-deletion flow required for apps that support creation of an account. Configure and test Sign in with Apple when required by Guideline 4.8.
3. Before selling digital subscriptions or FC in the app, implement StoreKit 2 products and verified App Store server transactions and notifications. Use an atomic, idempotent wallet grant keyed to each verified transaction, support restore, expiration and refunds, and protect the credit caps across stores. Preserve purchased FC according to Apple’s rules. Confirm that existing-account access fits the App Review policy for the selected storefronts. Platega stays available through the web product.
4. Verify a physical iPhone, the smallest supported simulator layout, Dynamic Type, dark mode, keyboard, offline recovery and Reduce Motion before submitting.

See [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) and [App Store submission requirements](https://developer.apple.com/support/upcoming-requirements/requirement-20260428a).
