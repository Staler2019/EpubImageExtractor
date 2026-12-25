import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:epud_image_extractor/models/app_release.dart';
import 'package:epud_image_extractor/repositories/update_repository.dart';

// Reference digests computed with Python's hashlib (independent of the code
// under test).
final _bigPayload = Uint8List.fromList(List.generate(300000, (i) => i % 251));
const _bigDigest =
    '3c65ea93424a9c362fec0e3a69ea36031e8a358441479dd665cc6110eabe7b08';

/// Payloads around the SHA-256 padding boundaries (55, 56 and 64 bytes).
final _boundaryPayloads = <int, String>{
  55: '463eb28e72f82e0a96c0a4cc53690c571281131f672aa229e0d45ae59b598b59',
  56: 'da2ae4d6b36748f2a318f23e7ab1dfdf45acdc9d049bd80e59de82a60895f562',
  64: 'fdeab9acf3710362bd2658cdc9a29e8f9c757fcf9811603a8c447cd1d9151108',
};
const _abcDigest =
    'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad';

class _TempPathProvider extends PathProviderPlatform {
  _TempPathProvider(this.path);
  final String path;

  @override
  Future<String?> getTemporaryPath() async => path;
}

typedef _Handler = Future<void> Function(HttpRequest request);

/// A loopback HTTP server whose routes are set per test.
class _Server {
  _Server._(this._server) {
    _server.listen((request) async {
      requests.add(request.uri.path);
      final handler = routes[request.uri.path];
      if (handler == null) {
        request.response.statusCode = 404;
        await request.response.close();
        return;
      }
      await handler(request);
    });
  }

  static Future<_Server> start() async =>
      _Server._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer _server;
  final routes = <String, _Handler>{};
  final requests = <String>[];

  Uri url(String path) => Uri.parse('http://127.0.0.1:${_server.port}$path');

  void json(String path, Object body, {int status = 200}) {
    routes[path] = (request) async {
      request.response.statusCode = status;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(body));
      await request.response.close();
    };
  }

  void bytes(String path, List<int> data, {bool chunked = false}) {
    routes[path] = (request) async {
      if (chunked) {
        request.response.headers.chunkedTransferEncoding = true;
      } else {
        request.response.contentLength = data.length;
      }
      request.response.add(data);
      await request.response.close();
    };
  }

  void redirect(String path, String location, {int status = 302}) {
    routes[path] = (request) async {
      request.response.statusCode = status;
      request.response.headers.set(HttpHeaders.locationHeader, location);
      await request.response.close();
    };
  }

  /// Completed in [close] to release handlers that hold a connection open.
  final _held = Completer<void>();

  /// Declares [declaredLength] as Content-Length, sends [data], then holds
  /// the connection open until [close].
  void bytesThenHold(String path, List<int> data, int declaredLength) {
    routes[path] = (request) async {
      request.response.contentLength = declaredLength;
      request.response.add(data);
      await request.response.flush();
      await _held.future;
    };
  }

  Future<void> close() async {
    if (!_held.isCompleted) _held.complete();
    await _server.close(force: true);
  }
}

Map<String, dynamic> _releaseJson(String tag) => {
  'tag_name': tag,
  'draft': false,
  'prerelease': false,
  'body': 'notes for $tag',
  'assets': [
    {
      'name': 'app-release.apk',
      'size': 1234,
      'digest': 'sha256:${'a' * 64}',
      'browser_download_url': 'https://example.invalid/app-release.apk',
    },
  ],
};

AppRelease _release(Uri url, {required int size, required String sha256}) =>
    AppRelease(
      major: 1,
      minor: 2,
      patch: 0,
      tag: 'v1.2.0',
      notes: '',
      apkUrl: url,
      apkSize: size,
      sha256: sha256,
    );

