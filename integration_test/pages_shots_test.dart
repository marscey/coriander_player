import 'dart:io';

import 'package:coriander_player/main.dart' as app;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_symbols_icons/symbols.dart';

/// 逐页停留，供外部 screencapture 抓图：搜索分类、搜索结果、连接页、连接目录。
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('逐页截图', (tester) async {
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

    Future<void> tapAny(List<Finder> finders, {bool warn = false}) async {
      for (final f in finders) {
        if (f.evaluate().isNotEmpty) {
          await tester.tap(f.first, warnIfMissed: warn);
          return;
        }
      }
      // ignore: avoid_print
      print('MISS tap');
    }

    await hold('HOME', 4);

    // 搜索页（右下圆形搜索按钮）
    await tapAny([
      find.byIcon(Symbols.search),
      find.byIcon(Icons.search),
    ]);
    await hold('SEARCH', 6);

    // 搜索分类：歌曲
    await tapAny([find.text('歌曲')]);
    await hold('SEARCH_RESULT', 6);

    // 返回搜索页
    await tester.binding.handlePopRoute();
    await hold('SEARCH_BACK', 3);

    // 连接 tab
    await tapAny([find.text('连接')]);
    await hold('CONNECT', 6);

    // 冲浪猫目录
    await tapAny([find.text('冲浪猫')]);
    await hold('CONNECT_TREE', 7);

    // ignore: avoid_print
    print('✓ 逐页截图完成');
    Future<void>.delayed(const Duration(seconds: 3), () => exit(0));
  });
}
