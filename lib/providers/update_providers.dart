import 'dart:async';

import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/app_release.dart';
import '../models/extraction_result.dart';
import '../models/install_failure.dart';
import '../models/update_state.dart';
import '../repositories/update_repository.dart';
import '../services/apk_installer.dart';
import 'epub_providers.dart';

/// shared_preferences key holding the last version whose install can never
/// succeed ([InstallRetry.never]). That version is not offered again; a newer
/// one is. A cancelled or blocked install stores nothing.
const failedVersionKey = 'update.failedVersion';

final updateRepositoryProvider = Provider<UpdateRepository>((ref) {
  return UpdateRepository();
});

final apkInstallerProvider = Provider<ApkInstaller>((ref) {
  return ApkInstaller();
});

/// Points the updater at a debug feed (E2E tests) — never in release builds.
///
/// Returns no overrides when [feedUrl] is empty or [releaseMode] is true.
List<Override> feedOverrides(String feedUrl, {required bool releaseMode}) {
  if (feedUrl.isEmpty || releaseMode) return const [];
  return [
    updateRepositoryProvider.overrideWithValue(
      UpdateRepository(feedUrl: Uri.parse(feedUrl), allowLoopbackHttp: true),
    ),
  ];
}

/// Runs the in-app update flow: check → prompt → download → install.
class UpdateNotifier extends Notifier<UpdateState> {
  bool _accepting = false;

  @override
  UpdateState build() {
    final subscription = ref
        .watch(apkInstallerProvider)
        .installFailures
        .listen(_onInstallFailed);
    ref.onDispose(subscription.cancel);
    return UpdateState.idle();
  }

  /// Offers the latest release when it is newer than the installed version
  /// and is not a version that already failed to install.
  Future<void> checkForUpdate() async {
    final installed = await ref
        .read(apkInstallerProvider)
        .installedVersionName();
    if (installed == null) return;

    final release = await ref.read(updateRepositoryProvider).fetchLatest();
    if (release == null || !release.isNewerThan(installed)) return;

    final prefs = await SharedPreferences.getInstance();
    final failed = prefs.getString(failedVersionKey);
    if (failed != null && !release.isNewerThan(failed)) return;

    state = UpdateState.available(release);
  }

  /// The user chose 「更新」.
  Future<void> accept() async {
    final release = state.release;
    if (state.status != UpdateStatus.available || release == null) return;
    if (_accepting) return;
    _accepting = true;
    try {
      await _accept(release);
    } finally {
      _accepting = false;
    }
  }

  /// The user chose 「安裝」 on the 「下載完成」 dialog.
  ///
  /// A second call is ignored: [_install] leaves `.readyToInstall` before its
  /// first await.
  Future<void> install() async {
    final release = state.release;
    if (state.status != UpdateStatus.readyToInstall || release == null) return;
    await _install(release);
  }

  /// 「稍後」 on either dialog, or 「知道了」: no prompt again during this
  /// launch. Stores nothing, so the next launch asks again.
  void dismiss() {
    state = UpdateState.idle();
  }

  Future<void> _accept(AppRelease release) async {
    final installer = ref.read(apkInstallerProvider);
    await installer.requestNotificationPermission();
    if (!await installer.canRequestInstalls()) {
      await installer.openInstallPermissionSettings();
      state = UpdateState.available(release);
      return;
    }

    state = UpdateState.downloading(release, 0);
    try {
      await ref
          .read(updateRepositoryProvider)
          .downloadApk(
            release,
            (progress) => state = UpdateState.downloading(release, progress),
          );
    } on Exception catch (e) {
      state = UpdateState.failure('下載更新失敗：$e');
      return;
    }

    // Installing waits for the user's tap, so a system or Play Protect dialog
    // opens right after that tap instead of during some other gesture.
    state = UpdateState.readyToInstall(release);
  }

  Future<void> _install(AppRelease release) async {
    final installer = ref.read(apkInstallerProvider);
    await _waitForIdle(release);

    state = UpdateState.installing(release);
    try {
      await installer.install();
    } on PlatformException catch (e) {
      await _onInstallFailed(
        InstallFailure.fromStatus(null, e.message ?? e.code),
      );
    }
  }

  static bool _isBusy(EpubState epub) =>
      epub.extraction?.status == ExtractionStatus.inProgress || epub.isSaving;

  /// Holds the install back while an extraction or a save is running.
  Future<void> _waitForIdle(AppRelease release) async {
    if (!_isBusy(ref.read(epubProvider))) return;
    state = UpdateState.waitingForIdle(release);
    final idle = Completer<void>();
    final subscription = ref.listen<EpubState>(epubProvider, (_, next) {
      if (!_isBusy(next) && !idle.isCompleted) idle.complete();
    });
    try {
      await idle.future;
    } finally {
      subscription.close();
    }
  }

  Future<void> _onInstallFailed(InstallFailure failure) async {
    if (failure.retry == InstallRetry.nextLaunch) {
      state = UpdateState.failure('安裝沒有完成，下次開啟 App 會再詢問');
      return;
    }
    final release = state.release;
    if (release != null) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(failedVersionKey, release.version);
    }
    state = UpdateState.failure('安裝更新失敗：${failure.detail}');
  }
}

final updateProvider = NotifierProvider<UpdateNotifier, UpdateState>(
  UpdateNotifier.new,
);
