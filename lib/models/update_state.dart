import 'app_release.dart';

/// Where the in-app update flow is.
enum UpdateStatus {
  /// Nothing to offer (no check yet, up to date, dismissed, or check failed).
  idle,

  /// A newer release is waiting for the user's decision.
  available,

  /// The APK is downloading; see [UpdateState.progress].
  downloading,

  /// Downloaded and verified; waiting for the user's 「安裝」.
  readyToInstall,

  /// 「安裝」 chosen; waiting for extraction/saving to finish.
  waitingForIdle,

  /// Handed to the platform installer.
  installing,

  /// Download or install failed; see [UpdateState.message].
  failure,
}

/// Immutable update-flow state. Each step replaces it; it is never mutated.
class UpdateState {
  final UpdateStatus status;
  final AppRelease? release;

  /// Download progress in `[0, 1]`.
  final double progress;
  final String message;

  const UpdateState._({
    required this.status,
    this.release,
    this.progress = 0,
    this.message = '',
  });

  factory UpdateState.idle() => const UpdateState._(status: UpdateStatus.idle);

  factory UpdateState.available(AppRelease release) =>
      UpdateState._(status: UpdateStatus.available, release: release);

  factory UpdateState.downloading(AppRelease release, double progress) =>
      UpdateState._(
        status: UpdateStatus.downloading,
        release: release,
        progress: progress,
      );

  factory UpdateState.readyToInstall(AppRelease release) => UpdateState._(
    status: UpdateStatus.readyToInstall,
    release: release,
    progress: 1,
  );

  factory UpdateState.waitingForIdle(AppRelease release) => UpdateState._(
    status: UpdateStatus.waitingForIdle,
    release: release,
    progress: 1,
  );

  factory UpdateState.installing(AppRelease release) => UpdateState._(
    status: UpdateStatus.installing,
    release: release,
    progress: 1,
  );

  factory UpdateState.failure(String message) =>
      UpdateState._(status: UpdateStatus.failure, message: message);
}
