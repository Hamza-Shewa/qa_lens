# qa_lens in detail

The [README](../README.md) covers setup. This page is the reference: every option, how capture works, what is masked and the known limits.

## Using it

- **Capture.** Tap the floating button. The sheet shows the route, screenshot, calls, layout issues and errors. Tap the **HTTP calls** row to look through the calls before saving. Add a note, tick every department that may be **Responsible** for fixing it (none ticked is Unknown), and switch **Blocker** on if needed (off by default).
- **Note direction.** A note follows its first letter: Arabic reads right to left, English left to right, whatever the language of the screen.
- **Departments.** The ones on offer are the app's own (`reportDepartments`), then those typed as Responsible on the saved captures. Responsible has a checkbox for each, and a field under them to add another; a report's From and To take one each, typed or picked with the arrow.
- **Mark-up.** Tap **Mark up** under the screenshot.
  - Tools: pen, boxes, arrows, and **Hide**, which covers personal data with a solid black box. The pixels under it are not kept (a blur could be reversed).
  - Four colours (red by default), Undo and Clear.
  - **Done** replaces the screenshot everywhere. **Cancel** or back keeps the original, and asks first if you drew on it.
- **Captures list.** Captures are saved on the device and survive restarts.
  - Open it from the count button under the camera, or long-press the camera. Drag the button to either side of the screen.
  - Edit: open a capture and tap the pencil to change the note, Responsible, the Blocker switch or draw more. Marks already saved cannot be undone.
  - Delete: swipe the card or tap its bin, then **Undo** if you change your mind.
  - **Generate report** first asks who the report is from and to: a name and a department for each, all four needed (from Ramzi in QA to Younes in Backend). The last answer is kept on the device and filled in next time; Clear all keeps it. Then it builds a PDF or HTML report and opens the share sheet. A **Try again** after a failure does not ask again.

## Options

| Option | Default | What it does |
|---|---|---|
| `enabled` | `kDebugMode` | Turns qa_lens on. Use a flavor or `--dart-define` for QA builds. When false it shows and installs nothing. Switching it at run time keeps your app's state. |
| `redact` | `true` | Masks secrets before a capture is saved. If off, reports say **Secrets visible**. |
| `pdfReport` | `true` | Offer the PDF report. |
| `htmlReport` | `true` | Offer the HTML report. At least one of the two must be on (asserted). |
| `duplicateWindow` | 1 s | Identical calls this close together are flagged **possible duplicate**. Compared on method, URL and whole body before masking. |
| `maxBodyBytes` | 64 KB | How much of each body is kept. |
| `captureImageRequests` | `false` | List image downloads with the other calls; otherwise they are only counted. Images never push other calls out of a full log. |
| `projectPackages` | from the app | Your package names, to tell your widgets from dependencies' when locating a layout error. Rarely needed. |
| `showButton` | `true` | Hide the button and trigger captures yourself. |
| `responseRules` | none | Read a call's real result from its body (below). |
| `reportDepartments` | UAT, QA, Backend, FrontEnd, UI/UX | The departments to suggest, in this order, for Responsible and for a report's From and To. Any other can be typed. Must not be empty. |
| `locale` | device | English or Arabic, with full right-to-left layout. |

Changing an option while the app runs (from remote config, say) applies to the next capture.

### Your own trigger

```dart
QaLens.of(context).capture();       // same as tapping the button
QaLens.of(context).openCaptures();  // the list
```

### Clients created before `runApp`

Dio creates its `HttpClient` lazily, so it is always captured. A package:http `Client()` built in `main()` before `runApp` is not. Make this the first line of `main`, with the same `enabled` as `QaLens`:

```dart
QaLens.install(enabled: flavor == 'qa');
```

With `enabled: false` it does nothing, so production builds don't wrap their clients.

### Response rules

For backends that answer 200 and put the result in the body:

```dart
QaLens(
  responseRules: const [
    QaResponseRule(
      name: 'Backend',
      field: 'type',
      values: {1: QaOutcome.success, 2: QaOutcome.error, 3: QaOutcome.serverError},
      otherwise: QaOutcome.error,
      message: 'messages',
      causes: {2: QaIssueOrigin.app},
      causeWhen: [
        QaCauseMatch(messageContains: 'لايوجد بيانات', cause: QaIssueOrigin.backend),
        QaCauseMatch(urlContains: '/CustomerInfo/', cause: QaIssueOrigin.backend),
      ],
    ),
  ],
  child: const MyApp(),
)
```

- Outcomes, least to most severe: `success`, `info` (blue), `warning` (amber), `error` and `serverError` (red). `error` and `serverError` count as failed everywhere, with the field's value and the server's message.
- Every rule that finds its field adds a chip to the call, in the app and in both reports: its `name`, or else the field and value (`type = 3`), and what it means (`Backend · Server error`). Several rules on one call each get a chip; the most severe decides the call's colour and whether it failed.
- Each failed call also gets a cause chip, decided in this order:
  1. the cause the tester picked: open the call on a saved capture and tap **Change cause**. The chip then says "set by tester", in the app and in both reports, and **Let the rules decide** hands it back;
  2. **Network issue** when no response came, or a 408;
  3. the cause the deciding rule gives: the first `causeWhen` that matches, else its `causes` entry for the value. A `QaCauseMatch` checks text in the rule's `message` (any item of a list, read before masking), in the full URL, or both, ignoring case;
  4. **Backend issue** for a 5xx, **App issue** for a 4xx;
  5. **Backend issue** for `serverError`, and **Cause unknown** (grey) for `error`, as the same value can be either side's fault.
