import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path_pkg;
import 'package:path_provider/path_provider.dart';

import '../models/app_release.dart';

/// A download or redirect that the updater refuses (bad hop, status, size or
/// digest).
class UpdateException implements Exception {
  final String message;
  const UpdateException(this.message);

  @override
  String toString() => 'UpdateException: $message';
}

/// Checks GitHub for the latest release and downloads its APK.
///
/// Every request — including each redirect hop — must be https; plain http is
/// allowed only to a loopback address and only when [allowLoopbackHttp] is
/// set (debug E2E feeds).
class UpdateRepository {
  static final defaultFeedUrl = Uri.parse(
    'https://api.github.com/repos/Staler2019/EpubImageExtractor/releases/latest',
  );

  static const _maxRedirects = 5;
  static const _maxFeedBytes = 1024 * 1024;

  final Uri feedUrl;
  final bool allowLoopbackHttp;

  /// Applies to connecting, to waiting for response headers, and to every gap
  /// between body chunks.
  final Duration timeout;

  UpdateRepository({
    Uri? feedUrl,
    this.allowLoopbackHttp = false,
    this.timeout = const Duration(seconds: 20),
  }) : feedUrl = feedUrl ?? defaultFeedUrl;

  /// The latest stable release, or null when the feed is unreachable, answers
  /// with anything other than 200, or describes a release [AppRelease]
  /// rejects.
  Future<AppRelease?> fetchLatest() async {
    final client = _newClient();
    try {
      final response = await _get(client, feedUrl, {
        HttpHeaders.acceptHeader: 'application/vnd.github+json',
      });
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        return null;
      }
      final body = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(timeout)) {
        body.add(chunk);
        if (body.length > _maxFeedBytes) return null;
      }
      final json = jsonDecode(utf8.decode(body.takeBytes()));
      if (json is! Map<String, dynamic>) return null;
      return AppRelease.fromGitHubJson(json);
    } on FormatException {
      return null;
    } on UpdateException {
      return null;
    } on IOException {
      return null;
    } on TimeoutException {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Downloads [release]'s APK to `<temporary dir>/updates/update.apk`.
  ///
  /// Throws (and deletes the file) when the response is not 200, the body
  /// exceeds or falls short of [AppRelease.apkSize], or its SHA-256 differs
  /// from [AppRelease.sha256]. [onProgress] receives the fraction written.
  Future<File> downloadApk(
    AppRelease release,
    void Function(double progress) onProgress,
  ) async {
    final tempDir = await getTemporaryDirectory();
    final dir = Directory(path_pkg.join(tempDir.path, 'updates'));
    await dir.create(recursive: true);
    final file = File(path_pkg.join(dir.path, 'update.apk'));

    final client = _newClient();
    var verified = false;
    try {
      final response = await _get(client, release.apkUrl, const {});
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        throw UpdateException('Download failed: HTTP ${response.statusCode}');
      }
      if (response.contentLength > release.apkSize) {
        throw const UpdateException('Download is larger than expected');
      }

      final sink = file.openWrite();
      var received = 0;
      try {
        await for (final chunk in response.timeout(timeout)) {
          received += chunk.length;
          if (received > release.apkSize) {
            throw const UpdateException('Download is larger than expected');
          }
          sink.add(chunk);
          onProgress(received / release.apkSize);
        }
      } finally {
        await sink.close();
      }

      if (received != release.apkSize) {
        throw const UpdateException('Download is incomplete');
      }
      // Hash the bytes on disk, which are the ones the installer reads.
      final digest = await sha256.bind(file.openRead()).single;
      if (digest.toString() != release.sha256) {
        throw const UpdateException('Download digest does not match');
      }
      verified = true;
      return file;
    } finally {
      client.close(force: true);
      if (!verified && await file.exists()) await file.delete();
    }
  }

  HttpClient _newClient() => HttpClient()
    ..connectionTimeout = timeout
    ..idleTimeout = timeout;

  /// GETs [start], following redirects by hand so every hop is checked.
  Future<HttpClientResponse> _get(
    HttpClient client,
    Uri start,
    Map<String, String> headers,
  ) async {
    var uri = start;
    for (var hop = 0; hop <= _maxRedirects; hop++) {
      _checkHop(uri);
      final request = await client.getUrl(uri).timeout(timeout);
      request.followRedirects = false;
      headers.forEach(request.headers.set);
      final response = await request.close().timeout(timeout);
      if (!response.isRedirect) return response;
      final location = response.headers.value(HttpHeaders.locationHeader);
      await response.drain<void>();
      if (location == null) {
        throw const UpdateException('Redirect without a location');
      }
      uri = uri.resolve(location);
    }
    throw const UpdateException('Too many redirects');
  }

  void _checkHop(Uri uri) {
    if (uri.scheme == 'https') return;
    final address = InternetAddress.tryParse(uri.host);
    if (uri.scheme == 'http' &&
        allowLoopbackHttp &&
        address != null &&
        address.isLoopback) {
      return;
    }
    throw UpdateException('Refusing non-https url: $uri');
  }
}
