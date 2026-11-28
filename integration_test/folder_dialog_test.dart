import 'dart:io';

import 'package:coriander_player/main.dart' as app;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// 「管理文件夹」对话框按钮点击验证：取消应关闭对话框。
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('文件夹管理对话框 取消 可关闭', (tester) async {
    await app.main(testMode: true);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 4)),
    );
    await tester.pump(const Duration(milliseconds: 300));

    Future<void> settle([int ms = 600]) async {
      var remain = ms;
      while (remain > 0) {
        final dt = remain > 60 ? 60 : remain;
        await tester.pump(Duration(milliseconds: dt));
        remain -= dt;
      }
    }

    await tester.tap(find.text('歌单').last, warnIfMissed: false);
    await settle(500);
    await tester.tap(find.byIcon(Icons.more_horiz).first, warnIfMissed: false);
    await settle(500);
    await tester.tap(find.text('设置').first, warnIfMissed: false);
    await settle(1000);

    expect(find.text('文件夹管理'), findsWidgets);
    await tester.tap(find.text('文件夹管理').last, warnIfMissed: false);
    await settle(600);
    expect(find.text('管理文件夹'), findsOneWidget);

    await tester.tap(find.text('取消'), warnIfMissed: false);
    await settle(600);
    expect(find.text('管理文件夹'), findsNothing);
    expect(find.text('文件夹管理'), findsWidgets);
    // 测试跑完主动退出宿主进程，避免 flutter test 在 Dock 里留下 App 实例。
    Future<void>.delayed(const Duration(seconds: 3), () => exit(0));

  });
}
