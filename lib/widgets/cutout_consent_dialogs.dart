import 'dart:async';

import 'package:flutter/material.dart';

import '../models/segmentation_consent.dart';
import '../services/segmentation_engine.dart';

/// Shows a message to the user, in red when [isError].
typedef Say = void Function(String message, {required bool isError});

const _privacyPage =
    'https://developers.google.com/edge/mediapipe/solutions/privacy';

/// Asks before the first cutout. Pops true when the user agrees.
///
/// Its text is the notice the user agrees to: a change needs a new
/// `NOTICE_VERSION` in `SegmentationStore.kt`.
class CutoutConsentDialog extends StatelessWidget {
  const CutoutConsentDialog({
    super.key,
    required this.engine,
    required this.say,
  });

  final SegmentationEngine engine;
  final Say say;

  @override
  Widget build(BuildContext context) => _NoticeDialog(
    title: '使用摳圖？',
    engine: engine,
    say: say,
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(false),
        child: const Text('不使用'),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(true),
        child: const Text('同意並摳圖'),
      ),
    ],
  );
}

/// Shows what the cutout sends, and lets the user take the consent back.
///
/// [onWithdraw] runs as soon as they do, before the engine has ended.
Future<void> showCutoutAbout(
  BuildContext context, {
  required SegmentationEngine engine,
  required Say say,
  VoidCallback? onWithdraw,
}) async {
  final consent = await engine.consent();
  if (!context.mounted) return;
  final withdraw = await showDialog<bool>(
    context: context,
    builder: (_) => _AboutDialog(
      engine: engine,
      say: say,
      isGiven: consent == SegmentationConsent.given,
    ),
  );
  if (withdraw != true) return;
  onWithdraw?.call();
  final result = await engine.withdrawConsent();
  if (!result.saved) {
    say('撤回沒有存下，重開 App 後同意會恢復。請再試一次。', isError: true);
  }
  if (!result.ended) {
    say('同意已撤回，但摳圖元件還在執行。請到系統設定強制停止這個 App。', isError: true);
  }
}

class _AboutDialog extends StatelessWidget {
  const _AboutDialog({
    required this.engine,
    required this.say,
    required this.isGiven,
  });

  final SegmentationEngine engine;
  final Say say;
  final bool isGiven;

  @override
  Widget build(BuildContext context) => _NoticeDialog(
    title: '關於摳圖',
    engine: engine,
    say: say,
    showsLicenses: true,
    closing: isGiven
        ? '撤回後立刻停止摳圖，還沒送出的統計不會再送。已送出的無法收回。下次長按時再問一次。'
        : '你還沒有同意使用摳圖。在圖片檢視器長按圖片時會詢問。',
    actions: [
      if (isGiven)
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('撤回同意'),
        ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(false),
        child: const Text('關閉'),
      ),
    ],
  );
}

/// What both dialogs share: the text, the links and the look.
class _NoticeDialog extends StatelessWidget {
  const _NoticeDialog({
    required this.title,
    required this.engine,
    required this.say,
    required this.actions,
    this.showsLicenses = false,
    this.closing,
  });

  final String title;
  final SegmentationEngine engine;
  final Say say;
  final List<Widget> actions;
  final bool showsLicenses;

  /// The paragraph after the links.
  final String? closing;

  Future<void> _openPrivacyPage() async {
    if (!await engine.openPrivacyPage()) {
      say('無法開啟瀏覽器：$_privacyPage', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final closing = this.closing;
    return AlertDialog(
      scrollable: true,
      constraints: const BoxConstraints(minWidth: 280, maxWidth: 560),
      title: Text(title),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('摳圖全程在裝置上完成，圖片不會上傳。'),
          const SizedBox(height: 12),
          const Text(
            '摳圖用的 Google MediaPipe 元件會把使用統計傳給 Google，包括 App 識別碼與版本、'
            '元件版本、作業系統與版本、執行的功能與次數、媒體類型、效能、使用時間和錯誤代碼。'
            'Google 用來衡量效能與用量、除錯、改進和偵測濫用。元件也可能連到 Google 取得更新。'
            '連線時 Google 會看到你的 IP 位址。',
          ),
          // The links' own padding makes up the 12 between paragraphs.
          const SizedBox(height: 6),
          _Link('Google 的隱私說明', onTap: () => unawaited(_openPrivacyPage())),
          if (showsLicenses)
            _Link('開放原始碼授權', onTap: () => showLicensePage(context: context)),
          if (closing != null) ...[const SizedBox(height: 6), Text(closing)],
        ],
      ),
      actions: actions,
    );
  }
}

class _Link extends StatelessWidget {
  const _Link(this.text, {required this.onTap});

  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return Semantics(
      link: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text(
            text,
            style: TextStyle(
              color: color,
              decoration: TextDecoration.underline,
              decorationColor: color,
            ),
          ),
        ),
      ),
    );
  }
}
