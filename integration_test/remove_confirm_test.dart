import 'dart:io';

import 'package:coriander_player/app_paths.dart' as app_paths;
import 'package:coriander_player/component/audio_tile.dart';
import 'package:coriander_player/main.dart' as app;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('移除确认取消', (tester) async {
    await app.main(testMode: true);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 3)),
    );
    await tester.pump(const Duration(milliseconds: 300));

    Future<void> hold(String stage, int seconds) async {
      // ignore: avoid_print
      print('STAGE $stage');
      final end = DateTime.now().add(Duration(seconds: seconds));
      while (DateTime.now().isBefore(end)) {
        await tester.pump(const Duration(milliseconds: 60));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
      }
    }

    final ctx = tester.element(find.byType(Scaffold).first);
    GoRouter.of(ctx).go(app_paths.AUDIOS_PAGE);
    await hold('REMOVE_LIB', 6);

    final tile = find.text('17岁').first;
    await tester.tapAt(tester.getCenter(tile), buttons: kSecondaryMouseButton);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('移除').first);
    await tester.pump(const Duration(milliseconds: 400));
    await hold('REMOVE_CONFIRM', 5);
    await tester.tap(find.text('取消').last);
    await hold('REMOVE_CANCEL_DONE', 3);

    // ignore: avoid_print
    print('✓ 移除确认取消完成');
    Future<void>.delayed(const Duration(seconds: 2), () => exit(0));
  });
}
