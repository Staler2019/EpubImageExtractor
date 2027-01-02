import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/models/install_failure.dart';

void main() {
  group('fromStatus decides whether the version is offered again', () {
    // PackageInstaller.STATUS_* (android-36 PackageInstaller.java).
    const expected = {
      1: InstallRetry.nextLaunch, // FAILURE
      2: InstallRetry.nextLaunch, // FAILURE_BLOCKED
      3: InstallRetry.nextLaunch, // FAILURE_ABORTED: declined or verifier
      4: InstallRetry.never, // FAILURE_INVALID
      5: InstallRetry.never, // FAILURE_CONFLICT: e.g. another signer
      6: InstallRetry.nextLaunch, // FAILURE_STORAGE
      7: InstallRetry.never, // FAILURE_INCOMPATIBLE
      8: InstallRetry.nextLaunch, // FAILURE_TIMEOUT
    };
    for (final entry in expected.entries) {
      test('status ${entry.key} → ${entry.value.name}', () {
        expect(InstallFailure.fromStatus(entry.key, 'x').retry, entry.value);
      });
    }

    test('an unknown status is offered again', () {
      expect(InstallFailure.fromStatus(99, 'x').retry, InstallRetry.nextLaunch);
    });

    test('no status is offered again', () {
      expect(
        InstallFailure.fromStatus(null, 'x').retry,
        InstallRetry.nextLaunch,
      );
    });
  });

  group('detail', () {
    test('keeps the reported text', () {
      expect(
        InstallFailure.fromStatus(
          5,
          'INSTALL_FAILED_UPDATE_INCOMPATIBLE',
        ).detail,
        'INSTALL_FAILED_UPDATE_INCOMPATIBLE',
      );
    });

    test('without text names the status', () {
      expect(
        InstallFailure.fromStatus(3, null).detail,
        'Install failed (status 3)',
      );
    });

    test('without text or status is still not empty', () {
      expect(InstallFailure.fromStatus(null, null).detail, 'Install failed');
    });

    test('empty text counts as no text', () {
      expect(
        InstallFailure.fromStatus(3, '').detail,
        'Install failed (status 3)',
      );
    });
  });
}
