# Fourcloud iOS audit

## Architecture today

The App Router web app and the SwiftUI client share the Next.js API, PostgreSQL and Prisma. Auth.js handles web identity, and iOS exchanges a PKCE-bound grant for a revocable Keychain token. The gateway supports Polza, OpenRouter and Vercel. The server owns pricing, reservations, settled FC and Platega entitlements. Each conversation already has a unique Prisma ID and owns its messages and runs. The existing run engine supports up to three sequential stages, with bounded automatic handoffs.

Keep SwiftUI. The app already compiles in Xcode and uses native navigation, accessible system controls, keyboard insets and Keychain. Capacitor and WKWebView would preserve the server dependency and replace these native interactions with a web container. Leave the web workspace and ledger authoritative.

## Conversation issue

The iOS store used a single workspace snapshot for both the directory and selected messages. Changing the selection discarded that snapshot, cleared the list and catalog, and installed a new fetch only after scheduling an asynchronous task. The draft was shared. Stream events also wrote directly to the currently selected chat ID. The previous revision check covered overlapping fetches after they began, but the routing and streaming state were still coupled. A physical-device trace of the original report was not available.

Separate directory data, a selected thread with a request generation, account-local drafts, and the bound streaming ID. Keep the list available during navigation, cancel superseded reads, reject stale replies, and scope writes and stream display to the conversation that started them. Existing drafts must remain readable.

## Other gaps and boundaries

- History rows need server timestamps and message previews. Add pagination and server search with owner checks. User removal should preserve messages and financial audit records.
- The existing editor supports roles, scoped context, reordering and automatic transfer. Enrich saved definitions, native status and estimates. The three-stage limit remains enforced by the server.
- Catalog pricing and capabilities must come from the server. Provider branding and use-case descriptions are advisory, while attachments, images and push need supporting APIs.
- Credits remain server-owned. Native purchases need a verified StoreKit integration and App Store review. The development IPA can be locally signed, and App Store/TestFlight export requires Apple signing material.
- Test the navigation race and stream routing independently, then build and run the test scheme on macOS. Paid-provider, real OAuth and physical-device tests require the corresponding access.
