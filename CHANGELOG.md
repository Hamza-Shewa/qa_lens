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
