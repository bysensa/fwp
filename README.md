# FWP · Flutter widget previews

FWP turns Flutter's `@Preview` declarations into a searchable catalog in Chrome. Focus on one widget or scroll through all its variants. Inspect the widget tree, jump to the Dart source in Monaco, and save to see the result with hot reload.

![Boarding pass in the FWP preview canvas with the catalog on the left](screenshots/preview.png)

| Flutter Inspector | Dart editor |
| --- | --- |
| ![A row highlighted in the preview with its layout and properties in Flutter Inspector](screenshots/inspector.png) | ![Dart completions in Monaco with a read-only Flutter SDK tab](screenshots/editor.png) |

## Quick start

Use **Flutter 3.47.0 or later** with Dart 3.13.0 or later, Flutter web support, and Chrome. Use `dart` and `flutter` from the same SDK installation. FWP includes Monaco, so you can run it without Node.js.

From the root of your Flutter package, add FWP as a development dependency.

```sh
flutter pub add dev:fwp
```

If you already have previews under `lib/`, you can start FWP right away. Otherwise, create `lib/greeting.dart` with this preview.

```dart
import 'package:flutter/widget_previews.dart';
import 'package:flutter/widgets.dart';

@Preview(group: 'Labels', name: 'Greeting', size: Size(220, 88))
Widget greeting() => const Text('Welcome aboard');
```

Start the preview session from the package root.

```sh
dart run fwp watch
```

FWP starts a local server on `127.0.0.1` and opens Chrome. Select **Labels → greeting.dart → Greeting**, change the text in **Code**, save, and return to **Preview**. Keep the terminal open until you're done. Press `Ctrl+C` to stop the session.

To display Material icons, set `uses-material-design: true` under `flutter` in your app's `pubspec.yaml`. If your project has no `web/` directory, Flutter may warn that the project is not configured for the web. Flutter uses a default entry page in debug mode. Wait for `FWP ready` in the terminal.

## Run the example

