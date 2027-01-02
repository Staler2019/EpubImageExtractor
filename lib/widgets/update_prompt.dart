import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../models/app_release.dart';
import '../models/update_state.dart';
import '../providers/update_providers.dart';

/// Shows the update flow over [child]: the 「有新版本」, 「下載完成」 and
/// 「更新失敗」 dialogs, which only their buttons close, and a download banner.
class UpdatePrompt extends HookConsumerWidget {
  const UpdatePrompt({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<UpdateState>(updateProvider, (previous, next) {
      final release = next.release;
      if (next.status == UpdateStatus.available && release != null) {
        _showDialog(context, ref, release);
      } else if (next.status == UpdateStatus.readyToInstall &&
          release != null) {
        _showReadyDialog(context, ref, release);
      } else if (next.status == UpdateStatus.failure) {
        _showFailureDialog(context, ref, next.message);
      }
    });

    final update = ref.watch(updateProvider);
    final release = update.release;
    return Stack(
      children: [
        child,
        if (update.status == UpdateStatus.downloading && release != null)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _DownloadBanner(release: release, progress: update.progress),
          ),
      ],
    );
  }

  Future<void> _showDialog(
    BuildContext context,
    WidgetRef ref,
    AppRelease release,
  ) async {
    // Only the buttons close it: a stray tap or back must not count as 「稍後」.
    final accepted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: Text('有新版本 v${release.version}'),
          content: SingleChildScrollView(child: Text(release.notes)),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('稍後'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('更新'),
            ),
          ],
        ),
      ),
    );
    final notifier = ref.read(updateProvider.notifier);
    if (accepted == true) {
      await notifier.accept();
    } else {
      notifier.dismiss();
    }
  }

  Future<void> _showReadyDialog(
    BuildContext context,
    WidgetRef ref,
    AppRelease release,
  ) async {
    final install = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: Text('v${release.version} 下載完成'),
          content: const Text('按「安裝」後，系統可能會跳出確認畫面。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('稍後'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('安裝'),
            ),
          ],
        ),
      ),
    );
    final notifier = ref.read(updateProvider.notifier);
    if (install == true) {
      await notifier.install();
    } else {
      notifier.dismiss();
    }
  }

  /// Dialogs are routes above HomeScreen, so this also covers the viewer.
  Future<void> _showFailureDialog(
    BuildContext context,
    WidgetRef ref,
    String message,
  ) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: const Text('更新失敗'),
          content: SingleChildScrollView(child: Text(message)),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('知道了'),
            ),
          ],
        ),
      ),
    );
    ref.read(updateProvider.notifier).dismiss();
  }
}

class _DownloadBanner extends StatelessWidget {
  const _DownloadBanner({required this.release, required this.progress});

  final AppRelease release;
  final double progress;

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 4,
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('正在下載 v${release.version}…'),
              const SizedBox(height: 8),
              LinearProgressIndicator(value: progress),
            ],
          ),
        ),
      ),
    );
  }
}
