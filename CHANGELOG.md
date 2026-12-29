## 0.6.1

- Fix: in a `Router` app the route shown was the router's URL, which go_router's `context.push` (and a plain `Navigator.push`) does not change: three screens in, a capture still named the first one. The full path of screens is now shown first (`/home/ads/ad`), an open dialog or sheet included, and the URL under it in the capture's details and both reports. Captures already saved show it too. `RouteInfo.display` is now always the path; `RouteInfo.location` still holds the URL.
- Fix: the captures list and the PDF contents cut the end off a long route, which is the screen itself. They now wrap it.
- The controls of the captures list, of a capture and of its calls have semantic IDs (`qa_lens.captures.undo`, `qa_lens.call.row_0`), so that an automated test can find them in any language. IDs in a list end with the place in it, 0 for the first.
- A screen reader now reads the title of a section before what is in it, and an open call after its own row.

## 0.6.0

- **Responsible** takes more than one department: tick every one that may have to fix the issue (Backend and FrontEnd, say), or none to leave it **Unknown**. One that is not listed is typed under the checkboxes, gets a ticked box of its own, and is offered again on the next captures. The capture, the list and both reports show them all. Captures saved by 0.5.0 still load.
- **Blocker** is now above Responsible in the capture sheet, so that the checkboxes do not push it out of sight.
- **UI/UX** is one of the default `reportDepartments`, after FrontEnd, so it is also offered for a report's From and To. An app that sets its own list is not affected.
- Breaking: `Capture.responsible` is a `List<String>`, empty when unknown, as is the `responsible` that `Capture.reviewed`, `Capture.copyWith`, `QaLensController.save` and `QaLensController.update` take.

## 0.5.0

- A capture can name who is **Responsible** for it: the department that should fix it, **Unknown** until you set it, when capturing or later with the pencil. It shows on the capture, in the list, and in both reports (the contents and the capture itself). `Capture.responsible` holds it, null when unknown; captures saved before still load, as Unknown.
- Departments can be typed, not only picked. `reportDepartments` is now a list of suggestions, for Responsible and for a report's From and To, and a department typed as Responsible is offered again on the next ones. A remembered From or To department that the app no longer lists is kept instead of asked again.
- Breaking: `QaLensController.update` and `Capture.reviewed` need `responsible` (null for none), so that an edit cannot drop it unnoticed.

## 0.4.0

- **Generate report** now asks who the report is from and to first: a name and a department for each (from Ramzi in QA to Younes in Backend). Both reports show them, the PDF on its cover and the HTML in its header, and the PDF's author is the From name. The last answer is kept on the device and filled in next time; a **Try again** after a failure does not ask again.
- `reportDepartments` sets the departments on offer; the default is UAT, QA, Backend, FrontEnd.
- The report's unused Tester line is gone; From and To replace it.

## 0.3.0

- A response rule can say whose fault a failed call is: `causes` by value (`{2: QaIssueOrigin.app}`), or `causeWhen` with a `QaCauseMatch` on the message or URL (`messageContains: 'No data'` → backend), checked first. A cause from a rule outranks the guess from a 4xx or 5xx.
- The tester can change the cause of a failed call on a saved capture (**Change cause**), or hand it back to the rules. The chip says "set by tester", in the app and in both reports. `CapturedCall.testerCause` and `QaLensController.setCallCause` hold and save it.
- Breaking: a rule's `error` with no cause from the rule or the tester is now **Cause unknown** (`QaIssueOrigin.unknown`, grey), not an app issue: the same `type = 2` can be the app's fault or the backend's. A `switch` on `QaIssueOrigin` needs the new value.
- Fix: in the HTML report the cause chip took the style of the layout issue boxes (a large bordered card) because both used the `issue` class. It is now `cause`.

## 0.2.0