- A rule's cause only counts when the rule says the call failed.
- `field` and `message` are dotted JSON paths: `meta.status`, `errors.0.code`.
- No field, or a body that isn't JSON, falls back to the status code.
- A rule never clears an HTTP 4xx, 5xx or network error.
- A body cut short by `maxBodyBytes` can't be read.
- Same shape as `http_rules` in `tidy_log.yaml`, but qa_lens doesn't read that file.
- Rules read the body before masking, so a rule on a masked field still works while its value shows as `***`.

## How it works

- **HTTP.** An `HttpOverrides` wraps every `dart:io` `HttpClient`, so Dio, package:http, Chopper, Retrofit and `NetworkImage` are captured with no interceptor. Your own `HttpOverrides` (a self-signed QA certificate, say) keeps working: qa_lens creates clients through it, and wraps it again if you set it later. Each request is recorded once.
- **Route.** Every route on the navigator stack, nested navigators included, by `settings.name` or the screen's widget type. `Router` apps (go_router, auto_route, beamer) also get the router's URL on a second line, with secrets in the query masked; it can name a lower screen, because go_router's `context.push` does not change it. An open dialog or sheet shows as `/home/ads/ad › Dialog`.
- **Calls per screen.** Each call is tagged with the route current when it started. A screen popped and pushed again starts clean.
- **Errors.** qa_lens chains `FlutterError.onError` and `PlatformDispatcher.onError` and always calls the previous handler, so Crashlytics, Sentry or your logger still see everything. A handler set later is wrapped on the next frame.
- **Storage.** JSON and PNG files in the app's support folder under `qa_lens/`. In memory on the web.

## Reports

Both list blockers first, then the newest captures.

- **PDF.** A cover with app, version, build mode, device, From and To, redaction state, totals and a contents table. The PDF's author is the From name. Then a page per capture: screenshot, note, responsible departments, device, calls, failed calls with request and response, layout issues and errors.
  - Bodies over 40 lines are shortened.
  - Arabic is shaped and set right to left when a line starts with Arabic, and uses the Arabic font in bodies.
  - Characters no bundled font has (emoji, CJK, most symbols) show as `?`.
- **HTML.** One offline file, with From and To in its header. Filters for blockers, failed calls and duplicates. Every request expands to its full URL, query, headers and bodies, with copy buttons. Light and dark themes, prints cleanly. Shows how many values were masked per request.

Reports leave the device only when the tester shares them.

## Privacy

With `redact: true`, these are replaced by `***` **before** anything is written to disk:

- authorization, cookie, API-key and CSRF headers, and any header ending in `Key` except `Idempotency-Key`
- keys named like `token`, `secret`, `password`, `otp`, `pin`, `phone`, `card`, `iban`, `session`, `jwt`, `signature` (plurals and numbered too), in headers, queries, forms, JSON and XML
- keys containing a long word such as `password`, `token`, `secret` or `cardnumber` (`refreshtoken`)
- one-time codes (`verificationCode`, `smsCode`, `mfaCode`, `totp`; a bare `code` that looks like one, and always `?code=`)
- ID and account numbers (`idNumber`, `civil_id`, `passportNumber`, `accountNumber`), `securityAnswer`, `seed`, `mnemonic`. Plain `id`, `userId` and `accountId` are kept.
- the password in `user:password@host`, secrets in URL fragments, token-like path segments
- URLs in header values (`Location`, `Referer`, `Link`), JWTs in headers and JSON strings
- the value of a name/value pair that names a secret (`{"name":"password","value":"…"}`)
- URLs and secrets in error and layout messages

Masking errs on the side of hiding, so an ordinary key such as `X-Mobile-App-Version` may be masked too. Not masked: stack traces, JSON inside a string value, XML attributes, non-JWT tokens under ordinary keys, URLs inside JSON strings.

## Known limits

- **Release builds** report no layout errors; the report says so.
- **Not captured:** cronet_http, cupertino_http, gRPC, and anything on the web (no `dart:io`). Clients created inside `HttpOverrides.runZoned` aren't captured either.
- **Navigation timing:** a call or error in the same frame as a navigation is tagged to the new screen.
- **Fonts:** the HTML report uses system fonts. The PDF embeds IBM Plex Sans, IBM Plex Sans Arabic and JetBrains Mono, which add about 1.4 MB to the app even when disabled.
- **Icons** need `uses-material-design: true` (set by Flutter's app template).
- **Build progress** stays on its last count while the document is laid out. Back is held until it's ready.
- **Predictive back** closes the open qa_lens sheet or page, not your app, without the preview animation.
