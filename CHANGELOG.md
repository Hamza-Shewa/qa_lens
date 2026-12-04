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
- Captures are saved on the device and survive restarts.
- Secrets are masked before saving (`redact`, default on).
- Repeated identical calls are flagged as possible duplicates (`duplicateWindow`).
- Reports:
  - PDF summary and all-inclusive offline HTML; each can be turned on or off (`pdfReport`, `htmlReport`)
  - shared through the platform share sheet
- English and Arabic screens and reports, with right-to-left layout.
