# qa_lens

A bug-report button for Flutter QA builds. Wrap your app once. Testers then tap a floating button on any screen and get:

- the full route of the screen, such as `/login/home/ads/ad`, or the real URL in router apps
- a screenshot that leaves out the qa_lens button
- every HTTP call made on that screen, with headers and bodies, and secrets masked
- layout errors such as overflows, with the `file:line` in your code
- uncaught errors on that screen
- an optional note and a **Blocker** switch, which is off by default
- a mark-up step: draw on the screenshot, or cover personal data, before saving

In the capture sheet, tap the **HTTP calls** row to look through them before saving. A note is typed in the direction of its first letter, so Arabic reads right to left and English left to right whatever the language of the screen.

Captures are saved on the device and survive restarts. To change one, open it and tap the pencil: you can rewrite the note, switch **Blocker** and draw more on the screenshot (marks already saved cannot be undone). To delete one, swipe its card or tap the bin on it, then tap **Undo** in the message if you change your mind. From the list, one button builds a **PDF** summary or an all-inclusive **HTML** report and opens the share sheet.

**Mark-up.** In the capture sheet, tap **Mark up** under the screenshot to draw on it before saving: a pen, boxes, arrows, and **Hide**, which covers personal data with a solid black box. A blur could be reversed; the box cannot, and the pixels under it are not kept. There are four colours (red by default), Undo and Clear. **Done** saves the marked-up image in place of the screenshot, so the list and both reports show it. **Cancel** or back keeps the screenshot as it was, and asks first if you have drawn on it.

## Setup

Add it to your app:

```sh
flutter pub add qa_lens
```

```dart
void main() {
  runApp(QaLens(
    enabled: flavor == 'qa', // default: kDebugMode
    child: const MyApp(),    // MaterialApp, MaterialApp.router, GetMaterialApp…
  ));
}
```

That is all. You don't add a navigator observer, an HTTP interceptor or any setup in `MaterialApp`. When `enabled` is false, `QaLens` shows nothing and installs nothing. Switching it on or off at run time keeps your app and its state.

### Options

| Flag | Default | What it does |
|---|---|---|
| `enabled` | `kDebugMode` | Turns qa_lens on. Use your flavor or a `--dart-define` to turn it on in QA builds. |
| `redact` | `true` | Masks tokens, passwords, OTPs, card numbers and similar values before a capture is saved. Turn it off only for reports that stay inside the team; those reports then say **Secrets visible**. |
| `pdfReport` | `true` | Offer the PDF report. |
| `htmlReport` | `true` | Offer the HTML report. At least one of the two must be on; an assertion checks this. |
| `duplicateWindow` | 1 s | Identical calls this close together are flagged **possible duplicate**. Calls are compared on their method, URL and whole body before masking, so `?phone=111` and `?phone=222` are not flagged. |
| `maxBodyBytes` | 64 KB | How much of each request and response body is kept. |
| `captureImageRequests` | `false` | List image downloads with the other calls. When off, they are only counted. Either way, images never push other calls out of the log: when it is full, the oldest image goes first. |
| `projectPackages` | from the app | Your package names, used to tell your widgets from those of dependencies when locating a layout error. Rarely needed. |
| `showButton` | `true` | Hide the floating button and trigger captures yourself (see below). |
| `responseRules` | none | Read a call's real result from its response body (see below). |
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

### Backends that answer 200 to everything

When the status code is always 200 and the body says what happened, tell qa_lens which field to read:

```dart
QaLens(
  responseRules: const [
    QaResponseRule(
      field: 'type',
      values: {1: QaOutcome.success, 2: QaOutcome.error, 3: QaOutcome.info},
      otherwise: QaOutcome.error,
      message: 'messages',
    ),
  ],
  child: const MyApp(),
)
```

A call a rule marks as `error` counts as failed in the sheet, the list and both reports, with the field's value and the server's message. `warning` and `info` are coloured amber and blue and not counted as failed. In both reports, what a rule said (`type = 2`) is a chip on the call in that colour; a rule that says `success` adds no chip.

- `field` and `message` are paths in the JSON body, dotted for nested values: `meta.status`, `errors.0.code`.
- The first rule with an opinion wins. A response without the field, or one that is not JSON, is left to its status code.
- A rule never clears an HTTP 4xx, 5xx or network error.
- A body longer than `maxBodyBytes` is cut short, so it cannot be read.
- The parts match `http_rules` in `tidy_log.yaml`, but qa_lens does not read that file: write the rules in code.
- A rule reads the body before secrets are masked, so a rule on a masked field (`pinStatus`, say) still decides the colour and the failed count, while its value shows as `***`.

## How it works

