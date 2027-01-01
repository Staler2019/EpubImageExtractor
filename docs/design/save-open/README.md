# Save and open — design boards

The approved design for the message after a save: it names what was saved and
offers `Open`, instead of saying where it went. Same format as
[object-cutout](../object-cutout/README.md): one `.dc.html` per board,
`canvas.json` for the layout, read as the source of drawn values. Colours are
the app's `ColorScheme.fromSeed(Colors.blue)` SnackBar colours (inverseSurface,
onInverseSurface, inversePrimary), measured on Flutter 3.47.7; the action's
padding follows the SDK's `SnackBar` layout.

| Board | Shows |
|---|---|
| `Main.dc.html` | phone viewer (dark) after Save: the saved file's name and `Open`, 3 s |
| `SaveAll.dc.html` | phone home (light) after Save All: `<n> images · <folder>` and `Open`, 5 s |
| `OpenFailed.dc.html` | `Failed to open image: <reason>`, red, 4 s |
| `PermissionDenied.dc.html` | Android 7–9, storage permission refused: `Failed to save image: permission denied` |
| `Skipped.dc.html` | Save All with pictures that could not be written: `Failed to save <k> images: <reason>`, after the success message |

The cutout's Save shows the same message with `<picture>-cutout.png`
(`-cutout-2.png` on a second save). No `Open` for a name without a picture
extension, or on Windows.
