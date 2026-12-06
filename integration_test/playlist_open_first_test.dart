import 'dart:io';

import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kanade/app.dart';
import 'package:kanade/src/rust/api/music.dart' as api;
import 'package:kanade/src/rust/api/types.dart';
import 'package:kanade/ui/discover_page.dart';
import 'package:kanade/ui/glass.dart';
import 'package:kanade/ui/song_list_page.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

/// Windows 冷启动停在发现页后，连续进入不同歌单再返回，对比第 1 次与后续的帧耗时，
/// 第 1 次抓 Embedder/Dart 时间线定位卡顿来源。
/// flutter drive --profile -d windows --driver=test_driver/integration_test.dart --target=integration_test/playlist_open_first_test.dart
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('歌单页首次进入', (tester) async {
    Future<void> wait(int ms) =>
        tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));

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
    // 等发现页加载、首帧与启动预热完成
    await wait(3500);

    final playlists = await tester.runAsync(() async {
      final feed = await api.getRecommendFeed();
      final list = <PlaylistBrief>[
        for (final s in feed.sections) ...s.playlists,
      ];
      if (list.length >= 2) return list.take(2).toList();
      final found = await api.search(
        keyword: '华语',
        kind: SearchKind.playlist,
        page: 1,
        pageSize: 5,
      );
      return found.playlists.take(2).toList();
    });
    expect(playlists, isNotNull);
    expect(playlists!.length, greaterThanOrEqualTo(2));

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
        '${worst.take(5).map((f) => 'total ${ms(f.totalSpan).toStringAsFixed(1)}/build ${ms(f.buildDuration).toStringAsFixed(1)}/raster ${ms(f.rasterDuration).toStringAsFixed(1)}').join(', ')}',
      );
    }

    Future<void> traced(String name, Future<void> Function() run) async {
      if (!name.endsWith('0')) return measure(name, run);
      await binding.traceAction(
        () async {
          await wait(100);
          await measure(name, run);
        },
        reportKey: name,
        streams: const ['Embedder', 'Dart'],
      );
      final data = binding.reportData![name] as Map;
      final events = ((data['traceEvents'] ?? const []) as List).cast<Map>();
      final open = <String, List<Map>>{};
      final spans = <(double, String)>[];
      for (final e in events) {
        final tid = '${e['tid']}';
        final ts = (e['ts'] as num? ?? 0).toDouble();
        if (e['ph'] == 'X') {
          spans.add((
            (e['dur'] as num? ?? 0).toDouble() / 1000,
            '${e['name']} tid=$tid',
          ));
        } else if (e['ph'] == 'B') {
          (open[tid] ??= []).add(e);
        } else if (e['ph'] == 'E' && (open[tid]?.isNotEmpty ?? false)) {
          final b = open[tid]!.removeLast();
          final dur = (ts - (b['ts'] as num).toDouble()) / 1000;
          if ('${b['name']}'.contains('shader') && dur > 5) {
            report.writeln(
              '    SHADER ${dur.toStringAsFixed(1)}ms ${b['name']} | ${open[tid]!.map((x) => '${x['name']}${x['args'] is Map && (x['args'] as Map).isNotEmpty ? x['args'] : ''}').join(' > ')}',
            );
          }
          spans.add((dur, '${b['name']} tid=$tid depth=${open[tid]!.length}'));
        }
      }
      spans.sort((a, b) => b.$1.compareTo(a.$1));
      report.writeln('  $name events ${events.length}, top spans:');
      for (final s in spans.where((s) => s.$1 > 5).take(40)) {
        report.writeln('    ${s.$1.toStringAsFixed(1)}ms ${s.$2}');
      }
      binding.reportData!.remove(name);
    }

    for (var i = 0; i < 3; i++) {
      final p = playlists[i % 2];
      await traced('open$i', () async {
        tabNav.push(SongListPage.playlist(p.id, p.title));
        await wait(1200);
      });
      await measure('back$i', () async {
        tabNav.pop();
        await wait(800);
      });
      await wait(500);
    }

    // ignore: avoid_print
    print('PLAYLIST OPEN FIRST\n$report');
    expect(find.byType(DiscoverPage), findsOneWidget);
  });
}