- **HTTP.** qa_lens installs an `HttpOverrides` that wraps every `dart:io` `HttpClient`. Dio, package:http, Chopper, Retrofit and `NetworkImage` all use it, so they are captured with no interceptor. If your app already sets its own `HttpOverrides` (for example to accept a QA server's self-signed certificate), qa_lens creates its clients through yours, so your settings keep working. If you set yours later, qa_lens wraps it again, and each request is still recorded once.
- **Route.** On each capture qa_lens walks the element tree and joins every route on the navigator stack, nested navigators included. It uses `settings.name`, or the screen's widget type for unnamed routes. In `Router` apps (go_router, auto_route, beamer) it also records the current URL, query included; with `redact` on, secrets in that query are masked like any other. A dialog or sheet open at the time shows as `/home/ads/ad › Dialog`.
- **Calls on this screen.** Each call is tagged with the route that was current when it started. A screen that is popped and pushed again starts with a clean list.
- **Errors.** qa_lens chains `FlutterError.onError` and `PlatformDispatcher.onError`, and always calls the previous handler, so Crashlytics, Sentry or your logger still see every error. If your app sets either handler after qa_lens started (a crash reporter set up late), qa_lens wraps the new one on the next frame.
- **Storage.** JSON and PNG files go in the app's support folder under `qa_lens/`. On the web they are kept in memory.
- **Options.** Changing an option while the app runs (from remote config, say) applies to the next capture.

## Reports

Both reports list blockers first, then the newest captures.

- **PDF:** a cover page with app, version, build mode, device, redaction state and totals, followed by a contents table with page numbers. Each capture gets a page with its screenshot, note, device, calls table, failed calls with their request and response, layout issues and errors. Bodies longer than 40 lines are shortened. Arabic is shaped in notes, bodies, routes and error messages: a line that starts with Arabic reads right to left, and a line that starts in Latin keeps its start on the left. Lines with Arabic in a body use the Arabic font rather than a monospace one. Characters that none of the bundled fonts has (emoji, CJK, most symbols) are drawn as `?`, and the report is still made. Long notes, messages and routes are cut between characters, never inside one. In the rare case an Arabic line cannot be set right to left, it is drawn left to right instead.
- **HTML:** one offline file with everything in it. Filters cover blockers, failed calls and duplicates. Any request expands to show the full URL, query, headers and bodies, with copy buttons. The page has a light and a dark theme and prints cleanly.

## Privacy

With `redact: true` (the default), values are masked as `***` **before** they are written to disk. The values masked are:
- authorization, cookie, API-key and CSRF headers
- any header, query, form, JSON or XML key made of a word such as `token`, `secret`, `password`, `otp`, `pin`, `phone`, `card`, `iban`, `session`, `jwt` or `signature`, including plurals and numbered keys (`tokens`, `password2`)
- any key that contains a long word such as `password`, `token`, `secret` or `cardnumber` anywhere, so `refreshtoken` is masked too
- the password in `user:password@host`, key/value pairs in a URL fragment (`#access_token=…`), and token-like path segments
- URLs and secrets in a call's error text, and in error and layout messages
- one-time codes: keys such as `verificationCode`, `smsCode`, `mfaCode`, `twoFactorCode` and `totp`; a bare `code` when its value looks like a one-time code (4–10 digits, or letters and digits), and always as a URL or form parameter (OAuth `?code=`)
- ID document and account numbers (`idNumber`, `civil_id`, `passportNumber`, `accountNumber`), `securityAnswer`, `seed` and `mnemonic`; plain `id`, `userId` and `accountId` are kept
- any header whose last word is `Key` (`Ocp-Apim-Subscription-Key`, `X-Functions-Key`), except `Idempotency-Key`
- URLs in header values (`Location`, `Referer`, `Link`, `Content-Location`), and JWTs anywhere in a header value or a JSON string
- the value of a name/value pair that names a secret (`{"name":"password","value":"…"}`)

Masking errs on the side of hiding: an ordinary key such as `X-Mobile-App-Version` may be masked too, and so may an app error code of 4 or more digits under a bare `code` key. Not masked: stack traces, JSON stored inside a string value, XML attributes, tokens that are not JWTs under ordinary keys, and URLs inside JSON string values.

The HTML report shows how many values were masked in each request. Reports are shared only when the tester chooses to share them.

## Known limits

- **Release builds:** Flutter reports no layout errors there. The report says that layout checks were unavailable.
- **Native HTTP clients:** cronet_http, cupertino_http and gRPC are not captured. On the web nothing is captured, because the web has no `dart:io`. The report says when network capture is unavailable.
- **Zoned overrides:** an HTTP client created inside `HttpOverrides.runZoned` uses that zone's overrides and is not captured.
- **Navigation timing:** a call fired, or an error thrown, in the same frame as a navigation is tagged to the new screen.
- **HTML report fonts:** they are not embedded, so the page uses the viewer's system fonts. The PDF embeds IBM Plex Sans, IBM Plex Sans Arabic and JetBrains Mono.
- **App size:** the bundled fonts add about 1.4 MB to the app, and the `enabled` flag cannot remove them.
- **Icons:** qa_lens's icons come from the Material icon font, so the host app needs `uses-material-design: true`. Flutter's app template sets it by default.
- **Build progress:** progress is counted per capture while screenshots are prepared. While the document is then laid out, the label stays at its last count (for example "Generating PDF… 12/12"). Back is held until the report is ready.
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
