# Fourcloud iOS build

## Checks and environments

The full project uses `validate.yml` for the web build and PostgreSQL tests, and `ios-ci.yml` for Xcode compilation and XCTest on a hosted iPhone Simulator. The private Fourcloud iOS repository carries the native sources and iOS workflows. The production API remains on Vercel. Apply Prisma migrations before publishing API changes.

Open the iOS workspace with Xcode 26 and XcodeGen. From `ios/`, run `xcodegen generate`, open `Fourcloud.xcodeproj`, and select the Fourcloud scheme. The minimum deployment target is iOS 17. App assets, the system launch screen, the privacy manifest and URL scheme are maintained with the native target.

## Build outputs

| Mode | Output | Use |
| --- | --- | --- |
| Automatic with no signing material | `Fourcloud-iPhone-Simulator` | Install the extracted app with `xcrun simctl install booted Fourcloud.app`. |
| Manual workflow input `unsigned-device` | `Fourcloud-iPhone-Unsigned-IPA` | Sign the extracted IPA with a development identity and a matching provisioning profile for a registered device. |
| Automatic with valid distribution material | `Fourcloud-App-Store-IPA` | Upload to App Store Connect and distribute via TestFlight or an App Store release. |

To make a signed distribution build, register the Bundle ID `app.fourcloud.mobile`, export the Apple Distribution identity as a password-protected `.p12`, and download its App Store provisioning profile. Store these GitHub Actions secrets in the private repository:

- `APPLE_CERTIFICATE_BASE64` contains the Base64 `.p12`.
- `APPLE_CERTIFICATE_PASSWORD` contains the export password.
- `APPLE_PROVISIONING_PROFILE_BASE64` contains the Base64 profile.
- `APPLE_TEAM_ID` contains the Team ID.

Launch the release workflow manually or push a `vMAJOR.MINOR.PATCH` tag. Tagged signed releases also attach the exported IPA to a GitHub Release. Upload the signed artifact with Transporter or Xcode. In App Store Connect, complete app privacy, support and privacy URLs, internal TestFlight testing, review access, storefront information and age rating. Verify required account deletion and eligible login options before submission. For sales of digital FC or subscriptions in iOS, implement StoreKit verification and refunds before exposing purchase controls. The web continues using Platega.

See [Apple development provisioning](https://developer.apple.com/help/account/provisioning-profiles/create-a-development-provisioning-profile/) and [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/).
