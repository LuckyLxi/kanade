import 'dart:io';

import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kanade/app.dart';
import 'package:kanade/src/rust/api/music.dart' as api;
import 'package:kanade/ui/discover_page.dart';
import 'package:kanade/ui/glass.dart';
import 'package:kanade/ui/song_select_page.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

/// Windows 宽屏冷启动停在发现页后，进出多选页各 3 次，对比第 1 次与后续的帧耗时；
/// --dart-define=TRACE=true 时第 1 次抓 Embedder 时间线，列出现编的着色器。
/// flutter drive --profile -d windows --driver=test_driver/integration_test.dart --target=integration_test/select_first_test.dart
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('多选页首次进出', (tester) async {
    Future<void> wait(int ms) =>
        tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));

    // --dart-define=PLAY=true 时先静音放一首榜单歌，播放条上有歌（不放时是空状态的播放条）
    if (const bool.fromEnvironment('PLAY')) {
      await launchWithSong(tester);
      await tester.runAsync(() => setWindowSize(const Size(1280, 800)));
      await wait(2000);
    } else {
      await initTestApp();
      await tester.runAsync(() => setWindowSize(const Size(1280, 800)));
      await tester.pumpWidget(
        ExcludeSemantics(
          excluding: Platform.isWindows,
          child: KanadeGlass.wrap(
            child: const AppProviders(mediaSession: false, child: KanadeApp()),
          ),
        ),
      );
      await wait(5000);
    }

    final songs = await tester.runAsync(() async {
      final top = (await api.getToplists()).first.lists.first;
      return (await api.getToplistDetail(
        topId: top.topId,
        period: top.period,
      )).songs;
    });
    expect(songs, isNotEmpty);

    final tabNav = Navigator.of(tester.element(find.byType(DiscoverPage)));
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

    // --dart-define=TRACE=true 时第 1 轮抓 Embedder 时间线，列出 >5ms 的着色器编译和它所在的调用栈
    const trace = bool.fromEnvironment('TRACE');
    Future<void> traced(String name, Future<void> Function() run) async {
      if (!trace || !name.endsWith('0')) return measure(name, run);
      await binding.traceAction(
        () => measure(name, run),
        reportKey: name,
        streams: const ['Embedder'],
      );
      final data = binding.reportData![name] as Map;
      final events = ((data['traceEvents'] ?? const []) as List).cast<Map>();
      final open = <String, List<Map>>{};
      for (final e in events) {
        final tid = '${e['tid']}';
        if (e['ph'] == 'B') {
          (open[tid] ??= []).add(e);
        } else if (e['ph'] == 'E' && (open[tid]?.isNotEmpty ?? false)) {
          final b = open[tid]!.removeLast();
          final dur = ((e['ts'] as num) - (b['ts'] as num)).toDouble() / 1000;
          if ('${b['name']}'.contains('shader') && dur > 5) {
            report.writeln(
              '    SHADER ${dur.toStringAsFixed(1)}ms ${b['name']} | ${open[tid]!.map((x) => x['name']).join(' > ')}',
            );
          }
        }
      }
      binding.reportData!.remove(name);
    }

    for (var i = 0; i < 3; i++) {
      await traced('open$i', () async {
        tabNav.push(SongSelectPage.route(songs!));
        await wait(1200);
      });
      await traced('close$i', () async {
        tabNav.pop();
        await wait(1200);
      });
    }

    // ignore: avoid_print
    print('SELECT FIRST\n$report');
  });
}
