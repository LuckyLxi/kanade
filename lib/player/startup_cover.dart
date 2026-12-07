import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../data/data_ext.dart';
import '../src/rust/api/music.dart' as api;

/// 当前歌的封面另存一份到本地，冷启动时在第一帧前放进图片缓存：
/// NetworkImage 不落盘，不然播放条要先画占位图，等重新下载完才淡入。
abstract final class StartupCover {
  static const _key = 'startup_cover';
  static String? _dir;
  static int _token = 0;

  static File _file(String dir) => File('$dir/startup_cover.png');

  /// 在 initCore 之后、第一帧之前调用。
  static Future<void> load(String dir) async {
    _dir = dir;
    final url = api.getPref(key: _key);
    if (url == null || url.isEmpty) return;
    final file = isFileCover(url) ? File(url) : _file(dir);
    if (!file.existsSync()) return;
    final ui.Image image;
    try {
      final codec = await ui.instantiateImageCodec(await file.readAsBytes());
      image = (await codec.getNextFrame()).image;
      codec.dispose();
    } catch (_) {
      return;
    }
    PaintingBinding.instance.imageCache.putIfAbsent(
      coverImage(url),
      () => OneFrameImageStreamCompleter(
        SynchronousFuture(ImageInfo(image: image)),
      ),
    );
  }

  /// 切到 [url] 这张封面后调用，等它加载出来再存。
  static Future<void> save(String url) async {
    final dir = _dir;
    final token = ++_token;
    if (dir == null || url.isEmpty || api.getPref(key: _key) == url) return;
    if (isFileCover(url)) {
      api.setPref(key: _key, value: url);
      return;
    }
    final image = await _resolve(coverImage(url));
    if (image == null) return;
    try {
      if (token != _token) return;
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      if (png == null || token != _token) return;
      // 先清掉旧地址，写到一半退出也不会配错图
      api.setPref(key: _key, value: '');
      await _file(dir).writeAsBytes(png.buffer.asUint8List(), flush: true);
      if (token == _token) api.setPref(key: _key, value: url);
    } finally {
      image.dispose();
    }
  }

  static Future<ui.Image?> _resolve(ImageProvider provider) {
    final done = Completer<ui.Image?>();
    final stream = provider.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        stream.removeListener(listener);
        done.complete(info.image.clone());
        info.dispose();
      },
      onError: (_, _) {
        stream.removeListener(listener);
        done.complete(null);
      },
    );
    stream.addListener(listener);
    return done.future;
  }
}
