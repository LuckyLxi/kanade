import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kanade/app.dart';
import 'package:kanade/ui/glass.dart';
import 'package:kanade/ui/settings/settings_page.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

/// Windows 宽屏冷启动后，从「我的」进设置页、开关第一个下拉菜单，各 3 次，打印每次的帧耗时，
/// 看第 1 次比后面慢多少。
/// flutter drive --profile -d windows --driver=test_driver/integration_test.dart --target=integration_test/settings_first_test.dart
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('设置页和菜单首次打开', (tester) async {
    Future<void> wait(int ms) =>
        tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
    await initTestApp();
    await setWindowSize(const Size(1280, 800));
    await tester.pumpWidget(
      ExcludeSemantics(
        child: KanadeGlass.wrap(
          child: const AppProviders(mediaSession: false, child: KanadeApp()),
        ),
      ),
    );
    await wait(5000);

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

    await tester.tap(find.text('我的').first);
    await wait(1500);

    final settings = find.byWidgetPredicate(
      (w) => w is GlassIconButton && w.semanticLabel == '设置',
    );
    debugPrint(
      'settings buttons: ${settings.evaluate().length}, 我的: ${find.text('我的').evaluate().length}',
    );
    final menu = find.byWidgetPredicate(
      (w) => w.runtimeType.toString().startsWith('_Menu<'),
    );
    // --dart-define=TRACE=true 时第 1 轮抓 Embedder 时间线，存到临时目录，查哪些 GL 程序在现编
    const trace = bool.fromEnvironment('TRACE');
    Future<void> traced(String name, bool on, Future<void> Function() run) {
      if (!on) return run();
      return binding
          .traceAction(run, streams: ['Embedder'], reportKey: name)
          .then((_) {
            final data = binding.reportData![name];
            File('${Directory.systemTemp.path}/kanade_trace_$name.json')
                .writeAsStringSync(jsonEncode(data));
          });
    }

    for (var i = 0; i < 3; i++) {
      await measure('settings open$i', () async {
        await traced('settings_open', trace && i == 0, () async {
          await tester.tap(settings);
          await wait(1200);
        });
      });
      expect(menu, findsWidgets);
      await measure('menu open$i', () async {
        await traced('menu_open', trace && i == 0, () async {
          await tester.tap(menu.first);
          await wait(1000);
        });
      });
      // --dart-define=SHOT=<名字> 时最后一轮菜单开着截一张图，对比改动前后的样子
      const shot = String.fromEnvironment('SHOT');
      if (shot.isNotEmpty && i == 2) {
        await tester.runAsync(() async {
          final view = tester.binding.renderViews.first;
          // ignore: invalid_use_of_protected_member
          final layer = view.layer! as OffsetLayer;
          final image = await layer.toImage(
            Offset.zero & view.flutterView.physicalSize,
          );
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          File('${Directory.systemTemp.path}/kanade_settings_menu_$shot.png')
              .writeAsBytesSync(png!.buffer.asUint8List());
        });
      }
      await measure('menu close$i', () async {
        await tester.sendKeyEvent(
          LogicalKeyboardKey.escape,
          platform: 'windows',
          physicalKey: PhysicalKeyboardKey.escape,
        );
        await wait(1000);
      });
      await measure('settings close$i', () async {
        Navigator.of(tester.element(find.byType(SettingsPage))).pop();
        await wait(1200);
      });
    }
    // ignore: avoid_print
    print('SETTINGS FIRST\n$report');
  });
}
