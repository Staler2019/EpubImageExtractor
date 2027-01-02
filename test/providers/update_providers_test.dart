import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:epud_image_extractor/models/app_release.dart';
import 'package:epud_image_extractor/models/book_model.dart';
import 'package:epud_image_extractor/models/extraction_result.dart';
import 'package:epud_image_extractor/models/install_failure.dart';
import 'package:epud_image_extractor/models/update_state.dart';
import 'package:epud_image_extractor/providers/epub_providers.dart';
import 'package:epud_image_extractor/providers/update_providers.dart';
import 'package:epud_image_extractor/repositories/update_repository.dart';
import 'package:epud_image_extractor/services/apk_installer.dart';

AppRelease _release(String version) {
  final parts = version.split('.').map(int.parse).toList();
  return AppRelease(
    major: parts[0],
    minor: parts[1],
    patch: parts[2],
    tag: 'v$version',
    notes: 'notes $version',
    apkUrl: Uri.parse('https://example.invalid/app-release.apk'),
    apkSize: 10,
    sha256: 'a' * 64,
  );
}

class _FakeRepository implements UpdateRepository {
  AppRelease? latest;
  Object? downloadError;
  int fetches = 0;
  final downloaded = <AppRelease>[];

  @override
  Uri get feedUrl => Uri.parse('https://example.invalid/feed');
  @override
  bool get allowLoopbackHttp => false;
  @override
  Duration get timeout => const Duration(seconds: 1);

  @override
  Future<AppRelease?> fetchLatest() async {
    fetches++;
    return latest;
  }

  @override
  Future<File> downloadApk(
    AppRelease release,
    void Function(double progress) onProgress,
  ) async {
    downloaded.add(release);
    final error = downloadError;
    if (error != null) throw error;
    onProgress(0.5);
    onProgress(1.0);
    return File('/unused/update.apk');
  }
}

class _FakeInstaller implements ApkInstaller {
  String? version = '1.1.1';
  bool canInstall = true;
  Object? installError;
  final calls = <String>[];
  final _failures = StreamController<InstallFailure>.broadcast();

  void emitFailure(int? status, String? message) =>
      _failures.add(InstallFailure.fromStatus(status, message));

  @override
  Stream<InstallFailure> get installFailures => _failures.stream;

  @override
  Future<String?> installedVersionName() async {
    calls.add('installedVersionName');
    return version;
  }

  @override
  Future<bool> canRequestInstalls() async {
    calls.add('canRequestInstalls');
    return canInstall;
  }

  @override
  Future<void> openInstallPermissionSettings() async {
    calls.add('openInstallPermissionSettings');
  }

  @override
  Future<void> requestNotificationPermission() async {
    calls.add('requestNotificationPermission');
  }

  @override
  Future<void> install() async {
    calls.add('install');
    final error = installError;
    if (error != null) throw error;
  }
}

class _FakeEpubNotifier extends EpubNotifier {
  @override
  EpubState build() => const EpubState();

  void set(EpubState value) => state = value;
}

final _book = BookModel(title: 't', author: 'a', filePath: '/b.epub');

