# gate_app

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Lab: Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Cookbook: Useful Flutter samples](https://docs.flutter.dev/cookbook)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

## Which server

A debug run talks to production unless it is given another server. A release
build has no default: it stops without an address.

    flutter build web --release --dart-define=API_BASE_URL=https://uat-api.vistarlogitek.com
    flutter run -d chrome --dart-define=API_BASE_URL=http://localhost:5000

`/api/v1/gate` is added when the address has no path. Such a build says
"Test server: ..." at the top of every page (`lib/core/config/env.dart`).

The website is built by Cloudflare with `bash cf-build.sh` (the build command in
its dashboard): `yash-feature` talks to production, every other branch to UAT;
the build variable `API_BASE_URL` (only `https://host`) overrides both.

## Usage analytics (event tracker)

`lib/core/telemetry/telemetry.dart`, using the in-house `vistar_event_tracker`
SDK (vendored in `packages/`, see its `VENDORED.md`). Read in the Platform
Console under Analytics > Event tracker.

**Off unless the build gets both `ET_APP_ID` and `ET_WRITE_KEY`**; without them
nothing is initialised and the app behaves exactly as before. To switch it on:

- Web (Cloudflare Workers Builds): add the build variables
  `ET_APP_ID=gate_app` and `ET_WRITE_KEY`; `cf-build.sh` passes them on.
- APK: `flutter build apk --release --dart-define=API_BASE_URL=https://api.vistarlogitek.com --dart-define=ET_APP_ID=gate_app --dart-define=ET_WRITE_KEY=wk_...`

Register the app and get its write key in the Platform Console, Settings >
Event tracker. Events go to the host of `Env.baseUrl` (a UAT build reports to
UAT); `ET_BASE_URL` overrides it.

Sent: screen views by route pattern (ids, plates and reference numbers
replaced), sign-in / sign-out (the user as `gate:<id>` with role and
organisation code), named actions from successful writes (`gate_entry_created`,
`challan_scanned`, `gate_out_recorded`, `gate_entry_approved`, ... see
`_actions`), failed API calls (5xx / no connection) and client errors by type.
Never sent: request or response bodies, names, phone numbers, vehicle plates,
driver or vendor names, challan / invoice numbers, photos or recognised (OCR)
text. Nothing is awaited by a screen, a gate entry, a sign-in or a sign-out;
start-up waits at most 2 s; the event queue is capped at 200.
