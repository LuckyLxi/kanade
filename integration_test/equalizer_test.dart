// 均衡器用的 mpv 命令和 _LocalPlayerController 一样：加上滤镜开歌、放着时同标签换掉、再去掉，
// 都不报错、不打断播放。s16 的歌（无损多是）要经过格式转换，正弦波就是 s16。
// flutter test integration_test/equalizer_test.dart -d windows
// 也可以传真实歌曲，用分号隔开：--dart-define=EQ_FILES=a.flac;b.mp3
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kanade/player/player_controller.dart';
import 'package:media_kit/media_kit.dart';

const _files = String.fromEnvironment('EQ_FILES');

String _graph(List<double> gains) =>
    '@kanadeeq:lavfi=[${[for (var i = 0; i < gains.length; i++) 'equalizer=f=${PlayerController.eqFrequencies[i]}:t=o:w=1'
          ':g=${gains[i].toStringAsFixed(1)}:r=f32'].join(',')}]';

File _sineWav(Directory dir) {
  const rate = 44100, seconds = 20, channels = 2;
  final samples = rate * seconds;
  final data = ByteData(44 + samples * channels * 2);
  void str(int o, String s) {
    for (var i = 0; i < s.length; i++) {
      data.setUint8(o + i, s.codeUnitAt(i));
    }
  }

  str(0, 'RIFF');
  data.setUint32(4, data.lengthInBytes - 8, Endian.little);
  str(8, 'WAVE');
  str(12, 'fmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, channels, Endian.little);
  data.setUint32(24, rate, Endian.little);
  data.setUint32(28, rate * channels * 2, Endian.little);
  data.setUint16(32, channels * 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  str(36, 'data');
  data.setUint32(40, samples * channels * 2, Endian.little);
  for (var i = 0; i < samples; i++) {
    final v = (sin(2 * pi * 440 * i / rate) * 3000).round();
    for (var c = 0; c < channels; c++) {
      data.setInt16(44 + (i * channels + c) * 2, v, Endian.little);
    }
  }
  return File('${dir.path}/sine.wav')
    ..writeAsBytesSync(data.buffer.asUint8List());
}

Future<void> _settle() => Future<void>.delayed(const Duration(seconds: 1));

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  late Directory dir;
  setUpAll(() => dir = Directory.systemTemp.createTempSync('kanade_eq'));
  tearDownAll(() => dir.deleteSync(recursive: true));

  for (final path in [if (_files.isNotEmpty) ..._files.split(';'), null]) {
    test('加上、换掉、去掉均衡器都不报错也不断播：${path ?? '正弦波'}', () async {
      final player = Player();
      addTearDown(player.dispose);
      final errors = <String>[];
      player.stream.log.listen((log) {
        // 开歌时 media_kit 设 osc、mpv 建文件缓存失败都和均衡器无关
        if (log.level == 'error' &&
            !log.text.contains('file cache') &&
            !log.text.contains('osc')) {
          errors.add(log.text);
        }
      });
      final native = player.platform as NativePlayer;
      await player.setVolume(0);
      final bands = List<double>.filled(
        PlayerController.eqFrequencies.length,
        0,
      );
      Future<String> af() => native.getProperty('af');
      Future<void> playing() async {
        final before = player.state.position;
        await _settle();
        expect(errors, isEmpty);
        expect(player.state.playing, isTrue);
        expect(player.state.position, greaterThan(before));
      }

      await native.command([
        'af',
        'add',
        '@kanadeeqfmt:format=format=floatp,${_graph(bands)}',
      ]);
      await player.open(Media(path ?? _sineWav(dir).path));
      await _settle();
      await playing();

      for (var i = 0; i < 10; i++) {
        bands[5] = -6 + i * 0.5;
        await native.command(['af', 'add', _graph(bands)]);
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      await playing();
      expect('kanadeeq:'.allMatches(await af()).length, 1);
      expect(await af(), contains('g=-1.5'));

      await native.command(['af', 'remove', '@kanadeeqfmt,@kanadeeq']);
      await playing();
      expect(await af(), isNot(contains('kanadeeq')));
    });
  }
}
