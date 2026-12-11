# Fourcloud iOS purchases

The wallet uses StoreKit 2 for 30-day, non-renewing passes. App Store Connect controls the prices shown by StoreKit. Fourcloud uses its existing server-side Pro and Ultra FC grants and carryover caps. Existing web purchases still use Platega and share the same FC wallet.

## App Store Connect and Vercel

1. Under the iOS app for `app.fourcloud.mobile`, complete the Apple paid-app agreement, banking and tax configuration.
2. Create two **Non-Renewing Subscriptions** with IDs `app.fourcloud.mobile.pro.30days` and `app.fourcloud.mobile.ultra.30days`. Add localized names and descriptions, choose storefront prices, and submit the products for review.
3. In production, set the numeric App Store Connect app ID as `APP_STORE_APP_ID` and set `APP_STORE_ENVIRONMENT=Production`. After the products and endpoint are ready, set `APP_STORE_BILLING_ENABLED=true`. Keep that switch off to hide checkout while still verifying previously purchased passes.
4. Configure the production App Store Server Notifications V2 URL as `https://fourcloud.vercel.app/api/billing/storekit/notifications`. Configure a dedicated Sandbox URL with `APP_STORE_ENVIRONMENT=Sandbox` and a separate test database. The production Vercel environment refuses Sandbox receipts.
5. For Sandbox verification, connect a signed debug or TestFlight build to the Sandbox API using the Swift API origin. Verify purchase, account binding, restore, refund, and App Store notifications before enabling production sales. A manually signed development IPA and unapproved store products do not establish that live payments work.

Apple's signing credentials are unnecessary for verification configuration: the server checks Apple signatures and uses the public Apple PKI trust roots. The StoreKit transaction is attached to the authenticated Fourcloud account using `appAccountToken`. Repeated delivery does not grant credits twice. Signed refund and refund reversal changes are audited against the original credit lot.

## HTML and model artwork

Assistant replies with fenced HTML or a complete HTML document display a file card. The card offers source and a non-persistent, isolated WebKit preview. Local HTML, CSS and inline JavaScript are supported. HTTP resources, connections, downloads, forms and external navigation are blocked in the preview.

Bundled model marks come from the MIT-licensed LobeHub Icons static SVG release 1.107.0. The iOS app includes the project's license notice. Provider names and logos belong to their respective owners. [LobeHub Icons](https://icons.lobehub.com/)

[Apple StoreKit documentation](https://developer.apple.com/documentation/StoreKit/in-app-purchase) · [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/)
