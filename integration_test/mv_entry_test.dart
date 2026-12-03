import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kanade/app.dart';
import 'package:kanade/ui/glass.dart';
import 'package:kanade/ui/mv_page.dart';
import 'package:kanade/ui/song_list_page.dart';
import 'package:kanade/ui/song_tile.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

/// 「我喜欢」里点定位钮回到正在放的歌，趁那一行还在闪时打开菜单，点一次「观看 MV」就要进 MV 页。
/// 要登录：--dart-define=KANADE_TEST_DATA_DIR=<已登录的数据目录副本>
/// env -u HTTPS_PROXY -u HTTP_PROXY NO_PROXY='*' no_proxy='*' flutter drive -d windows --driver=test_driver/integration_test.dart --target=integration_test/mv_entry_test.dart --dart-define=KANADE_TEST_DATA_DIR=D:/kanade_test_data
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('watch mv opens on first tap', (tester) async {
    Future<void> wait([int ms = 1500]) =>
        tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
    await initTestApp();
    await setWindowSize(const Size(1280, 860));
    await tester.pumpWidget(
      ExcludeSemantics(
        excluding: Platform.isWindows,
        child: KanadeGlass.wrap(
          child: const AppProviders(mediaSession: false, child: KanadeApp()),
        ),
      ),
    );
    await wait(3000);
    // 宽窗口侧栏里的「我喜欢」
    await tester.tap(find.text('我喜欢').hitTestable().first);
    await wait(4000);
    expect(find.byType(SongListPage), findsOneWidget);
    final withMv = find.byType(SongTile).hitTestable().evaluate().where((e) {
      final t = e.widget as SongTile;
      return t.songs[t.index].mvVid.isNotEmpty;
    }).toList();
    expect(withMv, isNotEmpty, reason: '我喜欢第一屏里没有带 MV 的歌');
    final first = withMv.first.widget as SongTile;
    final mid = first.songs[first.index].mid;
    final tile = find.byWidgetPredicate(
      (w) => w is SongTile && w.songs[w.index].mid == mid,
    );
    // 从「我喜欢」里点这首播放，滚走后点定位钮回来，趁行还在闪时打开菜单
    await tester.tap(tile.hitTestable().first);
    await wait(3000);
    for (var i = 0; i < 3; i++) {
      await tester.drag(
        find.byType(SongTile).hitTestable().first,
        const Offset(0, -1500),
      );
      await wait(600);
    }
    expect(tile.hitTestable(), findsNothing, reason: '没滚走');
    await tester.tap(find.byIcon(Icons.my_location_rounded));
    await wait(1000);
    await tester.tap(
      find
          .descendant(of: tile, matching: find.byIcon(Icons.more_vert))
          .hitTestable(),
    );
    // 等闪完
    await wait(2000);
    await tester.tap(find.text('观看 MV'));
    await wait(2500);
    expect(find.byType(MvPage), findsOneWidget, reason: '定位后点「观看 MV」没进 MV 页');
  });
}
