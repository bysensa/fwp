# Try FWP

This example shows how eight Flutter preview declarations produce nine variants.
You need Flutter 3.47.0 or later with web support and Chrome.

## Run the catalog

From the root of the [FWP repository](https://github.com/bysensa/fwp), run

```sh
cd example
flutter pub get
dart run fwp watch
```

FWP generates the entry point and opens Chrome. The example needs no
`lib/main.dart`. Keep the command running while you try the previews.

## Explore the widgets

- Open **Cards → previews.dart → Boarding pass** and toggle the bookmark.
  Select **Night flight** to see the same widget in a dark theme.
- Switch to **All** and select **Inputs → previews.dart → Quantity**.
  Increment the counter, then use **Reset widget** to restore its initial value.
- Open **Inspector → Widget** and select a `Row` to see how its children fit.
- Switch to **Code**, change the initial counter value in `_QuantityState`,
  and save with `⌘S` or `Ctrl+S`. Return to **Preview** and reset the widget
  to create fresh state with the new value.

The [preview source](https://github.com/bysensa/fwp/blob/main/example/lib/previews.dart)
includes a `MultiPreview` subclass, a constructor preview, a static method and
multiple annotations on a single function.

Save any remaining drafts before pressing `Ctrl+C` in the terminal.
