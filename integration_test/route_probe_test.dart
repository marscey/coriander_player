import 'dart:io';

import 'package:coriander_player/app_paths.dart' as app_paths;
import 'package:coriander_player/component/artist_tile.dart';
import 'package:coriander_player/main.dart' as app;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('艺术家详情返回链路探针', (tester) async {
    await app.main(testMode: true);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 3)),
    );
    await tester.pump(const Duration(milliseconds: 300));

    Future<void> hold(int ms) async {
      final end = DateTime.now().add(Duration(milliseconds: ms));
      while (DateTime.now().isBefore(end)) {
        await tester.pump(const Duration(milliseconds: 60));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
      }
    }

    final ctx = tester.element(find.byType(Scaffold).first);
    final router = GoRouter.of(ctx);

    void dump(String stage) {
      final cfg = router.routerDelegate.currentConfiguration;
      final keys = cfg.matches
          .map((m) => '${m.matchedLocation}:${m.runtimeType}')
          .join(' | ');
      final navCount = find.byType(Navigator).evaluate().length;
      // ignore: avoid_print
      print('DUMP $stage uri=${cfg.uri} navigators=$navCount matches=[$keys]');
    }

    router.go(app_paths.CATEGORIES_PAGE);
    await hold(1500);
    dump('CATEGORIES');

    await tester.tap(find.text('艺术家').first, warnIfMissed: false);
    await hold(1500);
    dump('ARTISTS_LIST');

    await tester.tap(find.byType(ArtistTile).first, warnIfMissed: false);
    await hold(2000);
    dump('ARTIST_DETAIL');

    // 返回
    final backBtn = find.byIcon(Icons.arrow_back_ios_new);
    if (backBtn.evaluate().isNotEmpty) {
      await tester.tap(backBtn.first, warnIfMissed: false);
    } else {
      router.pop();
    }
    await hold(800);
    dump('AFTER_POP_0.8s');
    await hold(1200);
    dump('AFTER_POP_2s');

    // ignore: avoid_print
    print('✓ 探针结束');
    Future<void>.delayed(const Duration(seconds: 1), () => exit(0));
  });
}