From the root of a [source checkout](https://github.com/bysensa/fwp), run

```sh
cd example
flutter pub get
dart run fwp watch
```

The [example](https://github.com/bysensa/fwp/blob/main/example/lib/previews.dart) has eight preview declarations that produce nine variants. Try toggling the bookmark on the boarding pass. Then select **Inputs → previews.dart → Quantity**, change the counter, and click **Reset widget**.

## Workspace controls

| Task | How to do it |
| --- | --- |
| Find a preview | Press `⌘K` on macOS or `Ctrl+K` on other platforms while the workspace has focus. Search matches the group, preview name, declaration, and file path. |
| Switch between variants | Select a row in the tree or press ↑ and ↓ while the tree has focus. |
| View one widget | Choose **Selected**. Use − and + to zoom, click the zoom value to return to 100%, or choose **Fit to view**. |
| Browse all variants | Choose **All**. Selecting a preview in the tree scrolls to its card. When the active card leaves the viewport, the card closest to the center becomes active. |
| Test widget states | The brightness and reset controls next to a preview affect only that preview. The icon next to the FWP logo changes the workspace theme. |
| Inspect a widget | Open **Inspector → Widget**, enable **Select Widget Mode**, and click an element in the preview. Click the same button again or press `Esc` while FWP has focus to exit selection mode. You can also select a node in the inspector tree. |
| Adjust the environment | In **Inspector → Preview**, enter a width or height and press `Enter`. You can also set brightness and text scale. **Reset to annotation** clears the overrides. |
| Copy a source location | Click the path in the preview status bar or the copy button in **Inspector → Preview**. |
| Resize a panel | Drag its vertical divider. In narrow windows, open the tree from the menu. The inspector temporarily hides while you pick an element. |

## Dart editor

Select a preview and switch from **Preview** to **Code** in the header. FWP opens the source file at the preview declaration. Select another preview in the tree to open its source. Select the same preview again to jump back to its declaration after navigating to another file.

Switching back to **Preview** restores the previous viewing mode and inspector visibility. Your editor tabs stay open.

In the example, select **Cards → Boarding pass**, switch to **Code**, place the cursor on `ColoredBox`, and press `F12`. The Flutter SDK source opens in a tab with a lock icon and a **Read only** label. Return to `previews.dart`, change the text on the boarding pass, and save. Switch to **Preview** to see the result after hot reload.

| Editor action | macOS | Windows / Linux |
| --- | --- | --- |
| Save the active tab | `⌘S` | `Ctrl+S` |
| Save all modified tabs | `⌘⇧S` | `Ctrl+Shift+S` |
| Show completions | `Ctrl+Space` | `Ctrl+Space` |
| Show code actions | `⌘.` | `Ctrl+.` |
| Go to definition | `⌘+Click` or `F12` | `Ctrl+Click` or `F12` |
| Format the document | `⇧⌥F` | `Shift+Alt+F` |
| Find in the current file | `⌘F` | `Ctrl+F` |

Hover over a symbol to see its documentation. Monaco provides Dart syntax highlighting. The SDK's Dart Analysis Server provides semantic highlighting, diagnostics, completions, automatic imports, and code actions through the Language Server Protocol (LSP).

### Files, drafts, and conflicts

- **Save your work before stopping `watch`.** A dot on a tab marks unsaved changes. The running `watch` process keeps open files and drafts in memory. Stopping it discards unsaved changes.
- After a Flutter hot restart, reopen **Code** to recover your tabs and drafts. The browser keeps undo history and cursor positions until the app restarts.
- If an external editor changes a file, FWP refreshes an unmodified tab automatically. If you have a draft, choose **Reload from disk** to discard it or **Overwrite…** to replace the external changes. Both actions require confirmation.
- You can edit existing `.dart` files under the current package's `lib/` directory. Dependencies, including local path packages, and the Flutter and Dart SDKs are read-only. The CLI checks file access when opening a file, applying edits, and saving.
- FWP checks every file in a multi-file code action before applying any changes. The edits appear as drafts in the affected tabs. Save all affected files to update the preview. Code actions can edit existing files but cannot create, rename, or delete files.

The first time you open **Code**, FWP starts a local editor server and a separate Dart Analysis Server shared by all tabs. The preview catalog has its own analysis process and sees only saved files. An unfinished draft in one tab can stay open while you save and preview changes in another.

## Flutter Inspector

The **Widget** tab embeds the [Flutter Inspector](https://docs.flutter.dev/tools/devtools/inspector) from the DevTools installation bundled with your Flutter SDK. The `watch` command gets the DevTools and VM Service addresses from the running Flutter process and passes them to the app in memory. DevTools starts automatically.

In **All** mode, the inspector tree follows the active card. Select a different card or scroll to change the inspection target. When you switch previews, reset a widget, or rebuild the catalog, FWP reopens the inspector to show the updated tree. Flutter's usual hot reload rules apply to local widget state.

- **Show Implementation Widgets** reveals internal widgets from Flutter and dependencies. Use **Refresh Tree** to refresh the tree manually after interacting with a preview.
- **Widget properties** shows dimensions, padding, and other properties. **Render object** and **Flex explorer** are available for applicable nodes. Try selecting a `Row` in **Cards → Boarding pass** and changing its alignment in **Flex explorer**. This leaves the source code unchanged.
- Use the **Preview** tab to configure the environment for a specific preview. Visual diagnostics in DevTools, such as **Show Guidelines**, may affect the entire FWP window.

In a narrow inspector panel, some buttons appear as icons. Drag the panel's left edge to widen it. If FWP cannot obtain the inspector address, click **Retry**. The catalog and **Preview** settings remain available.

## How previews update

FWP works with one Flutter package at a time. It supports public functions, static methods, constructors and factory constructors with no required parameters, `WidgetBuilder`, repeated annotations, and subclasses of `Preview` and `MultiPreview`. See the [Flutter Widget Previewer documentation](https://docs.flutter.dev/tools/widget-previewer).

1. The CLI starts Dart Analysis Server, waits for analysis to finish, and requests `dart/workspace/getFlutterWidgetPreviews`. It keeps declarations from the current package's `lib/` directory.
2. FWP generates an entry point and a catalog of widget factories in `.dart_tool/fwp/main.dart`. Flutter calls `transform()` on the annotations. A single declaration can produce multiple variants, so the count in the UI may differ from the declaration count in the terminal.
3. Flutter launches the web app in debug mode. Each card has its own theme, locale, and size settings. If a dimension is unspecified or infinite, FWP uses the corresponding dimension of a 360 × 200 logical pixel viewport.
4. When you save a file matching `lib/**/*.dart`, FWP rewrites the catalog only if its contents have changed. It requests hot reload even if you changed only a function body. When `pubspec.yaml` changes, the CLI runs `flutter pub get` and restarts Flutter.

FWP writes to source files only when you save from the editor. The generator uses its own entry point under `.dart_tool/fwp/` and leaves Flutter's `.widget_preview/` directory untouched. Flutter creates its usual build and cache files. Run FWP only in trusted projects because it compiles and executes their code.

## Limitations

- Widgets and their imports must work on Flutter web. FWP skips your app's `main()` initialization. Supply required dependencies through `Preview.wrapper`.
- **All** builds widgets lazily as you scroll. Cards that leave the list cache may lose their local state. FWP keeps environment settings for each variant during the session.
- After hot reload, FWP matches the selection by library URI, symbol, annotation order, and variant index. Renaming a declaration or reordering variants may change the match.
- If analysis fails, the last successful preview stays visible. Fix the error reported in the terminal and save again. If Flutter rejects hot reload, FWP may perform a hot restart that resets widget state. Changes to global initializers may require restarting the command.
- Inspector features depend on the DevTools version and Flutter web support. Opening source files from DevTools requires a connected IDE. Go to Definition in the FWP editor works independently. Before reloading, FWP sets `pause_isolates_on_start=false` for its debugging session so that reload can finish without waiting for the embedded inspector.

## Test FWP

From the FWP repository root, run

```sh
flutter pub get
dart analyze
flutter test
```

The tests cover the real Dart Analysis Server, catalog generation, file watching, navigation through 1,000 preview variants, the inspector, and the editor. The Flutter control protocol test uses a process that responds to CLI commands in place of a browser.

For a manual check in Chrome, run the example, edit text in `example/lib/previews.dart`, and save. Then add and remove a declaration annotated with `@Preview`. Check that the catalog and the active preview update.

## Build the Monaco editor bundle

FWP ships with a local [Monaco Editor](https://github.com/microsoft/monaco-editor) bundle and its license notices. Running `dart run fwp watch` requires neither Node.js nor a CDN connection.

Rebuild the bundle when you change the [editor sources](https://github.com/bysensa/fwp/tree/main/tool/editor/src), the [build script](https://github.com/bysensa/fwp/blob/main/tool/editor/build.mjs), or the editor dependencies. Use Node.js 18 or later and npm. The build tools are in the GitHub repository. Start in the repository root.

```sh
cd tool/editor
npm ci --ignore-scripts
npm run build
```

The first command in the editor directory installs the versions pinned in [package-lock.json](https://github.com/bysensa/fwp/blob/main/tool/editor/package-lock.json). The build uses esbuild to bundle the editor and its web worker. It writes the following files to [lib/src/editor/assets/](https://github.com/bysensa/fwp/tree/main/lib/src/editor/assets).

| File | Contents |
| --- | --- |
| `index.html` | The page FWP embeds in the canvas |
| `editor.js` | Monaco, the Dart language integration, and the tab and file controls |
| `editor.css` | Monaco and FWP styles, including the embedded icon font |
| `editor.worker.js` | Monaco's web worker |
| `LICENSE.txt` | Monaco's license and third-party notices |

To check the bundle, start the example from the repository root, switch to **Code**, and try completion and Go to Definition. Commit the updated assets with the corresponding source and dependency changes, including any changes to the lockfile. Leave `tool/editor/node_modules/` out of the commit.

## License

FWP is distributed under the [BSD 3-Clause License](https://opensource.org/license/bsd-3-clause). See `LICENSE` in the package root and [Monaco's license and third-party notices](https://github.com/bysensa/fwp/blob/main/lib/src/editor/assets/LICENSE.txt) in the editor bundle.
