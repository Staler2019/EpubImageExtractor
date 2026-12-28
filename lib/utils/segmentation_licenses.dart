import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Adds the licenses of the cutout's libraries to the license page, on the
/// platform that ships them.
void registerSegmentationLicenses(TargetPlatform platform) {
  if (platform != TargetPlatform.android) return;
  LicenseRegistry.addLicense(segmentationLicenses);
}

/// The licenses of tasks-vision 1.5.0, its model and what it depends on.
///
/// The two notices are the ones inside the tasks-vision and litert libraries;
/// the build leaves them out of the app.
@visibleForTesting
Stream<LicenseEntry> segmentationLicenses() async* {
  yield LicenseEntryWithLineBreaks([
    'MediaPipe MagicTouch model',
    'Flogger',
    'Guava',
  ], await _text('apache-2.0.txt'));
  yield LicenseEntryWithLineBreaks(['MediaPipe'], await _text('mediapipe.txt'));
  yield LicenseEntryWithLineBreaks([
    'MediaPipe',
  ], await _packedText('mediapipe-notice.txt.gz'));
  yield LicenseEntryWithLineBreaks(['LiteRT'], await _text('litert.txt'));
  yield LicenseEntryWithLineBreaks([
    'LiteRT',
  ], await _packedText('litert-notice.txt.gz'));
  yield LicenseEntryWithLineBreaks([
    'Protocol Buffers',
  ], await _text('protobuf.txt'));
}

const _folder = 'assets/licenses';

Future<String> _text(String name) => rootBundle.loadString('$_folder/$name');

Future<String> _packedText(String name) async {
  final data = await rootBundle.load('$_folder/$name');
  final packed = data.buffer.asUint8List(
    data.offsetInBytes,
    data.lengthInBytes,
  );
  return utf8.decode(gzip.decode(packed));
}
