import 'dart:async';

import '../data/data_ext.dart';
import '../src/rust/api/music.dart' as api;
import '../src/rust/api/types.dart';
import 'startup_cover.dart';

/// 当前歌曲的歌词、高潮片段和可选音质。换歌时整个清掉重新取，晚到的旧结果丢掉。
class DisplayMetadata {
  DisplayMetadata({required this.enabled, required this.onChanged});

  /// 关掉时什么都不取（测试里用）。
  final bool enabled;
  final void Function() onChanged;

  Lyric? lyric;

  /// 当前歌曲的高潮片段，用于进度条标记。
  ChorusRange? chorus;
  List<QualityOption> qualityOptions = [];
  bool qualitiesLoading = false;
  Object? qualitiesError;

  int _token = 0;
  int _qualitiesToken = 0;

  /// 恢复和切歌共用；清空队列时 [song] 为 null，也要使旧请求失效。
  void load(Song? song) {
    final token = ++_token;
    ++_qualitiesToken;
    lyric = null;
    chorus = null;
    qualityOptions = [];
    qualitiesError = null;
    qualitiesLoading = false;
    if (!enabled) return;
    unawaited(refreshQualities(song));
    if (song == null) return;
    unawaited(StartupCover.save(song.coverUrl));
    unawaited(_loadLyric(song, token));
    if (!isLocalSong(song)) unawaited(_loadChorus(song, token));
  }

  Future<void> _loadLyric(Song song, int token) async {
    try {
      final l = await api.getLyric(mid: song.mid, id: song.id);
      if (token != _token) return;
      lyric = l;
      onChanged();
    } catch (_) {}
  }

  Future<void> _loadChorus(Song song, int token) async {
    try {
      final c = await api.getSongChorus(id: song.id);
      if (token != _token) return;
      chorus = c;
      onChanged();
    } catch (_) {}
  }

  Future<void> refreshQualities(Song? song) async {
    final token = ++_qualitiesToken;
    final online = song != null && !isLocalSong(song);
    qualityOptions = [];
    qualitiesError = null;
    qualitiesLoading = online;
    onChanged();
    if (!online) return;
    try {
      final options = await api.getSongQualities(mid: song.mid);
      if (token != _qualitiesToken) return;
      qualityOptions = options;
    } catch (e) {
      if (token != _qualitiesToken) return;
      qualitiesError = e;
    }
    if (token != _qualitiesToken) return;
    qualitiesLoading = false;
    onChanged();
  }

  /// 当前应高亮的歌词行。
  int lyricIndexAt(Duration pos) {
    final lines = lyric?.lines ?? const [];
    final ms = pos.inMilliseconds;
    var lo = 0, hi = lines.length - 1, ans = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (lines[mid].timeMs <= ms) {
        ans = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return ans;
  }

  /// 之后晚到的结果都丢掉。
  void dispose() {
    ++_token;
    ++_qualitiesToken;
  }
}
