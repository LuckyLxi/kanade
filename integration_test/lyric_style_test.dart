import 'dart:async';
import 'dart:math' show max, min;
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kanade/settings/lyric_settings.dart';
import 'package:kanade/ui/lyric_options_sheet.dart';
import 'package:kanade/ui/mini_player.dart';
import 'package:kanade/ui/player_lyrics.dart';
import 'package:kanade/ui/player_page.dart';
import 'package:kanade/ui/player_route.dart';
import 'package:kanade/ui/settings/settings_page.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';

import 'harness.dart';

/// 歌词页的字号、粗细、对齐、模糊、交错动画设置：逐项切换，量位置并截图，
/// 截图存到系统临时目录的 kanade_lyric_style 里，最后截歌词设置弹窗和设置页。
/// flutter drive -d windows --driver=test_driver/integration_test.dart --target=integration_test/lyric_style_test.dart
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('歌词样式设置', (tester) async {
    if (Platform.isWindows) {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
    }
    final out = Directory('${Directory.systemTemp.path}/kanade_lyric_style');
    if (out.existsSync()) out.deleteSync(recursive: true);
    out.createSync();

    final view = tester.binding.renderViews.first;
    Future<void> shoot(String name) async {
      // ignore: invalid_use_of_protected_member
      final layer = view.layer! as OffsetLayer;
      final image = await layer.toImage(
        Offset.zero & view.flutterView.physicalSize,
        pixelRatio: 1,
      );
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      File('${out.path}/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    }

    Future<void> wait(int ms) =>
        tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));

    final (player, nav) = await launchWithSong(
      tester,
      songKeyword: 'YOASOBI 夜に駆ける',
      setup: Platform.isWindows
          ? () => windowManager.setSize(const Size(430, 900))
          : null,
    );
    final lyric = player.lyric!;

    await wait(1500);
    await tester.tap(find.byType(MiniPlayer));
    await wait(800);
    unawaited(nav.push(PlayerRoute(anchor: MiniPlayer.anchor)));
    await wait(1200);
    final page = tester.getRect(find.byType(PlayerPage));
    final g = await tester.startGesture(page.center);
    var time = Duration.zero;
    for (var i = 0; i < 10; i++) {
      time += const Duration(milliseconds: 16);
      await g.moveBy(const Offset(-24, 0), timeStamp: time);
      await wait(16);
    }
    await g.up(timeStamp: time + const Duration(milliseconds: 16));
    await wait(800);
    expect(find.byType(LyricView), findsOneWidget);

    final mid = lyric.lines.length ~/ 2;
    Future<void> seekLine(int i) => tester.runAsync(() async {
      player.position.value = Duration(
        milliseconds: lyric.lines[i].timeMs + 500,
      );
    });
    await tester.runAsync(player.pause);
    await seekLine(mid);
    await wait(1500);

    final settings = tester
        .element(find.byType(LyricView))
        .read<LyricSettings>();
    // 数据库是副本，测完不用改回去
    settings
      ..setFontSize(28)
      ..setFontWeight(800)
      ..setCentered(false)
      ..setBlur(true)
      ..setStagger(true);
    await wait(1200);

    final lyricRect = tester.getRect(find.byType(LyricView));
    final sweep = find.byWidgetPredicate(
      (w) => w.runtimeType.toString() == '_Sweep',
    );
    // 不是当前句的歌词原文：在 LyricView 里、字号是大字的 Text
    Iterable<Element> lineTexts() => find
        .descendant(of: find.byType(LyricView), matching: find.byType(Text))
        .evaluate()
        .where((e) {
          final t = e.widget as Text;
          final size = t.style?.fontSize ?? 0;
          return size >= 20 && t.data != null && t.data!.trim().isNotEmpty;
        });
    Rect textRect(Element e) =>
        tester.getRect(find.byElementPredicate((x) => x == e));

    TextStyle sweepStyle() =>
        (sweep.evaluate().single.widget as dynamic).style as TextStyle;

    // 左对齐：其他行的左边都贴在同一处
    await shoot('1_default');
    final lefts = lineTexts().map((e) => textRect(e).left).toSet();
    debugPrint('default lefts $lefts style ${sweepStyle()}');
    // 缩放以行左边为原点，行内 12 的内边距也跟着缩，差不到一两个像素
    expect(lefts.reduce(max) - lefts.reduce(min), lessThan(2));
    expect(sweepStyle().fontSize, closeTo(28, 0.01));
    expect(sweepStyle().fontWeight, FontWeight.w800);

    // 字号、粗细：当前句停在原地
    final sweepTop = tester.getRect(sweep).top;
    void expectSweepStill(String name) {
      final top = tester.getRect(sweep).top;
      debugPrint('$name sweep top $sweepTop -> $top');
      expect(top, closeTo(sweepTop, 1));
    }

    settings
      ..setFontSize(40)
      ..setFontWeight(400);
    await wait(1200);
    await shoot('2_big_w400');
    expectSweepStill('big');
    debugPrint('big style ${sweepStyle()}');
    expect(sweepStyle().fontSize, closeTo(40, 0.01));
    expect(sweepStyle().fontWeight, FontWeight.w400);
    final small = lineTexts()
        .map((e) => (e.widget as Text).style!)
        .where((s) => s.fontSize! < 40 - 0.01);
    debugPrint(
      'trans styles ${small.map((s) => '${s.fontSize} ${s.fontWeight}').toSet()}',
    );
    settings
      ..setFontSize(20)
      ..setFontWeight(900);
    await wait(1200);
    await shoot('3_small_w900');
    expect(sweepStyle().fontSize, closeTo(20, 0.01));
    expectSweepStill('small');
    // 拖滑块：一号一号连着变
    for (var s = 20; s <= 40; s++) {
      settings.setFontSize(s);
      await wait(40);
    }
    await wait(800);
    expectSweepStill('drag');
    settings
      ..setFontSize(28)
      ..setFontWeight(800);

    // 居中：其他行的中线都在 LyricView 中线上，当前句的字也是
    settings.setCentered(true);
    await wait(1200);
    await shoot('4_centered');
    final centers = lineTexts().map((e) => textRect(e).center.dx).toList();
    debugPrint(
      'centered centers ${centers.map((c) => c.toStringAsFixed(1)).toSet()} view ${lyricRect.center.dx}',
    );
    for (final c in centers) {
      expect(c, closeTo(lyricRect.center.dx, 1.5));
    }
    // 居中时换一句，截缩放进行中的一帧
    await seekLine(mid + 1);
    await wait(150);
    await shoot('5_centered_switching');
    await wait(1500);
    await shoot('6_centered_settled');

    // 模糊关掉
    settings.setBlur(false);
    await wait(600);
    await shoot('7_no_blur');
    settings
      ..setBlur(true)
      ..setCentered(false);
    await wait(1200);

    // 交错：换句后同一时刻各行离终点的距离。开着时各不相同，关掉时都一样
    final lineFinder = find.byWidgetPredicate(
      (w) => w.runtimeType.toString() == '_Line',
    );
    Future<List<double>> wave(int to) async {
      final elements = lineFinder.evaluate().toList();
      final tops = <List<double>>[];
      await seekLine(to);
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 120));
        tops.add([
          for (final e in elements)
            tester.getRect(find.byElementPredicate((x) => x == e)).top,
        ]);
        await Future<void>.delayed(const Duration(milliseconds: 1800));
        tops.add([
          for (final e in elements)
            tester.getRect(find.byElementPredicate((x) => x == e)).top,
        ]);
      });
      final h = lyricRect.height;
      return [
        for (var i = 0; i < elements.length; i++)
          // 只看屏幕里的行
          if (tops[1][i] > lyricRect.top && tops[1][i] < lyricRect.top + h)
            tops[0][i] - tops[1][i],
      ];
    }

    double spread(List<double> d) =>
        d.reduce((a, b) => a > b ? a : b) - d.reduce((a, b) => a < b ? a : b);

    final staggered = await wave(mid + 3);
    debugPrint(
      'stagger on  offsets ${staggered.map((d) => d.toStringAsFixed(1)).toList()}',
    );
    settings.setStagger(false);
    await wait(300);
    final together = await wave(mid + 5);
    debugPrint(
      'stagger off offsets ${together.map((d) => d.toStringAsFixed(1)).toList()}',
    );
    expect(spread(staggered), greaterThan(5));
    expect(spread(together), lessThan(1));
    settings.setStagger(true);

    // 歌词设置弹窗
    unawaited(showLyricOptions(tester.element(find.byType(LyricView))));
    await wait(1200);
    await shoot('8_sheet');
    await nav.maybePop();
    await wait(800);
    await nav.maybePop();
    await wait(1200);

    // 设置页：滚到歌词那几行
    unawaited(nav.push(SettingsPage.route()));
    await wait(1500);
    final sizeRow = find.byType(LyricFontSizeSlider);
    expect(sizeRow, findsOneWidget);
    await tester.runAsync(
      () => Scrollable.ensureVisible(tester.element(sizeRow), alignment: 0.3),
    );
    await wait(800);
    await shoot('9_settings');
    await nav.maybePop();
    await wait(800);
    if (Platform.isWindows) debugDefaultTargetPlatformOverride = null;
  });
}
