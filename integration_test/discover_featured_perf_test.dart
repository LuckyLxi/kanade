import 'dart:developer' show Timeline;
import 'dart:ui';

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kanade/l10n/l10n_ext.dart';
import 'package:kanade/ui/discover_page.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

/// 推荐页第一排大卡（封面上叠一层模糊渐隐）的开销，跟下面的普通歌单排对比：
/// 静止、横向滚这一排、纵向滚整页，各在第一排露出和滚出去时量一遍。
/// 每段前后打 perf:<名字> 的 timeline 标记，配合 atrace 数 QueuePresentKHR 看真实帧率。
/// flutter drive --profile -d cde2d04 --keep-app-running --trace-systrace --driver=test_driver/integration_test.dart --target=integration_test/discover_featured_perf_test.dart
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('推荐页第一排滚动性能', (tester) async {
    Future<void> wait(int ms) =>
        tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
    await launchWithSong(tester);
    final l = AppLocalizations.of(tester.element(find.byType(DiscoverPage)));
    final guess = find.text(l.radioGuessYouLike, skipOffstage: false);
    for (var i = 0; i < 60 && guess.evaluate().isEmpty; i++) {
      await wait(500);
    }
    expect(guess, findsWidgets, reason: '需要登录，推荐页才有猜你喜欢');
    // 等封面都加载完
    await wait(4000);

    final featured = Scrollable.of(tester.element(guess.first));
    final outer = Scrollable.of(featured.context);
    // 第一排以外、能横着滚的普通歌单排
    final plain = tester
        .stateList<ScrollableState>(
          find.byType(Scrollable, skipOffstage: false),
        )
        .where(
          (s) =>
              s != featured &&
              s.position.axis == Axis.horizontal &&
              Scrollable.maybeOf(s.context) == outer &&
              s.position.maxScrollExtent > 0,
        )
        .first;
    final plainBox = plain.context.findRenderObject()! as RenderBox;
    final plainAt = RenderAbstractViewport.of(
      plainBox,
    ).getOffsetToReveal(plainBox, 0).offset;
    final featuredBox = featured.context.findRenderObject()! as RenderBox;
    final featuredBottom = RenderAbstractViewport.of(
      featuredBox,
    ).getOffsetToReveal(featuredBox, 0).offset + featuredBox.size.height;
    expect(
      plainAt,
      greaterThan(featuredBottom),
      reason: '普通排在顶上时第一排要已经滚出屏幕',
    );

    Future<void> slide(ScrollPosition p, double by) async {
      final from = p.pixels;
      final to = (from + by).clamp(p.minScrollExtent, p.maxScrollExtent);
      const d = Duration(milliseconds: 1500);
      await p.animateTo(to, duration: d, curve: Curves.linear);
      await p.animateTo(from, duration: d, curve: Curves.linear);
    }

    Future<void> idle() => Future<void>.delayed(const Duration(seconds: 2));

    final report = StringBuffer();
    Future<void> phase(
      String name,
      double outerAt,
      Future<void> Function() run,
    ) async {
      outer.position.jumpTo(outerAt);
      await wait(1000);
      for (final round in ['warm', 'run ']) {
        final r = await tester.runAsync(() => _measure('$name-$round', run));
        report.writeln('${name.padRight(16)} $round  $r');
      }
    }

    await phase('idle featured', 0, idle);
    await phase('idle plain', plainAt, idle);
    await phase('row featured', 0, () => slide(featured.position, 1200));
    await phase('row plain', plainAt, () => slide(plain.position, 1200));
    await phase('page featured', 0, () => slide(outer.position, 200));
    await phase('page plain', plainAt, () => slide(outer.position, 200));

    // ignore: avoid_print
    print('\n===== PERF =====\n$report================');
    binding.reportData = {'perf': report.toString()};
  });
}

Future<String> _measure(String name, Future<void> Function() run) async {
  final timings = <FrameTiming>[];
  final start = Timeline.now;
  void onTimings(List<FrameTiming> t) => timings.addAll(
    t.where((f) => f.timestampInMicroseconds(FramePhase.buildStart) >= start),
  );
  SchedulerBinding.instance.addTimingsCallback(onTimings);
  Timeline.timeSync('perf:$name:start', () {});
  await run();
  Timeline.timeSync('perf:$name:end', () {});
  // FrameTiming 是攒一批才回调的
  await Future<void>.delayed(const Duration(milliseconds: 500));
  SchedulerBinding.instance.removeTimingsCallback(onTimings);

  int us(Duration d) => d.inMicroseconds;
  final builds = timings.map((t) => us(t.buildDuration)).toList()..sort();
  final rasters = timings.map((t) => us(t.rasterDuration)).toList()..sort();
  String p(List<int> v, double q) => v.isEmpty
      ? '-'
      : (v[((v.length - 1) * q).round()] / 1000).toStringAsFixed(1);
  final slow = timings
      .where((t) => t.totalSpan > const Duration(milliseconds: 17))
      .length;
  return 'frames ${timings.length}, slow $slow | build p50 ${p(builds, .5)} p90 ${p(builds, .9)} max ${p(builds, 1)}ms'
      ' | raster p50 ${p(rasters, .5)} p90 ${p(rasters, .9)} max ${p(rasters, 1)}ms';
}