void main() {
  late _FakeRepository repository;
  late _FakeInstaller installer;
  late ProviderContainer container;
  late List<UpdateState> states;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    repository = _FakeRepository();
    installer = _FakeInstaller();
    container = ProviderContainer(
      overrides: [
        updateRepositoryProvider.overrideWithValue(repository),
        apkInstallerProvider.overrideWithValue(installer),
        epubProvider.overrideWith(_FakeEpubNotifier.new),
      ],
    );
    states = [];
    container.listen<UpdateState>(
      updateProvider,
      (_, next) => states.add(next),
      fireImmediately: true,
    );
  });

  tearDown(() => container.dispose());

  UpdateNotifier notifier() => container.read(updateProvider.notifier);
  UpdateState state() => container.read(updateProvider);
  _FakeEpubNotifier epub() =>
      container.read(epubProvider.notifier) as _FakeEpubNotifier;

  Future<void> makeAvailable([String version = '1.2.0']) async {
    repository.latest = _release(version);
    await notifier().checkForUpdate();
    expect(state().status, UpdateStatus.available);
  }

  test('starts idle', () {
    expect(state().status, UpdateStatus.idle);
    expect(state().release, isNull);
  });

  group('checkForUpdate', () {
    test('a newer release becomes .available', () async {
      repository.latest = _release('1.2.0');
      await notifier().checkForUpdate();
      expect(state().status, UpdateStatus.available);
      expect(state().release?.version, '1.2.0');
    });

    test('the same version stays .idle', () async {
      repository.latest = _release('1.1.1');
      await notifier().checkForUpdate();
      expect(state().status, UpdateStatus.idle);
    });

    test('an older version stays .idle', () async {
      repository.latest = _release('1.1.0');
      await notifier().checkForUpdate();
      expect(state().status, UpdateStatus.idle);
    });

    test('no release (null) stays .idle', () async {
      repository.latest = null;
      await notifier().checkForUpdate();
      expect(state().status, UpdateStatus.idle);
      expect(repository.fetches, 1);
    });

    test('without an installed version it does not even fetch', () async {
      installer.version = null;
      repository.latest = _release('9.0.0');
      await notifier().checkForUpdate();
      expect(state().status, UpdateStatus.idle);
      expect(repository.fetches, 0);
    });

    test('the stored failed version is skipped', () async {
      SharedPreferences.setMockInitialValues({'update.failedVersion': '1.2.0'});
      repository.latest = _release('1.2.0');
      await notifier().checkForUpdate();
      expect(state().status, UpdateStatus.idle);
    });

    test('a release newer than the failed version is offered', () async {
      SharedPreferences.setMockInitialValues({'update.failedVersion': '1.2.0'});
      repository.latest = _release('1.2.1');
      await notifier().checkForUpdate();
      expect(state().status, UpdateStatus.available);
      expect(state().release?.version, '1.2.1');
    });
  });

  group('accept', () {
    test(
      'requests notifications, checks permission, downloads, then waits',
      () async {
        await makeAvailable();
        installer.calls.clear();
        states.clear();

        await notifier().accept();

        expect(installer.calls, [
          'requestNotificationPermission',
          'canRequestInstalls',
        ]);
        expect(repository.downloaded.single.version, '1.2.0');
        expect(state().status, UpdateStatus.readyToInstall);
        expect(state().release?.version, '1.2.0');
        expect(states.map((s) => (s.status, s.progress)), [
          (UpdateStatus.downloading, 0.0),
          (UpdateStatus.downloading, 0.5),
          (UpdateStatus.downloading, 1.0),
          (UpdateStatus.readyToInstall, 1.0),
        ]);
      },
    );

    test('is ignored unless the state is .available', () async {
      await notifier().accept();
      expect(installer.calls, isEmpty);
      expect(repository.downloaded, isEmpty);
      expect(state().status, UpdateStatus.idle);
    });

    test('a second accept while downloading is ignored', () async {
      await makeAvailable();
      final first = notifier().accept();
      final second = notifier().accept();
      await Future.wait([first, second]);
      expect(repository.downloaded, hasLength(1));
      expect(installer.calls, isNot(contains('install')));
      expect(state().status, UpdateStatus.readyToInstall);
    });

    test(
      'missing install permission opens settings, back to .available',
      () async {
        await makeAvailable();
        installer.canInstall = false;
        installer.calls.clear();
        states.clear();

        await notifier().accept();

        expect(installer.calls, [
          'requestNotificationPermission',
          'canRequestInstalls',
          'openInstallPermissionSettings',
        ]);
        expect(repository.downloaded, isEmpty);
        // A fresh .available is emitted so the prompt shows again.
        expect(states, hasLength(1));
        expect(states.single.status, UpdateStatus.available);
        expect(states.single.release?.version, '1.2.0');
      },
    );

    test(
      'a download error becomes .failure and nothing is installed',
      () async {
        await makeAvailable();
        repository.downloadError = const UpdateException('digest mismatch');

        await notifier().accept();

        expect(state().status, UpdateStatus.failure);
        expect(state().message, contains('digest mismatch'));
        expect(installer.calls, isNot(contains('install')));
      },
    );

    test(
      'while extraction runs it waits, then installs when it ends',
      () async {
        await makeAvailable();
        epub().set(
          EpubState(
            selectedBook: _book,
            filePath: '/b.epub',
            extraction: ExtractionResult.inProgress(),
          ),
        );

        await notifier().accept();
        final done = notifier().install();
        await pumpEventQueue();

        expect(state().status, UpdateStatus.waitingForIdle);
        expect(state().release?.version, '1.2.0');
        expect(installer.calls, isNot(contains('install')));

        epub().set(
          EpubState(
            selectedBook: _book,
            filePath: '/b.epub',
            extraction: ExtractionResult.success(images: const []),
          ),
        );
        await done;

        expect(installer.calls.last, 'install');
        expect(state().status, UpdateStatus.installing);
      },
    );

    test('while saving it waits, then installs when saving ends', () async {
      await makeAvailable();
      epub().set(const EpubState(isSaving: true));

      await notifier().accept();
      final done = notifier().install();
      await pumpEventQueue();

      expect(state().status, UpdateStatus.waitingForIdle);
      expect(installer.calls, isNot(contains('install')));

      // Still busy: another change that keeps saving does not release it.
      epub().set(const EpubState(isSaving: true, filePath: '/x.epub'));
      await pumpEventQueue();
      expect(installer.calls, isNot(contains('install')));

      epub().set(const EpubState());
      await done;

      expect(installer.calls.last, 'install');
    });

    test('when idle already it never enters .waitingForIdle', () async {
      await makeAvailable();
      await notifier().accept();
      await notifier().install();
      expect(installer.calls.last, 'install');
      expect(
        states.map((s) => s.status),
        isNot(contains(UpdateStatus.waitingForIdle)),
      );
    });

    test(
      'an install PlatformException is offered again on the next launch',
      () async {
        await makeAvailable();
        installer.installError = PlatformException(
          code: 'INSTALL_FAILED',
          message: 'session broke',
        );

        await notifier().accept();
        await notifier().install();

        expect(state().status, UpdateStatus.failure);
        expect(state().message, '安裝沒有完成，下次開啟 App 會再詢問');
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('update.failedVersion'), isNull);
      },
    );
  });

  group('install', () {
    test('hands the downloaded APK to the installer', () async {
      await makeAvailable();
      await notifier().accept();
      installer.calls.clear();

      await notifier().install();

      expect(installer.calls, ['install']);
      expect(state().status, UpdateStatus.installing);
      expect(state().release?.version, '1.2.0');
    });

    test('is ignored unless the state is .readyToInstall', () async {
      await makeAvailable();
      await notifier().install();
      expect(installer.calls, isNot(contains('install')));
      expect(state().status, UpdateStatus.available);
    });

    test('a second install while the first runs is dropped', () async {
      await makeAvailable();
      await notifier().accept();
      epub().set(const EpubState(isSaving: true));

      final first = notifier().install();
      final second = notifier().install();
      await pumpEventQueue();
      epub().set(const EpubState());
      await Future.wait([first, second]);

      expect(installer.calls.where((c) => c == 'install'), hasLength(1));
    });

    test('「稍後」 at .readyToInstall stores nothing and asks again', () async {
      await makeAvailable();
      await notifier().accept();

      notifier().dismiss();
      expect(state().status, UpdateStatus.idle);
      expect(installer.calls, isNot(contains('install')));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('update.failedVersion'), isNull);

      await notifier().checkForUpdate();
      expect(state().status, UpdateStatus.available);
      expect(state().release?.version, '1.2.0');
    });
  });

  group('install failures from the platform', () {
    test('CONFLICT becomes .failure and stores the version', () async {
      await makeAvailable();
      await notifier().accept();
      await notifier().install();

      installer.emitFailure(5, 'INSTALL_FAILED_UPDATE_INCOMPATIBLE');
      await pumpEventQueue();

      expect(state().status, UpdateStatus.failure);
      expect(state().message, '安裝更新失敗：INSTALL_FAILED_UPDATE_INCOMPATIBLE');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('update.failedVersion'), '1.2.0');
    });

    test('a stored version is skipped on the next check', () async {
      await makeAvailable();
      await notifier().accept();
      await notifier().install();
      installer.emitFailure(7, 'incompatible');
      await pumpEventQueue();

      await notifier().checkForUpdate();
      expect(state().status, isNot(UpdateStatus.available));
    });

    test('ABORTED becomes .failure and stores nothing', () async {
      await makeAvailable();
      await notifier().accept();
      await notifier().install();

      installer.emitFailure(3, 'Install not allowed');
      await pumpEventQueue();

      expect(state().status, UpdateStatus.failure);
      expect(state().message, '安裝沒有完成，下次開啟 App 會再詢問');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('update.failedVersion'), isNull);
    });

    test('after ABORTED the same version is offered again', () async {
      await makeAvailable();
      await notifier().accept();
      await notifier().install();
      installer.emitFailure(3, 'Install not allowed');
      await pumpEventQueue();

      await notifier().checkForUpdate();
      expect(state().status, UpdateStatus.available);
      expect(state().release?.version, '1.2.0');
    });
  });

  test('dismiss returns to .idle', () async {
    await makeAvailable();
    notifier().dismiss();
    expect(state().status, UpdateStatus.idle);
    expect(state().release, isNull);
    expect(installer.calls, isNot(contains('install')));
  });

  group('default providers', () {
    test('the repository targets GitHub without loopback http', () {
      final plain = ProviderContainer();
      addTearDown(plain.dispose);
      final repo = plain.read(updateRepositoryProvider);
      expect(repo.feedUrl, UpdateRepository.defaultFeedUrl);
      expect(repo.allowLoopbackHttp, isFalse);
      expect(plain.read(apkInstallerProvider), isA<ApkInstaller>());
    });
  });

  group('feedOverrides', () {
    test('an empty url gives no overrides', () {
      expect(feedOverrides('', releaseMode: false), isEmpty);
    });

    test('release mode gives no overrides even with a url', () {
      expect(
        feedOverrides('http://127.0.0.1:8765/latest.json', releaseMode: true),
        isEmpty,
      );
    });

    test('debug with a url overrides the repository feed', () {
      final overrides = feedOverrides(
        'http://127.0.0.1:8765/latest.json',
        releaseMode: false,
      );
      expect(overrides, hasLength(1));

      final scoped = ProviderContainer(overrides: overrides);
      addTearDown(scoped.dispose);
      final repo = scoped.read(updateRepositoryProvider);
      expect(repo.feedUrl, Uri.parse('http://127.0.0.1:8765/latest.json'));
      expect(repo.allowLoopbackHttp, isTrue);
    });
  });
}
