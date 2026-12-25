/// A published GitHub release that carries an installable Android APK.
///
/// Only built through [AppRelease.fromGitHubJson], which rejects anything that
/// is not a stable `vX.Y.Z` release with a sized, digest-bearing
/// `app-release.apk` asset.
class AppRelease {
  /// The asset name CI uploads for the Android build.
  static const apkAssetName = 'app-release.apk';

  static final _tagPattern = RegExp(r'^v(\d+)\.(\d+)\.(\d+)$');
  static final _versionPattern = RegExp(r'^(\d+)\.(\d+)\.(\d+)$');
  static final _digestPattern = RegExp(r'^sha256:([0-9a-fA-F]{64})$');

  final int major;
  final int minor;
  final int patch;

  /// The git tag, e.g. `v1.2.0`.
  final String tag;

  /// Release notes (the release body), shown to the user as plain text.
  final String notes;

  final Uri apkUrl;

  /// Exact APK size in bytes, as reported by GitHub.
  final int apkSize;

  /// Lower-case hex SHA-256 of the APK, as reported by GitHub.
  final String sha256;

  const AppRelease({
    required this.major,
    required this.minor,
    required this.patch,
    required this.tag,
    required this.notes,
    required this.apkUrl,
    required this.apkSize,
    required this.sha256,
  });

  /// `X.Y.Z` without the leading `v`.
  String get version => '$major.$minor.$patch';

  /// Parses one entry of the GitHub releases API.
  ///
  /// Throws [FormatException] unless the release is a non-draft,
  /// non-prerelease `vX.Y.Z` tag with an `app-release.apk` asset whose `size`
  /// is a positive integer and whose `digest` is `sha256:<64 hex>`.
  factory AppRelease.fromGitHubJson(Map<String, dynamic> json) {
    final tag = json['tag_name'];
    final tagMatch = tag is String ? _tagPattern.firstMatch(tag) : null;
    if (tag is! String || tagMatch == null) {
      throw FormatException('Unsupported release tag', tag);
    }
    if (json['draft'] != false || json['prerelease'] != false) {
      throw const FormatException('Not a published stable release');
    }

    final assets = json['assets'];
    if (assets is! List) {
      throw const FormatException('Release has no assets');
    }
    final apk = assets.whereType<Map>().where(
      (asset) => asset['name'] == apkAssetName,
    );
    if (apk.isEmpty) {
      throw const FormatException('Release has no $apkAssetName asset');
    }
    final asset = apk.first;

    final size = asset['size'];
    if (size is! int || size <= 0) {
      throw FormatException('Invalid APK size', size);
    }
    final digest = asset['digest'];
    final digestMatch = digest is String
        ? _digestPattern.firstMatch(digest)
        : null;
    if (digestMatch == null) {
      throw FormatException('Invalid APK digest', digest);
    }
    final url = asset['browser_download_url'];
    if (url is! String) {
      throw const FormatException('APK asset has no download url');
    }

    final body = json['body'];
    return AppRelease(
      major: int.parse(tagMatch.group(1)!),
      minor: int.parse(tagMatch.group(2)!),
      patch: int.parse(tagMatch.group(3)!),
      tag: tag,
      notes: body is String ? body : '',
      apkUrl: Uri.parse(url),
      apkSize: size,
      sha256: digestMatch.group(1)!.toLowerCase(),
    );
  }

  /// Whether this release is strictly newer than [versionName] (`X.Y.Z`),
  /// comparing each part numerically. An unparseable [versionName] is never
  /// considered older.
  bool isNewerThan(String versionName) {
    final match = _versionPattern.firstMatch(versionName);
    if (match == null) return false;
    final other = [
      int.parse(match.group(1)!),
      int.parse(match.group(2)!),
      int.parse(match.group(3)!),
    ];
    final mine = [major, minor, patch];
    for (var i = 0; i < 3; i++) {
      if (mine[i] != other[i]) return mine[i] > other[i];
    }
    return false;
  }
}
