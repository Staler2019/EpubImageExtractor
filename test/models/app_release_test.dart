import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/models/app_release.dart';

const _digest =
    'sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

/// The shape of GitHub's `releases/latest` response for v1.1.1 (trimmed to
/// the fields the parser reads plus a few it must ignore).
Map<String, dynamic> _release({
  Object? tag = 'v1.1.1',
  Object? draft = false,
  Object? prerelease = false,
  Object? body = '- Fixed image order\n- Faster extraction',
  List<Map<String, dynamic>>? assets,
}) {
  return {
    'url':
        'https://api.github.com/repos/Staler2019/EpubImageExtractor/releases/1',
    'html_url':
        'https://github.com/Staler2019/EpubImageExtractor/releases/tag/v1.1.1',
    'id': 1,
    'tag_name': tag,
    'target_commitish': 'main',
    'name': 'v1.1.1',
    'draft': draft,
    'prerelease': prerelease,
    'created_at': '2026-12-20T10:00:00Z',
    'published_at': '2026-12-20T10:05:00Z',
    'body': body,
    'assets':
        assets ??
        [
          {
            'name': 'app-release.apk.sha256',
            'size': 80,
            'digest': _digest,
            'browser_download_url': 'https://example.invalid/sum',
          },
          _apkAsset(),
        ],
  };
}

Map<String, dynamic> _apkAsset({
  Object? name = 'app-release.apk',
  Object? size = 21000000,
  Object? digest = _digest,
  Object? url =
      'https://github.com/Staler2019/EpubImageExtractor/releases/download/v1.1.1/app-release.apk',
}) {
  return {
    'name': name,
    'content_type': 'application/vnd.android.package-archive',
    'state': 'uploaded',
    'size': size,
    'digest': digest,
    'download_count': 3,
    'browser_download_url': url,
  };
}

void main() {
  group('AppRelease.fromGitHubJson', () {
    test('accepts the real v1.1.1 shape', () {
      final release = AppRelease.fromGitHubJson(_release());

      expect(release.major, 1);
      expect(release.minor, 1);
      expect(release.patch, 1);
      expect(release.version, '1.1.1');
      expect(release.tag, 'v1.1.1');
      expect(release.notes, '- Fixed image order\n- Faster extraction');
      expect(
        release.apkUrl,
        Uri.parse(
          'https://github.com/Staler2019/EpubImageExtractor/releases/download/v1.1.1/app-release.apk',
        ),
      );
      expect(release.apkSize, 21000000);
      expect(
        release.sha256,
        '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
      );
    });

    test('parses multi-digit version parts', () {
      final release = AppRelease.fromGitHubJson(_release(tag: 'v12.34.56'));
      expect([release.major, release.minor, release.patch], [12, 34, 56]);
    });

    test('lower-cases an upper-case digest', () {
      final release = AppRelease.fromGitHubJson(
        _release(assets: [_apkAsset(digest: 'sha256:${'AB' * 32}')]),
      );
      expect(release.sha256, 'ab' * 32);
    });

    test('null body becomes empty notes', () {
      final release = AppRelease.fromGitHubJson(_release(body: null));
      expect(release.notes, '');
    });

    test('rejects a prerelease', () {
      expect(
        () => AppRelease.fromGitHubJson(_release(prerelease: true)),
        throwsFormatException,
      );
    });

    test('rejects a draft', () {
      expect(
        () => AppRelease.fromGitHubJson(_release(draft: true)),
        throwsFormatException,
      );
    });

    test('rejects missing draft/prerelease flags', () {
      expect(
        () => AppRelease.fromGitHubJson(_release(draft: null)),
        throwsFormatException,
      );
      expect(
        () => AppRelease.fromGitHubJson(_release(prerelease: null)),
        throwsFormatException,
      );
    });

    for (final tag in [
      '1.1.1',
      'v1.1',
      'v1.1.1-beta',
      'v1.1.1.1',
      ' v1.1.1',
      'v1.a.1',
      'release-v1.1.1',
      null,
      7,
    ]) {
      test('rejects bad tag $tag', () {
        expect(
          () => AppRelease.fromGitHubJson(_release(tag: tag)),
          throwsFormatException,
        );
      });
    }

    test('rejects when no app-release.apk asset exists', () {
      expect(
        () => AppRelease.fromGitHubJson(
          _release(assets: [_apkAsset(name: 'app-debug.apk')]),
        ),
        throwsFormatException,
      );
      expect(
        () => AppRelease.fromGitHubJson(_release(assets: [])),
        throwsFormatException,
      );
    });

    test('rejects a missing assets list', () {
      final json = _release()..remove('assets');
      expect(() => AppRelease.fromGitHubJson(json), throwsFormatException);
    });

    test('rejects a null digest', () {
      expect(
        () => AppRelease.fromGitHubJson(
          _release(assets: [_apkAsset(digest: null)]),
        ),
        throwsFormatException,
      );
    });

    test('rejects a short digest', () {
      expect(
        () => AppRelease.fromGitHubJson(
          _release(assets: [_apkAsset(digest: 'sha256:${'a' * 63}')]),
        ),
        throwsFormatException,
      );
    });

    test('rejects a long digest', () {
      expect(
        () => AppRelease.fromGitHubJson(
          _release(assets: [_apkAsset(digest: 'sha256:${'a' * 65}')]),
        ),
        throwsFormatException,
      );
    });

    test('rejects a digest with another algorithm or non-hex', () {
      expect(
        () => AppRelease.fromGitHubJson(
          _release(assets: [_apkAsset(digest: 'sha512:${'a' * 64}')]),
        ),
        throwsFormatException,
      );
      expect(
        () => AppRelease.fromGitHubJson(
          _release(assets: [_apkAsset(digest: 'sha256:${'g' * 64}')]),
        ),
        throwsFormatException,
      );
    });

    test('rejects size 0, negative, or non-integer', () {
      for (final size in [0, -1, 1.5, '100', null]) {
        expect(
          () => AppRelease.fromGitHubJson(
            _release(assets: [_apkAsset(size: size)]),
          ),
          throwsFormatException,
          reason: 'size $size',
        );
      }
    });

    test('rejects a missing download url', () {
      expect(
        () =>
            AppRelease.fromGitHubJson(_release(assets: [_apkAsset(url: null)])),
        throwsFormatException,
      );
    });
  });

  group('AppRelease.isNewerThan', () {
    AppRelease rel(String tag) => AppRelease.fromGitHubJson(_release(tag: tag));

    test('1.10.0 is newer than 1.9.0 (numeric, not lexical)', () {
      expect(rel('v1.10.0').isNewerThan('1.9.0'), isTrue);
    });

    test('equal version is not newer', () {
      expect(rel('v1.2.3').isNewerThan('1.2.3'), isFalse);
    });

    test('older version is not newer', () {
      expect(rel('v1.9.0').isNewerThan('1.10.0'), isFalse);
      expect(rel('v1.2.3').isNewerThan('1.2.4'), isFalse);
      expect(rel('v1.2.3').isNewerThan('2.0.0'), isFalse);
    });

    test('compares major, then minor, then patch', () {
      expect(rel('v2.0.0').isNewerThan('1.99.99'), isTrue);
      expect(rel('v1.3.0').isNewerThan('1.2.99'), isTrue);
      expect(rel('v1.2.4').isNewerThan('1.2.3'), isTrue);
    });

    test('unparseable installed version is never older', () {
      expect(rel('v9.9.9').isNewerThan('unknown'), isFalse);
      expect(rel('v9.9.9').isNewerThan(''), isFalse);
    });
  });
}
