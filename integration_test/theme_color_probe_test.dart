import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('17岁封面色', (tester) async {
    final file = File(
      '/Users/xiaof/Library/Application Support/com.example.corianderPlayer/'
      'media_cache/covers/'
      'e54d63a5ad6d79b864fb1ec79f38fa2a1508b7617645508512eebed2d65ccf1a.jpg',
    );
    expect(file.existsSync(), isTrue);
    for (final brightness in [Brightness.light, Brightness.dark]) {
      final scheme = await ColorScheme.fromImageProvider(
        provider: FileImage(file),
        brightness: brightness,
      );
      // ignore: avoid_print
      print('PROBE ${brightness.name} '
          'primary=${scheme.primary.toARGB32()} '
          'secondaryContainer=${scheme.secondaryContainer.toARGB32()} '
          'surface=${scheme.surface.toARGB32()}');
    }
  });
}
