import 'dart:io';

import 'package:coriander_player/main.dart' as app;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:coriander_player/page/glass_audio_detail_page.dart';
import 'package:integration_test/integration_test.dart';

/// 只验证：正在播放 → 右上「…」→ 详细信息 → 返回。
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('详细信息跳转与返回', (tester) async {
    await app.main(testMode: true);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 4)),
    );
    await tester.pump(const Duration(milliseconds: 400));

    Future<void> settle([int ms = 600]) async {
      var remain = ms;
      while (remain > 0) {
        final dt = remain > 60 ? 60 : remain;
        await tester.pump(Duration(milliseconds: dt));
        remain -= dt;
      }
    }

    final size = tester.view.physicalSize / tester.view.devicePixelRatio;

    final next = find.byIcon(CupertinoIcons.forward_end_fill);
    expect(next, findsWidgets, reason: '找不到播放条');
    final c = tester.getCenter(next.first);
    await tester.tapAt(Offset(c.dx - 200, c.dy));
    await settle(900);

    await tester.tap(find.byIcon(Icons.more_vert).first, warnIfMissed: false);
    await settle(600);
    expect(find.text('详细信息'), findsWidgets, reason: '菜单没弹出');

    await tester.tap(find.text('详细信息').first, warnIfMissed: false);
    await settle(1000);

    expect(find.text('音乐详情'), findsWidgets, reason: '详细信息页没打开');
    print('详细信息页类型: ${find.byType(GlassAudioDetailPage).evaluate().length}');
    final backIcons = [
      Icons.arrow_back_ios_new,
      Icons.arrow_back_ios,
      Icons.arrow_back,
      Icons.arrow_back_rounded,
      Icons.chevron_left,
      CupertinoIcons.chevron_back,
      Symbols.arrow_back,
    ];
    final present = backIcons
        .where((i) => find.byIcon(i).evaluate().isNotEmpty)
        .toList();
    // ignore: avoid_print
    print('详细信息页返回图标: $present');
    // ignore: avoid_print
    print('页面文本: ${find.byType(Text).evaluate().map((e) => (e.widget as Text).data).where((t) => t != null).take(12).toList()}');
    expect(present, isNotEmpty, reason: '详细信息页没有返回按钮');

    await tester.tap(find.byIcon(present.first).first, warnIfMissed: false);
    await settle(900);

    await tester.tap(find.byIcon(Icons.more_vert).first, warnIfMissed: false);
    await settle(600);
    expect(find.text('详细信息'), findsWidgets, reason: '返回后没回到正在播放');
    // ignore: avoid_print
    print('✓ 详细信息跳转与返回通过');
    // 测试跑完后主动退出宿主进程：否则 flutter test 在 macOS 上会把 App
    // 留在 Dock 里（5 分钟兜底计时器才会收），用户会看到“开了好多实例”。
    Future<void>.delayed(const Duration(seconds: 3), () => exit(0));
  });
}
