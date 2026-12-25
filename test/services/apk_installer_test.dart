import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/services/apk_installer.dart';

const _channel = MethodChannel(
  'com.staler2019.epud_image_extractor/apk_installer',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<MethodCall> calls;
  late Map<String, Object?> replies;

  setUp(() {
    calls = [];
    replies = {};
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      return replies[call.method];
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(_channel, null);
  });

  /// Simulates the native side calling into Dart.
  Future<void> nativeCalls(String method, Object? arguments) async {
    await messenger.handlePlatformMessage(
      _channel.name,
      _channel.codec.encodeMethodCall(MethodCall(method, arguments)),
      (_) {},
    );
  }

  group('on Android', () {
    late ApkInstaller installer;
    setUp(() => installer = ApkInstaller(isAndroid: true));

    test('installedVersionName sends installedVersionName', () async {
      replies['installedVersionName'] = '1.1.1';
      expect(await installer.installedVersionName(), '1.1.1');
      expect(calls.single.method, 'installedVersionName');
    });

    test('canRequestInstalls sends canRequestInstalls', () async {
      replies['canRequestInstalls'] = true;
      expect(await installer.canRequestInstalls(), isTrue);
      replies['canRequestInstalls'] = false;
      expect(await installer.canRequestInstalls(), isFalse);
      expect(calls.map((c) => c.method), [
        'canRequestInstalls',
        'canRequestInstalls',
      ]);
    });

    test('canRequestInstalls treats a null reply as false', () async {
      expect(await installer.canRequestInstalls(), isFalse);
    });

    test('openInstallPermissionSettings sends its method', () async {
      await installer.openInstallPermissionSettings();
      expect(calls.single.method, 'openInstallPermissionSettings');
    });

    test('requestNotificationPermission sends its method', () async {
      await installer.requestNotificationPermission();
      expect(calls.single.method, 'requestNotificationPermission');
    });

    test('install sends install with no arguments', () async {
      await installer.install();
      expect(calls.single.method, 'install');
      expect(calls.single.arguments, isNull);
    });

    test('an installFailed call appears on installFailures', () async {
      final failures = <String>[];
      final sub = installer.installFailures.listen(failures.add);
      addTearDown(sub.cancel);

      await nativeCalls('installFailed', 'INSTALL_FAILED_UPDATE_INCOMPATIBLE');
      await Future<void>.delayed(Duration.zero);

      expect(failures, ['INSTALL_FAILED_UPDATE_INCOMPATIBLE']);
    });

    test('an installFailed call without a message still appears', () async {
      final failures = <String>[];
      final sub = installer.installFailures.listen(failures.add);
      addTearDown(sub.cancel);

      await nativeCalls('installFailed', null);
      await Future<void>.delayed(Duration.zero);

      expect(failures, hasLength(1));
      expect(failures.single, isNotEmpty);
    });

    test('other native calls do not appear on installFailures', () async {
      final failures = <String>[];
      final sub = installer.installFailures.listen(failures.add);
      addTearDown(sub.cancel);

      await nativeCalls('somethingElse', 'x');
      await Future<void>.delayed(Duration.zero);

      expect(failures, isEmpty);
    });
  });

  group('off Android', () {
    late ApkInstaller installer;
    setUp(() => installer = ApkInstaller(isAndroid: false));

    test('version is null and nothing reaches the channel', () async {
      replies['installedVersionName'] = '1.1.1';
      replies['canRequestInstalls'] = true;

      expect(await installer.installedVersionName(), isNull);
      expect(await installer.canRequestInstalls(), isFalse);
      await installer.openInstallPermissionSettings();
      await installer.requestNotificationPermission();
      await installer.install();

      expect(calls, isEmpty);
    });
  });
}
