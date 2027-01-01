# The cutout panel gets no Edit, Share or Copy; slice S3 is dropped

- **Kind**: ruling
- **Code**: lib/widgets/cutout_panel.dart; docs/design/object-cutout/README.md

## Situation
摳圖原本分三段，S3 是面板上的 Edit、Share、Copy。S1 的設計稿畫了這三顆按鈕，S2b 的新面板沒有畫，程式也從沒做過。

## Task
開始做 S3 前，先決定 Edit 的暫存方式、macOS 要不要做、以及怎麼實作。

## Action
使用者逐項裁定（原文）：Edit「只放暫存區」；macOS「mac不做這功能」；Copy「兩個平台都不做 Copy」。討論 Share 的做法、說明 Android 上 Edit 與 Share 都是經由 FileProvider 把 content:// 網址交給別的 App 之後，使用者裁定：「廢棄這個需求好了，感覺沒有切中我需要做這功能的點」。

## Result
S3 不做：摳圖面板維持 Close、About、Save，沒有 Edit、Share、Copy。S1 設計稿上的這三顆按鈕不會實作。之後若要重談摳出來的圖怎麼用，從使用者最初的需求「送這個進去photo editor，或是sticker」重新問起，不要直接照這三顆按鈕做。
