import 'package:flutter_rust_bridge/flutter_rust_bridge.dart' show Int64List;

import '../src/rust/api/music.dart' as api;
import '../src/rust/api/types.dart';

class RadioSource {
  const RadioSource.guess() : kind = 'guess', seed = const [], id = null;
  const RadioSource.radar(this.seed) : kind = 'radar', id = null;
  const RadioSource.station(this.id) : kind = 'station', seed = const [];
  const RadioSource._(this.kind, this.seed, this.id);

  final String kind;
  final List<int> seed;
  final int? id;

  /// [page] 是已经取过的页数，重启后恢复刷歌模式时接着往后取。
  Future<List<Song>> Function() _fetcher([int page = 0]) {
    return switch (kind) {
      'guess' => api.getGuessYouLike,
      'radar' => () => api.getRadarSongs(
        seed: Int64List.fromList(seed),
        page: ++page,
      ),
      _ => () => api.getRadioSongs(id: id!),
    };
  }
}

/// 电台模式（猜你喜欢、刷歌）下一批一批取歌；普通播放列表时不起作用。
class RadioFeed {
  Future<List<Song>> Function()? _fetch;
  RadioSource? _source;

  /// 已经取过几批，刷歌模式按页取，重启后从下一页接着取。
  int _pages = 0;
  bool _loading = false;

  bool get active => _fetch != null;

  /// 取第一批，取到了才换成这个电台。[first] 是已经预取到的第一批；取不到时抛出异常。
  Future<List<Song>> start(RadioSource source, {List<Song>? first}) async {
    final fetch = source._fetcher();
    first ??= await fetch();
    if (first.isEmpty) throw StateError('radio returned no songs');
    _fetch = fetch;
    _source = source;
    _pages = 1;
    return first;
  }

  void stop() => _fetch = null;

  /// 存进会话；普通播放列表为 null。
  Map<String, Object?>? get session => _fetch == null
      ? null
      : {
          'kind': _source!.kind,
          'seed': _source!.seed,
          'id': _source!.id,
          'pages': _pages,
        };

  void restore(Map<String, dynamic>? session) {
    if (session case {
      'kind': final String kind,
      'seed': final List<dynamic> seed,
      'id': final int? id,
      'pages': final int pages,
    }) {
      _source = RadioSource._(kind, seed.cast<int>(), id);
      _pages = pages;
      _fetch = _source!._fetcher(pages);
    }
  }

  /// 取下一批，跳过已经在 [queue] 里的歌。没开电台、正在取、取失败或取的时候换了电台，都返回空。
  Future<List<Song>> more(List<Song> queue) async {
    final fetch = _fetch;
    if (fetch == null || _loading) return const [];
    _loading = true;
    try {
      final known = {for (final s in queue) s.mid};
      final batch = await fetch();
      if (_fetch != fetch) return const [];
      _pages++;
      return batch.where((s) => known.add(s.mid)).toList();
    } catch (_) {
      return const [];
    } finally {
      _loading = false;
    }
  }
}
