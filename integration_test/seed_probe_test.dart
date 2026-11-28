import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('seed scheme', (tester) async {
    for (final b in [Brightness.light, Brightness.dark]) {
      final s = ColorScheme.fromSeed(
        seedColor: const Color(0xFF745086),
        brightness: b,
      );
      // ignore: avoid_print
      print('SEED ${b.name} primary=${s.primary.toARGB32()} '
          'secondaryContainer=${s.secondaryContainer.toARGB32()} '
          'surface=${s.surface.toARGB32()}');
    }
  });
}
