import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kanade/app.dart';
import 'package:kanade/l10n/app_localizations.dart';
import 'package:kanade/src/rust/api/music.dart' as api;
import 'package:kanade/ui/desktop_sidebar.dart';
import 'package:kanade/ui/discover_page.dart';
import 'package:kanade/ui/glass.dart';
import 'package:kanade/ui/home_shell.dart';
import 'package:kanade/ui/playlist_actions.dart';
import 'package:kanade/ui/settings/settings_page.dart';
import 'package:kanade/ui/song_list_page.dart';

import 'harness.dart';

/// 桌面侧栏的歌单和标签：侧栏打开的歌单还在最上面时切走，回来是首页；
/// 点侧栏里已经开着的同一个歌单，深的一叠换成只有它，只有它时不重开。
/// 需要已登录、侧栏里至少有一个歌单。只浏览，不改歌单。
/// 副本里没登录时在测试窗口里扫码登录，或用 --dart-define=KANADE_TEST_DATA_DIR=<已登录的副本目录>；加 --dart-define=KANADE_KEEP_OPEN=true 测完不关窗口。
/// flutter test integration_test/sidebar_playlist_test.dart -d windows
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('侧栏歌单和标签切换', (tester) async {
    // 指定一个已登录的数据目录副本时直接用它，免得每次扫码
    const dataDir = String.fromEnvironment('KANADE_TEST_DATA_DIR');
    dataDir.isEmpty ? await initTestApp() : await initApp(dataDir: dataDir);
    await setWindowSize(const Size(1280, 860));
    await tester.pumpWidget(
      ExcludeSemantics(
        excluding: Platform.isWindows,
        child: KanadeGlass.wrap(
          child: const AppProviders(mediaSession: false, child: KanadeApp()),
        ),
      ),
    );
    Future<void> wait([int ms = 900]) async {
      await tester.runAsync(
        () => Future<void>.delayed(Duration(milliseconds: ms)),
      );
      await tester.pump();
    }

    // 手动登录过的窗口留着（成功失败都留），关掉窗口测试才结束
    if (const bool.fromEnvironment('KANADE_KEEP_OPEN')) {
      addTearDown(() async {
        binding.shouldPropagateDevicePointerEvents = true;
        while (true) {
          await Future<void>.delayed(const Duration(seconds: 1));
        }
      });
    }

    // 副本里没有登录态时，在测试窗口里手动登录，最多等 5 分钟
    binding.shouldPropagateDevicePointerEvents = true;
    for (var i = 0; i < 3000 && api.currentUser() == null; i++) {
      await wait(100);
    }
    binding.shouldPropagateDevicePointerEvents = false;
    expect(api.currentUser(), isNotNull, reason: '需要已登录');
    final playlists = (await tester.runAsync(api.getUserPlaylists))!;
    expect(playlists, isNotEmpty, reason: '需要已登录且有歌单');
    final user = api.currentUser()!;
    // 侧栏默认列的是自己创建的
    final p = playlists.firstWhere((b) => isCreatedBy(b, user));
    final sidebar = find.byType(DesktopSidebar);
    Finder inSidebar(String text) =>
        find.descendant(of: sidebar, matching: find.text(text)).first;
    final l = AppLocalizations.of(tester.element(sidebar));
    // 登录时可能还开着扫码对话框、停在“我的”：都关掉，回到发现首页
    await wait(1500);
    Navigator.of(
      tester.element(find.byType(HomeShell, skipOffstage: false)),
      rootNavigator: true,
    ).popUntil((r) => r.isFirst);
    await wait();
    await tester.tap(inSidebar(l.tabDiscover));
    await wait();
    await tester.tap(inSidebar(l.tabDiscover));
    await wait();
    final title = find.descendant(of: sidebar, matching: find.text(p.title));
    for (var i = 0; i < 100 && title.evaluate().isEmpty; i++) {
      await wait(100);
    }
    final discover = Navigator.of(tester.element(find.byType(DiscoverPage)));
    int count(Type type) => find
        .descendant(
          of: find.byWidget(discover.widget),
          matching: find.byType(type),
          skipOffstage: false,
        )
        .evaluate()
        .length;
    Future<void> tap(Finder f) async {
      await tester.tap(f);
      await wait();
    }

    Future<void> leaveAndBack() async {
      await tap(inSidebar(l.tabSearch));
      await tap(inSidebar(l.tabDiscover));
    }

    // 侧栏打开的歌单在最上面时切走，回来是首页
    await tap(inSidebar(p.title));
    expect(count(SongListPage), 1);
    // 侧栏打开的页面和标签平级，没有返回钮
    final back = find.byIcon(Icons.arrow_back_rounded);
    expect(back, findsNothing);
    await leaveAndBack();
    expect(discover.canPop(), isFalse);

    // 同一个歌单在深的一叠最上面：点侧栏换成首页上面只有它
    discover.push(SettingsPage.route());
    await wait();
    discover.push(SongListPage.playlist(p.id, p.title));
    await wait();
    expect(back, findsOneWidget);
    await tap(inSidebar(p.title));
    expect(count(SettingsPage), 0);
    expect(count(SongListPage), 1);
    discover.pop();
    await wait();
    expect(discover.canPop(), isFalse);

    // 首页上面只有它：不重开，但当成侧栏打开的，切走回来也是首页
    final route = SongListPage.playlist(p.id, p.title);
    discover.push(route);
    await wait();
    await tap(inSidebar(p.title));
    expect(route.isCurrent, isTrue);
    expect(count(SongListPage), 1);
    await leaveAndBack();
    expect(discover.canPop(), isFalse);

    // 创建的 / 收藏的：侧栏只列当前这一类
    final collected = playlists.where((b) => !isCreatedBy(b, user)).firstOrNull;
    expect(inSidebar(p.title), findsOneWidget);
    await tap(inSidebar(l.playlistsCollected));
    await wait(600);
    expect(
      find.descendant(of: sidebar, matching: find.text(p.title)),
      findsNothing,
    );
    if (collected != null) expect(inSidebar(collected.title), findsOneWidget);
    await tap(inSidebar(l.playlistsCreated));
    await wait(600);
    expect(inSidebar(p.title), findsOneWidget);
  });
}
