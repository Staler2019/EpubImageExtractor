import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/utils/segmentation_licenses.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String textOf(LicenseEntry entry) =>
      entry.paragraphs.map((p) => p.text).join('\n');

  Future<Map<String, String>> collect(Stream<LicenseEntry> entries) async {
    final texts = <String, String>{};
    await for (final entry in entries) {
      for (final package in entry.packages) {
        texts[package] = '${texts[package] ?? ''}${textOf(entry)}\n';
      }
    }
    return texts;
  }

  test('(a) every part of the cutout comes with its full license', () async {
    final texts = await collect(segmentationLicenses());
    expect(texts.keys.toSet(), {
      'MediaPipe',
      'MediaPipe MagicTouch model',
      'LiteRT',
      'Flogger',
      'Guava',
      'Protocol Buffers',
    });
    for (final package in texts.keys.where((p) => p != 'Protocol Buffers')) {
      // First its own license, and only then the notices of others.
      expect(texts[package]?.trimLeft(), startsWith('Apache License'));
      expect(texts[package], contains('END OF TERMS AND CONDITIONS'));
    }
    expect(
      texts['Protocol Buffers'],
      allOf(
        contains('Copyright 2008 Google Inc.'),
        contains('Neither the name of Google Inc.'),
      ),
    );
  });

  test('(b) the notices of what the libraries contain are there', () async {
    final texts = await collect(segmentationLicenses());
    expect(texts['MediaPipe'], contains('MediaPipe Tasks Privacy Notice'));
    expect(texts['MediaPipe'], contains('Lucent Technologies'));
    expect(texts['LiteRT'], contains('Abseil:'));
    expect(texts['LiteRT'], contains('BVLC/caffe'));
  });

  test('(c) only Android registers them', () async {
    addTearDown(LicenseRegistry.reset);
    for (final platform in TargetPlatform.values) {
      LicenseRegistry.reset();
      registerSegmentationLicenses(platform);
      final texts = await collect(LicenseRegistry.licenses);
      expect(
        texts.containsKey('MediaPipe'),
        platform == TargetPlatform.android,
        reason: '$platform',
      );
    }
  });
}
