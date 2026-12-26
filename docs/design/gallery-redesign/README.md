# Gallery redesign — design boards

The approved design for the gallery redesign (phone grid and bottom action bar,
image viewer, gestures, tablet split view, motion). Each `.dc.html` is one
board from the design canvas; `canvas.json` holds the board layout. The boards
load `./support.js` from the canvas runtime, so they render inside the canvas,
not as standalone pages; read them as the source of drawn values.

| Board | Shows |
|---|---|
| `PhoneEmpty.dc.html` | phone, no book: empty state, bottom bar with Theme and Select EPUB |
| `Main.dc.html` | phone gallery: 3 square columns, 2 px gap, bottom bar |
| `Viewer.dc.html` | phone image viewer: black background, filmstrip, bottom bar |
| `Gestures.dc.html` | pinch zoom, zoomed edge hand-over, drag down to close |
| `Tablet.dc.html` | tablet gallery with the sidebar icon row |
| `TabletViewer.dc.html` | tablet split view: gallery left, picture right, collapse handle |
| `TabletViewerCollapsed.dc.html` | tablet split view with the gallery collapsed: full-width picture, expand handle at the left edge |
| `Motion.dc.html` | transitions and their Material 3 motion tokens |

Amendment after approval: the save button label is `Save All` (was
`Save All Images`) on Main and Tablet.

Amendment (U5): dragging the thumbnail strip changes the picture live and the
centre cell is always the current one (user ruling: drag = switch); a
one-finger start inside the system back-gesture inset is ignored so an Android
edge back swipe closes the viewer without first changing the picture.

Amendment (U6a): five tablet split-view behaviours the boards did not draw,
ruled by the user: (1) the system back key also closes the split view, like on
the phone; (2) tapping another cell while split shows that picture on the
right, one away slides a page and farther jumps (same rule as the phone strip);
(3) the "N images found" line above the gallery collapses upward with the title
row; (4) once the title row is gone the gallery top keeps the status-bar
height; (5) back during the open animation reverses from the current progress,
and taps on cells during the close animation are ignored. The drag-down close
threshold is now `120 dp or 700 dp/s` (U5 device measurement).

Amendment (U6b): the collapsed gallery, ruled by the user. The handle sits at
the left edge, vertically centred and fully visible (使用者裁定：「貼左緣、整顆露出」),
labelled `Expand gallery` (使用者裁定：「Expand gallery」), chevron turned
180°; the gallery's 1 px divider goes with it. The collapse lasts only for the
open split view: picture changes keep it collapsed, and a split opened after
Close starts expanded (使用者裁定：「重開恢復展開」). While collapsed the gallery's
ring still follows the picture, so on expanding the current cell is visible
(使用者裁定：「外框在目前這張且看得到」). On Android a tap on the handle expands,
and an edge swipe still closes the split view (使用者裁定：「點按鈕展開、滑動仍是返回」).

Amendment (U6d): portrait tablets use the phone viewer, ruled by the user.
Whenever the screen is taller than wide (使用者裁定：「畫面高大於寬」), tapping a
cell opens the full-screen phone viewer of `Viewer.dc.html`, with its
thumbnail strip and Hero flight, and no split view or collapse handle.
Rotating to portrait while the split view is open switches to the phone viewer
on the same picture (使用者裁定：「換成手機版，停在同一張」); rotating to landscape
while the phone viewer is open switches to the split view on the same picture
(使用者裁定：「換成分割檢視」). Both switches are immediate, without a transition
of their own (使用者裁定：「直接切換」).
The same holds on phones whose width crosses 600 dp when turned
(使用者裁定：「手機也停在同一張」). The app keeps one shown-picture value and each
layout draws it its own way (使用者裁定：「改成 Bootstrap 式」): wider than tall and
at least 600 dp wide → split view, otherwise the full-screen viewer layer. Until
the thumbnail flight lands (U6c) the full-screen viewer fades only. As in the
split view (U6a ruling 5), taps on gallery cells during a close animation are
ignored.

Amendment (U6e): tap the picture to hide the bars, ruled by the user after a
comparison of three drafts (current layout, bars laid over the picture, bars
hidden) on the A53 phone (使用者裁定：「維持1+3,只加上點了隱藏」). The layout stays
as drawn on Viewer and TabletViewer(Collapsed); a single tap on the picture
hides the title row, the strip, the file details and the action bar, and the
status bar and navigation bar go with them (使用者裁定：「一起藏」; an edge swipe
brings the system bars back for a moment); another tap brings everything back.
The bars fade while the picture area grows to the full screen, 200 ms
Easing.standard, reversed on show (使用者裁定：「列淡出、照片同時平滑放大」). Picture
changes keep the bars hidden; Close then reopen shows them again
(使用者裁定：「換張維持、關閉重開恢復顯示」). It applies to every viewer: the
full-screen layer and the split view's picture side, phone and tablet
(使用者裁定：「全部看圖畫面」). In the split view the gallery handle hides with
the bars (使用者裁定：「一起收起」, asked for the collapsed state's Expand gallery
button; the expanded state's Collapse gallery button follows the same rule).
Drag-down still closes while hidden (使用者裁定：「可以」). A rotation that switches
between the layer and the split view starts the new layout with the bars shown.
A tap on a zoomed picture toggles the bars too, as long as the finger does not
move; a tap that starts inside the system back-gesture inset does not toggle
(使用者裁定：「放大後也能點」).
