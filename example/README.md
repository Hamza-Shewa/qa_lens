# qa_lens example: Souq Demo

A small classifieds app with planted bugs to find with qa_lens. It serves its own data from the device, so it works offline.

```
flutter run
```

1. Sign in. The fields are prefilled, and the password and token are masked in captures.
2. Open any ad. That screen has three planted bugs:
   - the price row overflows
   - the view counter call fails with a 500 and is sent twice
   - **Report ad** throws an error
3. Tap the green camera button. The capture shows the route `/login/home/ads/ad` and the bugs.
4. Tap the list button under the camera (it shows the count), then tap **Generate report**.

Run with `--dart-define=FLAVOR=prod` to see the app without qa_lens.
