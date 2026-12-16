# qa_lens

A bug-report button for Flutter QA builds. Testers tap it on any screen and get the screenshot, the route, the HTTP calls and the errors in one capture, then share everything as a PDF or HTML report.

<p>
  <img src="doc/images/capture-sheet.png" width="250" alt="The capture sheet: route, screenshot, HTTP calls, a layout overflow and an error, a note and the Blocker switch">
  <img src="doc/images/http-calls.png" width="250" alt="The HTTP calls of the screen, with a failed call opened to show its URL, headers and body">
  <img src="doc/images/captures-list.png" width="250" alt="The captures list with a blocker, failed calls and a possible duplicate">
</p>

## What you get

- **One tap, the whole story.** Screenshot, full route (`/login/home/ads/ad`), every HTTP call on that screen, layout overflows with `file:line`, and uncaught errors.
- **No setup in your code.** Dio, `package:http`, Chopper and Retrofit calls are captured without an interceptor.
- **Notes, blockers and mark-up.** Add a note, tick the responsible departments, flag a blocker, draw on the screenshot or black out personal data.
- **Secrets stay out.** Tokens, passwords, OTPs and card numbers are masked before anything is saved.
- **Reports to share.** A PDF summary, or one offline HTML file with every request in full.
- **English and Arabic**, right to left included.

## Reports

**PDF**: a cover with the totals and a contents list (blockers first), then one page per capture.

<p>
  <img src="doc/images/pdf-cover.png" width="380" alt="The PDF cover: app, version, platform, totals and the contents list with blockers first">
  <img src="doc/images/pdf-report.png" width="380" alt="A PDF capture page: the screenshot, note, summary, calls table and the failed call's bodies">
</p>

**HTML**: one offline file with filters and every request and response in full.

<img src="doc/images/html-report.png" width="770" alt="The HTML report: totals, filters, contents and the first capture">

## Setup

```sh
flutter pub add qa_lens
```

```dart
void main() {
  runApp(QaLens(
    enabled: flavor == 'qa', // default: debug builds only
    child: const MyApp(),
  ));
}
```

That's it. When `enabled` is false, qa_lens shows nothing and installs nothing.

## Options you may want

| Option | Default | |
|---|---|---|
| `enabled` | `kDebugMode` | Turn it on for QA builds. |
| `redact` | `true` | Mask secrets before saving. |
| `responseRules` | none | Read the real result from the body, for backends that always answer 200. |
| `reportDepartments` | UAT, QA, Backend, FrontEnd, UI/UX | The departments to offer for **Responsible** and for a report's From and To. Any other can be typed. |
| `locale` | device | English or Arabic. |
| `showButton` | `true` | Hide the button and call `QaLens.of(context).capture()` yourself. |

Backend that answers 200 and puts the result in `type`?

```dart
QaLens(
  responseRules: const [
    QaResponseRule(
      field: 'type',
      values: {1: QaOutcome.success, 2: QaOutcome.error, 3: QaOutcome.serverError},
      message: 'messages',
      // Whose fault an error is: by value, or by message or URL first.
      causes: {2: QaIssueOrigin.app},
      causeWhen: [
        QaCauseMatch(messageContains: 'No data', cause: QaIssueOrigin.backend),
      ],
    ),
  ],
  child: const MyApp(),
)
```

Each rule shows as a chip on the call, next to a cause chip: **Backend issue** for `serverError`, **Cause unknown** for an `error` no rule gives a cause to. The tester can change the cause of any failed call in the app, and the reports say they did.

Every option, how capture works, the full list of what is masked and the known limits: [doc/details.md](doc/details.md).

## Try it

`example/` is a small shop app with planted bugs (an overflow, a failing call sent twice, a button that throws). It runs offline.

```sh
cd example && flutter run
```

## Licence

MIT. The bundled fonts are under the SIL Open Font License (`assets/fonts/OFL-*.txt`).
