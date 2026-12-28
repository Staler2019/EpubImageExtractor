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

User rulings (2026-12-28):

- Boards approved (使用者裁定：「設計稿ok」). This covers the values with no earlier
  source: the panel in place of the bottom bars without moving the picture; the
  labels `Include`, `Exclude`, `Area`; the +/− icon kept on the selected
  segment; the background dimmed 40 %; the 3 px outline in the primary colour;
  the +/− point markers; and a pencil for Edit.
- One person out of several (使用者裁定：「多人點擊個人上只摳那個人」), in the picture
  viewer only (使用者裁定：「只有picture view才可以」).
- Edit hands over a temporary file the editor cannot overwrite (使用者裁定：
  「要暫存區，在那邊直接save as new file(ps. 不可以save)」, slice S3).
- Android notice corrected, home entry added (使用者裁定 2026-12-28：「都同意」). The
  first text listed device model, language and carrier; measured, the library
  sends none of them. The text now lists what was measured and what Google's
  terms name, their purpose, and the IP address.

Slices: S1 draws Include, Exclude, Area, Undo, Close and Save. The info button
comes with S2; Edit, Share and Copy come with S3.
