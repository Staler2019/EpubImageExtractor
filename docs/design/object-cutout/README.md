# Object cutout — design boards

The approved design for cutting an object out of a picture in the image viewer
(long press → lift → refine → send). Same format as
[gallery-redesign](../gallery-redesign/README.md): one `.dc.html` per board,
`canvas.json` for the layout, read as the source of drawn values. The people in
the sample picture are drawn placeholders, not book content.

| Board | Shows |
|---|---|
| `Main.dc.html` | phone, lifted object; works: long press, Include, Exclude, Area, Undo |
| `Analysing.dc.html` | phone, engine running: spinner at the pressed point, panel disabled |
| `Refined.dc.html` | phone, hair included and desk excluded, with the point markers |
| `NotFound.dc.html` | phone, nothing found at the pressed point |
| `Failed.dc.html` | phone, engine error |
| `Consent.dc.html` | Android, first use (slice S2) |
| `Withdraw.dc.html` | Android, About cutout and withdrawing consent (slice S2) |
| `HomeAbout.dc.html` | Android, `About cutout` at the end of the home screen's theme menu (slice S2) |
| `AboutNoConsent.dc.html` | Android, About cutout before consent was given (slice S2) |
| `TabletCutout.dc.html` | tablet and desktop split view: one-row panel |
| `Lasso.dc.html` | phone, a loop being drawn with Exclude selected (slice S2b) |
| `LassoDone.dc.html` | phone, the loop released: snapped to the edges and removed (slice S2b) |
| `Inverted.dc.html` | phone, after Invert: the background kept, the object dimmed (slice S2b) |
| `TabletLasso.dc.html` | tablet and desktop, one row with Redo and Invert (slice S2b) |

User rulings (2026-12-28):

- Boards approved (使用者裁定：「設計稿ok」). This covers the values with no earlier
  source: the panel in place of the bottom bars without moving the picture; the
  labels `Include`, `Exclude`, `Area`; the +/− icon kept on the selected
  segment; the background dimmed 40 %; the 3 px outline in the primary colour;
  the +/− point markers; and a pencil for Edit.
- One person out of several (使用者裁定：「多人點擊個人上只摳那個人」), in the picture
  viewer only (使用者裁定：「只有picture view才可以」).
- Edit, Share and Copy are dropped (使用者裁定 2027-01-01：「廢棄這個需求好了，感覺沒有
  切中我需要做這功能的點」): the pencil, Share and Copy buttons on the S1 boards are
  not built ([record](../../records/2027-01-01-cutout-no-edit-share-copy.md)).
- Android notice corrected, home entry added (使用者裁定 2026-12-28：「都同意」). The
  first text listed device model, language and carrier; measured, the library
  sends none of them. The text now lists what was measured and what Google's
  terms name, their purpose, and the IP address.

User rulings (2026-12-29), slice S2b. Where the S2b boards differ from the older
ones in the panel, the S2b boards hold:

- Include and Exclude take the lasso themselves, with no switch (使用者裁定：
  「本來include, exclude就是要加上套索，你怎麼又設計一個？」). A tap still adds a
  point; one finger draws, two move and zoom (使用者裁定：「兩指移動和縮放」).
- A rough loop snaps to the edges (使用者裁定：「圈大概，自動貼齊邊緣」).
  That holds for a mouse or a pen. A finger is too thick for it (使用者：「手指是
  粗的」), so its loop, up to 15 px off, takes what it goes round by colour. When
  that cannot be told, it shrinks (使用者裁定：「如果無法判斷，就往窄的縮」).
- A loop begun where the system takes a Back swipe draws nothing and says
  `Start the loop farther from the edge.` (approved 2026-12-30:「ok」).
- Invert swaps what is kept and what goes (使用者裁定：「直接對調勒」). Include
  still means keep, Exclude still means remove.
- Approved with the boards (使用者裁定：「ok」): Undo and Redo in the first row,
  Invert after Area, About beside Close; one row from 648 px on instead of 600;
  the loop line, 3 px in the primary colour, gone on release and leaving one +/−
  marker inside the loop; the markers flipped by Invert; no outline along the
  picture's border.
- Area always means how much is kept, so Invert shows 101 minus its value:
  proposed in chat as 「調大＝留下更多」 and accepted with the plan (使用者裁定：
  「ok 先這樣實作，等等我測測看覺得不合理再跟你說」).

Slices: S1 draws Include, Exclude, Area, Undo, Close and Save. The info button
comes with S2; the lasso, Redo and Invert with S2b. S3 (Edit, Share and Copy)
is dropped.
