import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kanade/ui/desktop_queue_popup.dart';
import 'package:kanade/ui/glass_dropdown.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

/// Windows 宽屏冷启动后，播放栏的音质菜单和播放队列各开关 3 次，打印每次的帧耗时，
/// 看第 1 次（要现编 shader 时）比后面慢多少。`--dart-define=ORDER=queue` 先测队列。
/// 别用 traceAction 抓这几轮：结束抓取时的清理会在下一轮里卡出一帧 60ms 左右的假象。
/// flutter drive --profile -d windows --driver=test_driver/integration_test.dart --target=integration_test/bar_popups_first_test.dart
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('播放栏弹层首次开关', (tester) async {
    Future<void> wait(int ms) =>
        tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
    final (player, _) = await launchWithSong(
      tester,
      setup: () => setWindowSize(const Size(1280, 800)),
    );
    for (var i = 0; i < 100 && player.qualitiesLoading; i++) {
      await wait(100);
    }
    final report = StringBuffer();
    double ms(Duration d) => d.inMicroseconds / 1000;

    Future<void> measure(String name, Future<void> Function() run) async {
      final frames = <FrameTiming>[];
      void onTimings(List<FrameTiming> t) => frames.addAll(t);
      SchedulerBinding.instance.addTimingsCallback(onTimings);
      await run();
      await wait(300);
      SchedulerBinding.instance.removeTimingsCallback(onTimings);
      final worst = [...frames]
        ..sort((a, b) => b.totalSpan.compareTo(a.totalSpan));
      report.writeln(
        '$name: frames ${frames.length}, >16.7ms ${frames.where((f) => ms(f.totalSpan) > 16.7).length}, worst '
        '${worst.take(3).map((f) => 'total ${ms(f.totalSpan).toStringAsFixed(1)}/build ${ms(f.buildDuration).toStringAsFixed(1)}/raster ${ms(f.rasterDuration).toStringAsFixed(1)}').join(', ')}',
      );
    }

    final quality = find.byWidgetPredicate((w) => w is GlassDropdown);
    final queue = find.descendant(
      of: find.byType(DesktopQueueButton),
      matching: find.byType(IconButton),
    );
    expect(quality, findsOneWidget);
    expect(queue, findsOneWidget);
    // 点开后点菜单外面空白处收起
    const outside = Offset(640, 200);

    Future<void> rounds(String name, Finder button) async {
      for (var i = 0; i < 3; i++) {
        await measure('$name open$i', () async {
          await tester.tap(button);
          await wait(800);
        });
        await measure('$name close$i', () async {
          await tester.tapAt(outside);
          await wait(900);
        });
        await wait(300);
      }
    }

    if (const String.fromEnvironment('ORDER') == 'queue') {
      await rounds('queue', queue);
      await rounds('quality', quality);
    } else {
      await rounds('quality', quality);
      await rounds('queue', queue);
    }
    // ignore: avoid_print
    print(
      'BAR POPUPS FIRST (${player.qualityOptions.where((o) => o.available).length} qualities)\n$report',
    );
  });
}
