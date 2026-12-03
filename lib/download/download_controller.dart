import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../src/rust/api/music.dart' as api;
import '../src/rust/api/types.dart';

/// 下载列表和进度。记录在 Rust 的数据库里，这里只是一份跟着改动更新的副本。
class DownloadController extends ChangeNotifier {
  DownloadController() {
    _reload();
    _sub = api.watchDownloads().listen(_onEvent);
  }

  final _items = <String, DownloadItem>{};
  late final StreamSubscription<DownloadEvent> _sub;
  late int concurrency = api.getDownloadConcurrency();
  late bool wifiOnly = api.getDownloadWifiOnly();

  /// 桌面的下载文件夹；Android 固定存到 MediaStore。
  late String dir = api.getDownloadDir();
  late bool embedLyrics = api.getDownloadEmbedLyrics();

  final _live = <String, ValueNotifier<DownloadItem>>{};

  DownloadItem? item(String mid) => _items[mid];

  /// 先加入的在前。
  Iterable<DownloadItem> get items => _items.values;

  /// 这首歌的最新记录，下载进度也跟着变。只有进度往前走时不通知本控制器的监听者，
  /// 免得整个下载页每 300ms 重建一次；要显示进度的地方监听这个。
  ValueListenable<DownloadItem> live(DownloadItem d) =>
      // 已移出列表、还在淡出的行不再登记
      _items.containsKey(d.song.mid)
      ? _live.putIfAbsent(d.song.mid, () => ValueNotifier(d))
      : ValueNotifier(d);

  bool get waitingForWifi => api.downloadWaitingForWifi();

  void _reload() {
    _items.clear();
    for (final d in api.getDownloads()) {
      _items[d.song.mid] = d;
    }
    _live.removeWhere((mid, live) {
      final d = _items[mid];
      if (d != null) live.value = d;
      return d == null;
    });
  }

  void _put(DownloadItem d) {
    final old = _items[d.song.mid];
    _items[d.song.mid] = d;
    _live[d.song.mid]?.value = d;
    if (old == null ||
        old.state != d.state ||
        old.quality != d.quality ||
        old.error != d.error ||
        old.file != d.file) {
      notifyListeners();
    }
  }

  // 移出列表的行还在淡出，可能还在监听，不 dispose
  void _drop(String mid) {
    _items.remove(mid);
    _live.remove(mid);
    notifyListeners();
  }

  void _onEvent(DownloadEvent e) {
    switch (e) {
      case DownloadEvent_Changed(field0: final d):
        _put(d);
      case DownloadEvent_Removed(:final mid):
        _drop(mid);
    }
  }

  Future<void> download(List<Song> songs, Quality quality) =>
      api.downloadSongs(songs: songs, quality: quality);

  Future<void> pause(List<String> mids) => api.pauseDownloads(mids: mids);

  /// 继续暂停的、重试失败的。
  Future<void> resume(List<String> mids) => api.resumeDownloads(mids: mids);

  /// 按下载文件夹里的文件补回记录（重装后用），返回补回的首数。
  /// Android 上要先授权读文件夹，用户拒绝时返回 null。
  Future<int?> restore() async {
    if (Platform.isAndroid &&
        await const MethodChannel('kanade/downloads')
                .invokeMethod<bool>('pickFolder') !=
            true) {
      return null;
    }
    final n = await api.restoreDownloads();
    _reload();
    notifyListeners();
    return n;
  }

  Future<void> remove(String mid) => api.removeDownload(mid: mid);

  Future<void> setConcurrency(int n) {
    concurrency = n;
    notifyListeners();
    return api.setDownloadConcurrency(n: n);
  }

  Future<void> setWifiOnly(bool on) {
    wifiOnly = on;
    notifyListeners();
    return api.setDownloadWifiOnly(enabled: on);
  }

  void setDir(String path) {
    api.setDownloadDir(dir: path);
    dir = api.getDownloadDir();
    notifyListeners();
  }

  void setEmbedLyrics(bool on) {
    api.setDownloadEmbedLyrics(enabled: on);
    embedLyrics = on;
    notifyListeners();
  }

  @override
  void dispose() {
    unawaited(_sub.cancel());
    super.dispose();
  }
}

/// 需要整首解码的音质下载下来是 WAV。
bool savesAsWav(Quality q) =>
    q == Quality.dts || q == Quality.ra360 || q == Quality.aicodec;
