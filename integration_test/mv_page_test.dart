import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show PointerDeviceKind;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kanade/app.dart';
import 'package:kanade/l10n/l10n_ext.dart';
import 'package:kanade/src/rust/api/music.dart' as api;
import 'package:kanade/ui/mv_page.dart';
import 'package:kanade/ui/theme.dart';
import 'package:kanade/ui/title_bar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'harness.dart';

/// MV 页宽窗口布局截图：分栏、剧场模式、窄窗口。
/// env -u HTTPS_PROXY -u HTTP_PROXY NO_PROXY='*' no_proxy='*' flutter drive -d windows --driver=test_driver/integration_test.dart --target=integration_test/mv_page_test.dart
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('mv page wide layout', (tester) async {
    final out = Directory('build/mv_page_frames')..createSync(recursive: true);
    Future<void> wait([int ms = 1500]) =>
        tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
    Future<void> shot(String name) => tester.runAsync(() async {
      // ignore: invalid_use_of_protected_member
      final layer = tester.binding.renderViews.first.layer! as OffsetLayer;
      final image = await layer.toImage(
        Offset.zero & tester.view.physicalSize,
        pixelRatio: 1,
      );
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      File('${out.path}/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    });

    await initTestApp();
    await setWindowSize(const Size(1280, 760));
    const mid = '0025NhlN2yWrP4';
    final tags = (await tester.runAsync(
      () => api.getSingerVideoTags(mid: mid),
    ))!;
    final page = (await tester.runAsync(
      () => api.getSingerVideos(
        mid: mid,
        name: '周杰伦',
        tag: tags.first.id,
        order: 0,
        begin: 0,
        num: 5,
      ),
    ))!;
    final v = page.videos.first;
    await tester.pumpWidget(
      AppProviders(
        mediaSession: false,
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildTheme(Brightness.dark),
          builder: (_, child) => WindowFrame(child: child!),
          home: MvPage(vid: v.vid, title: v.name),
        ),
      ),
    );
    for (var i = 0; i < 100 && find.byType(Video).evaluate().isEmpty; i++) {
      await wait(100);
    }
    await tester.runAsync(
      () => tester
          .widget<Video>(find.byType(Video))
          .controller
          .player
          .setVolume(0),
    );
    await wait(4000);
    // 鼠标移到画面上，控制层出来
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.byType(Video)));
    await mouse.moveTo(tester.getCenter(find.byType(Video)));
    await wait(400);
    await shot('1_wide');
    expect(find.text(v.name), findsWidgets);

    await tester.tap(find.byIcon(Icons.crop_16_9_rounded));
    await wait(140);
    await shot('2_theater_mid');
    await wait(800);
    await shot('2_theater');
    expect(find.byIcon(Icons.view_sidebar_outlined), findsOneWidget);
    // 暂停：中间的播放键缩放淡入，底栏图标切换
    await tester.tap(find.byIcon(Icons.pause_rounded).last);
    await wait(90);
    await shot('2_pause_mid');
    await wait(500);
    await shot('2_paused');
    expect(find.byIcon(Icons.play_arrow_rounded), findsWidgets);
    await tester.tap(find.byIcon(Icons.view_sidebar_outlined));
    await wait(400);

    // 全屏：标题栏隐藏、控制栏放大
    await tester.tap(find.byIcon(Icons.fullscreen_rounded));
    await wait(1500);
    await mouse.moveTo(tester.getCenter(find.byType(Video).last));
    await wait(300);
    expect(find.byType(HiddenTitleBar), findsOneWidget);
    await shot('4_fullscreen');
    await tester.tap(find.byIcon(Icons.fullscreen_exit_rounded));
    await wait(1500);
    expect(find.byType(HiddenTitleBar), findsNothing);
    await shot('5_after_fullscreen');

    await setWindowSize(const Size(430, 860));
    await wait(1200);
    await shot('3_narrow');
    expect(find.byIcon(Icons.crop_16_9_rounded), findsNothing);
  });
}