void main() {
  late _Server server;
  late Directory tempDir;

  setUp(() async {
    server = await _Server.start();
    tempDir = await Directory.systemTemp.createTemp('update_repo_test');
    PathProviderPlatform.instance = _TempPathProvider(tempDir.path);
  });

  tearDown(() async {
    await server.close();
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  File apkFile() => File('${tempDir.path}/updates/update.apk');

  group('feed url', () {
    test('defaults to the GitHub latest-release endpoint', () {
      expect(
        UpdateRepository().feedUrl,
        Uri.parse(
          'https://api.github.com/repos/Staler2019/EpubImageExtractor/releases/latest',
        ),
      );
      expect(UpdateRepository().allowLoopbackHttp, isFalse);
    });
  });

  group('fetchLatest', () {
    UpdateRepository repo(String path) =>
        UpdateRepository(feedUrl: server.url(path), allowLoopbackHttp: true);

    test('200 with a valid release returns it', () async {
      server.json('/latest', _releaseJson('v1.3.0'));
      final release = await repo('/latest').fetchLatest();
      expect(release?.version, '1.3.0');
      expect(release?.notes, 'notes for v1.3.0');
    });

    test('404 returns null', () async {
      server.json('/latest', {'message': 'Not Found'}, status: 404);
      expect(await repo('/latest').fetchLatest(), isNull);
    });

    test('403 (rate limited) returns null', () async {
      server.json('/latest', _releaseJson('v1.3.0'), status: 403);
      expect(await repo('/latest').fetchLatest(), isNull);
    });

    test('a release the parser rejects returns null', () async {
      server.json('/latest', _releaseJson('v1.3.0-beta'));
      expect(await repo('/latest').fetchLatest(), isNull);
    });

    test('a non-JSON body returns null', () async {
      server.routes['/latest'] = (request) async {
        request.response.write('<html>oops</html>');
        await request.response.close();
      };
      expect(await repo('/latest').fetchLatest(), isNull);
    });

    test('a JSON body that is not an object returns null', () async {
      server.json('/latest', [1, 2, 3]);
      expect(await repo('/latest').fetchLatest(), isNull);
    });

    test('follows a redirect to an allowed url', () async {
      server.redirect('/latest', server.url('/moved').toString());
      server.json('/moved', _releaseJson('v1.4.0'));
      final release = await repo('/latest').fetchLatest();
      expect(release?.version, '1.4.0');
      expect(server.requests, ['/latest', '/moved']);
    });

    test('refuses plain http when loopback http is not allowed', () async {
      server.json('/latest', _releaseJson('v1.3.0'));
      final release = await UpdateRepository(
        feedUrl: server.url('/latest'),
      ).fetchLatest();
      expect(release, isNull);
      expect(server.requests, isEmpty);
    });

    test('a refused connection returns null', () async {
      final url = server.url('/latest');
      await server.close();
      expect(
        await UpdateRepository(
          feedUrl: url,
          allowLoopbackHttp: true,
        ).fetchLatest(),
        isNull,
      );
    });

    test('a server that never answers times out to null', () async {
      server.routes['/latest'] = (request) => Completer<void>().future;
      final release = await UpdateRepository(
        feedUrl: server.url('/latest'),
        allowLoopbackHttp: true,
        timeout: const Duration(milliseconds: 200),
      ).fetchLatest();
      expect(release, isNull);
    });
  });

  group('downloadApk', () {
    final loopbackRepo = UpdateRepository(allowLoopbackHttp: true);

    test('writes the verified file to <tmp>/updates/update.apk', () async {
      server.bytes('/app.apk', _bigPayload);
      final progress = <double>[];
      final file = await loopbackRepo.downloadApk(
        _release(
          server.url('/app.apk'),
          size: _bigPayload.length,
          sha256: _bigDigest,
        ),
        progress.add,
      );
      expect(file.path, apkFile().path);
      expect(await apkFile().readAsBytes(), _bigPayload);
      expect(progress, isNotEmpty);
      expect(progress.last, 1.0);
      for (var i = 1; i < progress.length; i++) {
        expect(progress[i], greaterThanOrEqualTo(progress[i - 1]));
      }
    });

    test('verifies digests across SHA-256 padding boundaries', () async {
      final cases = <List<int>, String>{
        utf8.encode('abc'): _abcDigest,
        for (final entry in _boundaryPayloads.entries)
          List.generate(entry.key, (i) => i): entry.value,
      };
      for (final entry in cases.entries) {
        server.bytes('/app.apk', entry.key);
        final file = await loopbackRepo.downloadApk(
          _release(
            server.url('/app.apk'),
            size: entry.key.length,
            sha256: entry.value,
          ),
          (_) {},
        );
        expect(await file.readAsBytes(), entry.key);
      }
    });

    test('digest mismatch throws and removes the file', () async {
      server.bytes('/app.apk', _bigPayload);
      await expectLater(
        loopbackRepo.downloadApk(
          _release(
            server.url('/app.apk'),
            size: _bigPayload.length,
            sha256: 'b' * 64,
          ),
          (_) {},
        ),
        throwsA(isA<UpdateException>()),
      );
      expect(await apkFile().exists(), isFalse);
    });

    test('a body larger than apkSize throws and removes the file', () async {
      server.bytes('/app.apk', _bigPayload, chunked: true);
      await expectLater(
        loopbackRepo.downloadApk(
          _release(
            server.url('/app.apk'),
            size: _bigPayload.length - 1,
            sha256: _bigDigest,
          ),
          (_) {},
        ),
        throwsA(isA<UpdateException>()),
      );
      expect(await apkFile().exists(), isFalse);
    });

    test(
      'a Content-Length larger than apkSize throws before writing',
      () async {
        server.bytes('/app.apk', _bigPayload);
        final progress = <double>[];
        await expectLater(
          loopbackRepo.downloadApk(
            _release(
              server.url('/app.apk'),
              size: _bigPayload.length - 1,
              sha256: _bigDigest,
            ),
            progress.add,
          ),
          throwsA(isA<UpdateException>()),
        );
        expect(progress, isEmpty);
        expect(await apkFile().exists(), isFalse);
      },
    );

    test('a chunked body one byte over apkSize is rejected as larger, '
        'not incomplete', () async {
      server.bytes('/app.apk', _bigPayload, chunked: true);
      await expectLater(
        loopbackRepo.downloadApk(
          _release(
            server.url('/app.apk'),
            size: _bigPayload.length - 1,
            sha256: _bigDigest,
          ),
          (_) {},
        ),
        throwsA(
          isA<UpdateException>().having(
            (e) => e.message,
            'message',
            allOf(
              contains('larger than expected'),
              isNot(contains('incomplete')),
            ),
          ),
        ),
      );
      expect(await apkFile().exists(), isFalse);
    });

    test(
      'a Content-Length over apkSize is rejected from the header alone',
      () async {
        server.bytesThenHold('/app.apk', _bigPayload, _bigPayload.length + 100);
        final progress = <double>[];
        await expectLater(
          UpdateRepository(
            allowLoopbackHttp: true,
            timeout: const Duration(milliseconds: 200),
          ).downloadApk(
            _release(
              server.url('/app.apk'),
              size: _bigPayload.length,
              sha256: _bigDigest,
            ),
            progress.add,
          ),
          throwsA(
            isA<UpdateException>().having(
              (e) => e.message,
              'message',
              contains('larger than expected'),
            ),
          ),
        );
        expect(progress, isEmpty);
        expect(await apkFile().exists(), isFalse);
      },
    );

    test(
      'a body shorter than apkSize throws even when the digest matches',
      () async {
        server.bytes('/app.apk', _bigPayload);
        await expectLater(
          loopbackRepo.downloadApk(
            _release(
              server.url('/app.apk'),
              size: _bigPayload.length + 1,
              sha256: _bigDigest,
            ),
            (_) {},
          ),
          throwsA(isA<UpdateException>()),
        );
        expect(await apkFile().exists(), isFalse);
      },
    );

    test('a non-200 response throws', () async {
      await expectLater(
        loopbackRepo.downloadApk(
          _release(server.url('/missing'), size: 3, sha256: _abcDigest),
          (_) {},
        ),
        throwsA(isA<UpdateException>()),
      );
      expect(await apkFile().exists(), isFalse);
    });

    test('overwrites a stale partial file from an earlier run', () async {
      await apkFile().create(recursive: true);
      await apkFile().writeAsBytes(List.filled(500000, 7));
      server.bytes('/app.apk', utf8.encode('abc'));
      await loopbackRepo.downloadApk(
        _release(server.url('/app.apk'), size: 3, sha256: _abcDigest),
        (_) {},
      );
      expect(await apkFile().readAsString(), 'abc');
    });

    test('follows a redirect to an allowed url', () async {
      server.redirect('/app.apk', server.url('/cdn.apk').toString());
      server.bytes('/cdn.apk', utf8.encode('abc'));
      final file = await loopbackRepo.downloadApk(
        _release(server.url('/app.apk'), size: 3, sha256: _abcDigest),
        (_) {},
      );
      expect(await file.readAsString(), 'abc');
      expect(server.requests, ['/app.apk', '/cdn.apk']);
    });

    test('refuses a redirect to non-loopback http', () async {
      server.redirect('/app.apk', 'http://192.0.2.1/app.apk');
      await expectLater(
        loopbackRepo.downloadApk(
          _release(server.url('/app.apk'), size: 3, sha256: _abcDigest),
          (_) {},
        ),
        throwsA(isA<UpdateException>()),
      );
    });

    test('refuses a redirect to another scheme', () async {
      server.redirect('/app.apk', 'ftp://127.0.0.1/app.apk');
      await expectLater(
        loopbackRepo.downloadApk(
          _release(server.url('/app.apk'), size: 3, sha256: _abcDigest),
          (_) {},
        ),
        throwsA(isA<UpdateException>()),
      );
    });

    test(
      'refuses http, even loopback, when loopback http is not allowed',
      () async {
        server.redirect('/app.apk', server.url('/cdn.apk').toString());
        await expectLater(
          UpdateRepository().downloadApk(
            _release(server.url('/app.apk'), size: 3, sha256: _abcDigest),
            (_) {},
          ),
          throwsA(isA<UpdateException>()),
        );
        expect(server.requests, isEmpty);
      },
    );

    test(
      'allows https (fails in the TLS handshake, not the hop check)',
      () async {
        server.bytes('/app.apk', utf8.encode('abc'));
        final httpsUrl = server.url('/app.apk').replace(scheme: 'https');
        await expectLater(
          UpdateRepository().downloadApk(
            _release(httpsUrl, size: 3, sha256: _abcDigest),
            (_) {},
          ),
          throwsA(allOf(isNot(isA<UpdateException>()), isA<IOException>())),
        );
      },
    );

    test('a redirect loop throws', () async {
      server.redirect('/app.apk', server.url('/app.apk').toString());
      await expectLater(
        loopbackRepo.downloadApk(
          _release(server.url('/app.apk'), size: 3, sha256: _abcDigest),
          (_) {},
        ),
        throwsA(isA<UpdateException>()),
      );
    });

    test('a stalled body times out and removes the file', () async {
      server.routes['/app.apk'] = (request) async {
        request.response.contentLength = 10;
        request.response.add([1, 2, 3]);
        await request.response.flush();
        await Completer<void>().future;
      };
      await expectLater(
        UpdateRepository(
          allowLoopbackHttp: true,
          timeout: const Duration(milliseconds: 200),
        ).downloadApk(
          _release(server.url('/app.apk'), size: 10, sha256: _abcDigest),
          (_) {},
        ),
        throwsA(isA<TimeoutException>()),
      );
      expect(await apkFile().exists(), isFalse);
    });
  });
}
