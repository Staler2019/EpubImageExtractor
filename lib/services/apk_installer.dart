import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../models/install_failure.dart';

const _channel = MethodChannel(
  'com.staler2019.epud_image_extractor/apk_installer',
);

/// Dart side of `ApkInstallerChannel.kt`: installs the downloaded update.
///
/// The native side only ever installs `<cacheDir>/updates/update.apk`, so
/// [install] takes no path. Off Android every call is a no-op and
/// [installedVersionName] is null, which keeps the update flow disabled.
class ApkInstaller {
  ApkInstaller({bool? isAndroid})
    : _isAndroid = isAndroid ?? Platform.isAndroid {
    if (_isAndroid) _channel.setMethodCallHandler(_onNativeCall);
  }

  final bool _isAndroid;
  final _failures = StreamController<InstallFailure>.broadcast();

  /// Installs the system rejected or the user declined, each with whether
  /// the version may be offered again.
  Stream<InstallFailure> get installFailures => _failures.stream;

  Future<String?> installedVersionName() async {
    if (!_isAndroid) return null;
    return _channel.invokeMethod<String>('installedVersionName');
  }

  /// Whether the user allowed this app to install unknown apps.
  Future<bool> canRequestInstalls() async {
    if (!_isAndroid) return false;
    return await _channel.invokeMethod<bool>('canRequestInstalls') ?? false;
  }

  /// Opens the system "install unknown apps" screen for this app.
  Future<void> openInstallPermissionSettings() async {
    if (!_isAndroid) return;
    await _channel.invokeMethod<void>('openInstallPermissionSettings');
  }

  /// Asks for POST_NOTIFICATIONS (Android 13+) so the "updated" notice shows.
  Future<void> requestNotificationPermission() async {
    if (!_isAndroid) return;
    await _channel.invokeMethod<void>('requestNotificationPermission');
  }

  /// Hands the downloaded APK to PackageInstaller. Success ends this process.
  Future<void> install() async {
    if (!_isAndroid) return;
    await _channel.invokeMethod<void>('install');
  }

  Future<void> _onNativeCall(MethodCall call) async {
    if (call.method != 'installFailed') return;
    // InstallFailurePayload.kt sends {status: Int, message: String}.
    final arguments = call.arguments;
    if (arguments is Map) {
      final status = arguments['status'];
      final message = arguments['message'];
      _failures.add(
        InstallFailure.fromStatus(
          status is int ? status : null,
          message is String ? message : null,
        ),
      );
    } else {
      _failures.add(InstallFailure.fromStatus(null, null));
    }
  }
}
