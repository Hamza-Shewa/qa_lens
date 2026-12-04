# qa_lens

A bug-report button for Flutter QA builds. Wrap your app once. Testers then tap a floating button on any screen and get:

- the full route of the screen, such as `/login/home/ads/ad`, or the real URL in router apps
- a screenshot that leaves out the qa_lens button
- every HTTP call made on that screen, with headers and bodies, and secrets masked
- layout errors such as overflows, with the `file:line` in your code
- uncaught errors on that screen
- an optional note and a **Blocker** switch, which is off by default

Captures are saved on the device and survive restarts. From the list, one button builds a **PDF** summary or an all-inclusive **HTML** report and opens the share sheet.

## Setup

```yaml
dependencies:
  qa_lens: ^0.1.0
```

```dart
void main() {
  runApp(QaLens(
    enabled: flavor == 'qa', // default: kDebugMode
    child: const MyApp(),    // MaterialApp, MaterialApp.router, GetMaterialApp…
  ));
}
```

That is all. You don't add a navigator observer, an HTTP interceptor or any setup in `MaterialApp`. When `enabled` is false, `QaLens` returns `child` unchanged and installs nothing.

### Options

| Flag | Default | What it does |
|---|---|---|
| `enabled` | `kDebugMode` | Turns qa_lens on. Use your flavor or a `--dart-define` to turn it on in QA builds. |
| `redact` | `true` | Masks tokens, passwords, OTPs, card numbers and similar values before a capture is saved. Turn it off only for reports that stay inside the team; those reports then say **Secrets visible**. |
| `pdfReport` | `true` | Offer the PDF report. |
| `htmlReport` | `true` | Offer the HTML report. At least one of the two must be on; an assertion checks this. |
| `duplicateWindow` | 1 s | Identical calls (same method, URL and body) this close together are flagged **possible duplicate**. |
| `maxBodyBytes` | 64 KB | How much of each request and response body is kept. |
| `captureImageRequests` | `false` | List image downloads with the other calls. When off, they are only counted. |
| `projectPackages` | from the app | Your package names, used to tell your widgets from those of dependencies when locating a layout error. Rarely needed. |
| `showButton` | `true` | Hide the floating button and trigger captures yourself (see below). |
| `locale` | device | Language of qa_lens's own screens: English or Arabic, with full right-to-left layout. |

### Your own trigger

```dart
QaLens.of(context).capture();       // same as tapping the button
QaLens.of(context).openCaptures();  // the list
```

Once there are captures, a list button showing their count sits under the camera button; tap it, or long-press the camera, to open the list. You can drag the button to either side of the screen.

### Clients created before `runApp`

Dio creates its `HttpClient` lazily, so it is captured whenever you create it. A package:http `Client()` built in `main()` before `runApp` is not. For those apps, make this the first line of `main`, with the same `enabled` you give `QaLens`:

```dart
QaLens.install(enabled: flavor == 'qa');
```

Like `QaLens`, it defaults to debug builds only, and with `enabled: false` it does nothing: a production build does not wrap its HTTP clients or keep their calls in memory.

## How it works

- **HTTP.** qa_lens installs an `HttpOverrides` that wraps every `dart:io` `HttpClient`. Dio, package:http, Chopper, Retrofit and `NetworkImage` all use it, so they are captured with no interceptor. If your app already sets its own `HttpOverrides` (for example to accept a QA server's self-signed certificate), qa_lens creates its clients through yours, so your settings keep working. If you set yours later, qa_lens wraps it again.
- **Route.** On each capture qa_lens walks the element tree and joins every route on the navigator stack, nested navigators included. It uses `settings.name`, or the screen's widget type for unnamed routes. In `Router` apps (go_router, auto_route, beamer) it also records the current URL, query included; with `redact` on, secrets in that query are masked like any other. A dialog or sheet open at the time shows as `/home/ads/ad › Dialog`.
- **Calls on this screen.** Each call is tagged with the route that was current when it started. A screen that is popped and pushed again starts with a clean list.
- **Errors.** qa_lens chains `FlutterError.onError` and `PlatformDispatcher.onError`, and always calls the previous handler, so Crashlytics, Sentry or your logger still see every error.
- **Storage.** JSON and PNG files go in the app's support folder under `qa_lens/`. On the web they are kept in memory.

## Reports

Both reports list blockers first, then the newest captures.

- **PDF:** a cover page with app, version, build mode, device, redaction state and totals, followed by a contents table with page numbers. Each capture gets a page with its screenshot, note, device, calls table, failed calls with their request and response, layout issues and errors. Bodies longer than 40 lines are shortened. Arabic text is shaped and laid out right to left.
- **HTML:** one offline file with everything in it. Filters cover blockers, failed calls and duplicates. Any request expands to show the full URL, query, headers and bodies, with copy buttons. The page has a light and a dark theme and prints cleanly.

## Privacy

With `redact: true` (the default), values are masked as `***` **before** they are written to disk. The values masked are:
- authorization, cookie, API-key and CSRF headers
- any header, query, form, JSON or XML key made of a word such as `token`, `secret`, `password`, `otp`, `pin`, `phone`, `card`, `iban`, `session`, `jwt` or `signature`, including plurals and numbered keys (`tokens`, `password2`)
- any key that contains a long word such as `password`, `token`, `secret` or `cardnumber` anywhere, so `refreshtoken` is masked too
- the password in `user:password@host`, key/value pairs in a URL fragment (`#access_token=…`), and token-like path segments
- URLs and secrets in a call's error text, and in error and layout messages

Masking errs on the side of hiding: an ordinary key such as `X-Mobile-App-Version` may be masked too. Not masked: stack traces, JSON stored inside a string value, XML attributes, and tokens under ordinary keys.

The HTML report shows how many values were masked in each request. Reports are shared only when the tester chooses to share them.

## Known limits

- **Release builds:** Flutter reports no layout errors there. The report says that layout checks were unavailable.
- **Native HTTP clients:** cronet_http, cupertino_http and gRPC are not captured. On the web nothing is captured, because the web has no `dart:io`. The report says when network capture is unavailable.
- **Navigation timing:** a call fired in the same frame as a navigation can be tagged to the new screen.
- **HTML report fonts:** they are not embedded, so the page uses the viewer's system fonts. The PDF embeds IBM Plex Sans, IBM Plex Sans Arabic and JetBrains Mono.
- **App size:** the bundled fonts add about 1.4 MB to the app, and the `enabled` flag cannot remove them.
- **Icons:** qa_lens's icons come from the Material icon font, so the host app needs `uses-material-design: true`. Flutter's app template sets it by default.
- **Build progress:** progress is counted per capture while screenshots are prepared. The final layout step shows a spinner without a count.
- **Predictive back:** while a qa_lens sheet or page is open, a back swipe closes it and leaves your app alone. This was checked on an Android 17 emulator, on a second screen and on the root screen. qa_lens pages close without the swipe preview animation. An app that claims the back swipe itself, outside Flutter's page transitions, is not held back.
- **Tester name:** there is no tester-name setting yet, so the report's Tester field stays empty.

## Example

`example/` is a small app with planted bugs: an overflowing price row, a failing call that is fired twice, and a button that throws. It serves its data from the device, so it works offline.

```
cd example
flutter run
```

## Licence

MIT, see `LICENSE`. The bundled fonts are under the SIL Open Font License; see `assets/fonts/OFL-*.txt`.