- `QaOutcome.serverError`: a response rule can say the backend broke (`type: 3`, say). The call counts as failed and is always flagged as a backend issue.
- Every failed call has a cause chip, in the app and in both reports: Backend issue (5xx, `serverError`), App issue (4xx, `error`) or Network issue (no response, 408).
- Response rules: every rule that finds its field now gives a verdict and its own chip, in the app and in both reports, and the most severe decides the call. Before, only the first rule with an opinion counted. `QaResponseRule.name` sets the chip's text.
- Breaking: `CapturedCall` takes `verdicts` (a list) instead of `verdict`; `verdict` is now the deciding verdict. Captures saved by 0.1.x still load.
- Fix: on Android, English typed in the capture note could not be deleted with the keyboard's backspace (Arabic could). The capture sheet now has the text editing shortcuts that an app's `MaterialApp` gives its own fields, so backspace, delete, arrows and select all work.
- Fix: a capture taken with a dialog, bottom sheet or menu open now also has the calls, layout issues and errors of the page under it. Before, a page's failed call disappeared from the capture once its error dialog showed.
- Fix: masking missed `password=...` pairs inside error messages and on later lines of a body, and XML secrets in CDATA or nested elements (`<password><![CDATA[...]]></password>`).
- Fix: tapping the bin twice lost the screenshot that Undo brings back; an Undo whose save failed could not be tried again.
- Fix: a delete, Clear all or Undo that fails (a full disk, say) now says so; a swiped card slides back instead of vanishing.
- Fix: one screenshot that cannot be read no longer stops the whole report; that capture shows the "no screenshot" placeholder.
- Fix: turning QaLens off while captures were still loading or saving no longer throws in debug builds.

## 0.1.2

- Fix: Arabic PDF reports lost the space after a word ending in ر (and other letters whose tail reaches past their box): "تقريرضمان الجودة" is now "تقرير ضمان الجودة".
- Fix: the "Possible duplicates" total on the PDF cover lost its label.
- Shorter README with screenshots of the app and both reports. The full reference moved to `doc/details.md`.

## 0.1.1

- `responseRules`: read a call's real result from its response body, for backends that answer 200 to everything. Each rule maps values to a `QaOutcome`, and the reports show what it said as a coloured chip.
- Saved captures can be edited: note, Blocker and screenshot mark-up.
- The screen's HTTP calls can be looked through from the capture sheet, before saving.
- The note is typed and shown in the direction of its first letter, so Arabic notes read right to left and the cursor stays in place while deleting.
- Each card in the captures list has a delete button, next to swipe-to-delete, and both offer Undo. A hint above the list says so.
- Fix: a save that failed half way (a full disk, say) could replace the screenshot while the note stayed old. Both files are now written in full before either replaces the saved ones.

## 0.1.0

First release.

- `QaLens` wrapper widget: one line of setup, on in debug builds by default.
- Floating capture button that can be dragged to either side. Once there are captures, a list button with their count sits under it (long-press works too).
- Each capture holds:
  - the full route, or the router URL
  - a screenshot without the qa_lens button
  - the screen's HTTP calls, with no interceptor needed
  - layout errors with `file:line`
  - uncaught errors
- Each capture can have an optional note and a Blocker switch.
- Screenshot mark-up: draw on a capture's screenshot before saving it (pen, box, arrow, and Hide to cover personal data), with undo. The marked-up image replaces the screenshot in the list and in the reports.
- Captures are saved on the device and survive restarts.
- Secrets are masked before saving (`redact`, default on).
- `QaLens.install(enabled:)` for HTTP clients created before `runApp`; it does nothing when `enabled` is false.
- Failures are shown, not just logged: a capture or save that fails says so, the capture sheet comes back with the note for a retry, and the list says when saved captures could not be read.
- Repeated identical calls are flagged as possible duplicates (`duplicateWindow`).
- Masking also covers one-time codes, JWTs under any key, headers ending in `Key`, ID and account numbers, name/value pairs that name a secret, and URLs in `Location`, `Referer` and `Link` headers. Large escaped bodies are masked in linear time.
- Errors thrown while a new screen is first built belong to that screen.
- PDF: a character no bundled font has is drawn as `?`, so no note, body or route can stop the report.
- Reports:
  - PDF summary and all-inclusive offline HTML; each can be turned on or off (`pdfReport`, `htmlReport`)
  - shared through the platform share sheet
- English and Arabic screens and reports, with right-to-left layout.
