import 'dart:io';

import 'package:coriander_player/app_paths.dart' as app_paths;
import 'package:coriander_player/main.dart' as app;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';

/// 补页截图：连接页、搜索浏览页、文件夹管理页。外部按 STAGE 抓帧。
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('补页截图', (tester) async {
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

    Future<void> go(String path) async {
      final ctx = tester.element(find.byType(Scaffold).first);
      GoRouter.of(ctx).go(path);
    }

    await hold('HOME', 6);

    await go(app_paths.CLOUD_CONNECTIONS_PAGE);
    await hold('CONNECTIONS', 6);

    await tester.tap(find.text('冲浪猫').first, warnIfMissed: false);
    await hold('CLOUD_BROWSER', 8);

    await go(app_paths.SEARCH_PAGE);
    await hold('SEARCH_BROWSE', 6);

    await go(app_paths.SETTINGS_PAGE);
    await hold('SETTINGS', 6);

    await go(app_paths.FOLDERS_PAGE);
    await hold('FOLDERS', 8);

    // ignore: avoid_print
    print('✓ 补页完成');
    Future<void>.delayed(const Duration(seconds: 3), () => exit(0));
  });
}
