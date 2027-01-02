/// Whether a version whose install failed may be offered again.
enum InstallRetry {
  /// Offered again on the next launch: the user or a system check stopped
  /// it, or the cause may pass (storage, timeout, unknown).
  nextLaunch,

  /// Never offered again: this APK can never install here. A newer version
  /// still is.
  never,
}

/// One failed install of a downloaded update, as the platform reported it.
///
/// Only built through [InstallFailure.fromStatus].
class InstallFailure {
  // PackageInstaller.STATUS_* values (android-36 PackageInstaller.java).
  static const _statusInvalid = 4;
  static const _statusConflict = 5;
  static const _statusIncompatible = 7;

  final InstallRetry retry;

  /// What went wrong, never empty.
  final String detail;

  const InstallFailure._(this.retry, this.detail);

  /// Builds a failure from a PackageInstaller [status] and its [message].
  ///
  /// INVALID, CONFLICT and INCOMPATIBLE are [InstallRetry.never]. Everything
  /// else, including ABORTED (a user decline and a verifier rejection both
  /// arrive as it), an unknown value and no status, is
  /// [InstallRetry.nextLaunch].
  factory InstallFailure.fromStatus(int? status, String? message) {
    final retry = switch (status) {
      _statusInvalid ||
      _statusConflict ||
      _statusIncompatible => InstallRetry.never,
      _ => InstallRetry.nextLaunch,
    };
    final detail = message != null && message.isNotEmpty
        ? message
        : status != null
        ? 'Install failed (status $status)'
        : 'Install failed';
    return InstallFailure._(retry, detail);
  }
}
