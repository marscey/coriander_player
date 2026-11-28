import 'dart:io';

import 'package:coriander_player/app_paths.dart' as app_paths;
import 'package:coriander_player/component/audio_tile.dart';
import 'package:coriander_player/main.dart' as app;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('刮削弹窗关闭堆栈', (tester) async {
    await app.main(testMode: true);
    FlutterError.onError = (details) {
      // ignore: avoid_print
      print('FLUTEX ${details.exceptionAsString()}');
      // ignore: avoid_print
      print(details.stack.toString());
    };
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 3)),
    );
    await tester.pump(const Duration(milliseconds: 300));

    Future<void> wait(int seconds) async {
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
    await wait(4);

    final tile = find.byType(AudioTile).at(1);
    await tester.tapAt(tester.getCenter(tile), buttons: kSecondaryMouseButton);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('刮削元数据'));
    await tester.pump(const Duration(milliseconds: 300));
    await wait(4);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await wait(3);

    // ignore: avoid_print
    print('✓ 刮削关闭结束');
    Future<void>.delayed(const Duration(seconds: 2), () => exit(0));
  });
}
