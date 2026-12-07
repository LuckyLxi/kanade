import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/l10n_ext.dart';
import '../../player/player_controller.dart';
import '../../src/rust/api/music.dart' as api;
import '../../src/rust/api/types.dart';
import '../album_page.dart';
import '../kanade_dialog.dart';
import '../keyed_route.dart';
import '../mv_page.dart';
import '../playlist_actions.dart';
import '../recognize_sheet.dart';
import '../video_tile.dart';
import '../singer_page.dart';
import '../sliding_segments.dart';
import '../smooth_scroll.dart';
import '../song_list_page.dart';
import '../toast.dart';
import '../user_page.dart';
import '../song_tile.dart';
import '../state_illustration.dart';
import '../widgets.dart';

part 'search_hot.dart';
part 'search_results.dart';
part 'search_suggestions.dart';
part 'search_widgets.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  static const _pageSize = 30;
  static const _historyKey = 'search_history';
  static const _historyMax = 20;

  final _controller = TextEditingController();
  final _hotScroll = SmoothScrollController();
  final _suggestScroll = SmoothScrollController();
  final _scrolls = {
    for (final k in SearchKind.values) k: SmoothScrollController(),
  };
  String _keyword = '';
  SearchKind _kind = SearchKind.all;
  final _results = <SearchKind, _Results>{};

  HotSearch? _hot;
  Object? _hotError;
  int _board = 0;
  List<String> _history = _readHistory();

  /// 正在输入（还没回车）时显示联想，而不是上一次的搜索结果。
  bool _typing = false;
  List<SearchSuggestion> _suggestions = [];
  Timer? _debounce;

  _Results get _current => _results.putIfAbsent(_kind, _Results.new);

  static List<String> _readHistory() {
    final raw = api.getPref(key: _historyKey);
    if (raw == null) return [];
    return (jsonDecode(raw) as List).cast<String>();
  }

  void _saveHistory(List<String> history) {
    setState(() => _history = history);
    api.setPref(key: _historyKey, value: jsonEncode(history));
  }

  Future<void> _clearHistory() async {
    final l = AppLocalizations.of(context);
    final ok = await showKanadeDialog<bool>(
      context,
      builder: (context) => KanadeDialog(
        icon: Icons.delete_outline_rounded,
        title: l.searchHistoryClearConfirm,
        actions: [
          KanadeDialogAction(
            label: l.clear,
            primary: true,
            onPressed: () => Navigator.of(context).pop(true),
          ),
          KanadeDialogAction(
            label: l.cancel,
            onPressed: () => Navigator.of(context).pop(false),
          ),
        ],
      ),
    );
    if (ok == true && mounted) _saveHistory([]);
  }

  @override
  void initState() {
    super.initState();
    _loadHot();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _hotScroll.dispose();
    _suggestScroll.dispose();
    for (final c in _scrolls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadHot() async {
    try {
      final hot = await api.getHotSearch();
      if (mounted) setState(() => _hot = hot);
    } catch (e) {
      if (mounted) setState(() => _hotError = e);
    }
  }

  void _onChanged(String text) {
    _debounce?.cancel();
    setState(() {
      _typing = true;
      if (text.trim().isEmpty) _suggestions = [];
    });
    final query = text.trim();
    if (query.isEmpty) return;
    _debounce = Timer(const Duration(milliseconds: 250), () async {
      try {
        final list = await api.getSearchSuggestions(query: query);
        // 只保留和输入框当前内容对应的结果，丢弃过期的请求
        if (mounted && _typing && _controller.text.trim() == query) {
          setState(() => _suggestions = list);
        }
      } catch (_) {
        // 联想失败不影响直接回车搜索
      }
    });
  }

  void _clear() {
    _debounce?.cancel();
    setState(() {
      _controller.clear();
      _typing = false;
      _suggestions = [];
      _keyword = '';
      _results.clear();
    });
  }

  bool get _showingSuggestions => _typing && _controller.text.trim().isNotEmpty;

  /// 返回键：联想退回上次的结果，结果退回热搜。
  void _back() {
    if (_showingSuggestions && _keyword.isNotEmpty) {
      _debounce?.cancel();
      FocusManager.instance.primaryFocus?.unfocus();
      setState(() {
        _controller.text = _keyword;
        _typing = false;
        _suggestions = [];
      });
    } else {
      _clear();
    }
  }

  /// 点联想或热搜词：填进输入框并直接搜索。
  void _searchFor(String keyword) {
    _controller.text = keyword;
    _search(keyword);
  }

  /// 换关键词时保留当前分类，和官方客户端一样。
  Future<void> _search(String keyword) async {
    keyword = keyword.trim();
    if (keyword.isEmpty) return;
    _debounce?.cancel();
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _typing = false;
      _keyword = keyword;
      _results.clear();
    });
    _saveHistory(
      [
        keyword,
        ..._history.where((h) => h != keyword),
      ].take(_historyMax).toList(),
    );
    await _loadMore();
  }

  void _selectKind(SearchKind kind) {
    if (kind == _kind) return;
    setState(() => _kind = kind);
    if (_current.page == 0) _loadMore();
  }

  Future<void> _loadMore() async {
    final kind = _kind;
    final r = _current;
    if (r.loading || _keyword.isEmpty || !r.hasMore || r.error != null) return;
    final keyword = _keyword;
    setState(() => r.loading = true);
    try {
      final page = await api.search(
        keyword: keyword,
        kind: kind,
        page: r.page + 1,
        pageSize: _pageSize,
      );
      // 等待期间换了关键词，这份结果已经被清掉了
      if (!mounted || keyword != _keyword || _results[kind] != r) return;
      setState(() => r.add(page));
    } catch (e) {
      if (mounted) setState(() => r.error = e);
    } finally {
      if (mounted) {
        setState(() {
          r.loading = false;
          r.retrying = false;
        });
      }
    }
  }

  void _retry() {
    setState(() {
      _current.error = null;
      _current.retrying = true;
    });
    _loadMore();
  }

  Future<void> _playSinger(String mid) async {
    final l = AppLocalizations.of(context);
    final player = context.read<PlayerController>();
    try {
      final songs = await api.getSingerSongs(mid: mid, begin: 0, num: 50);
      if (songs.isNotEmpty) await player.playList(songs, 0, picked: false);
    } catch (e) {
      if (mounted) {
        showToast(
          context,
          l.loadFailed(errorText(l, e)),
          kind: ToastKind.error,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return PopScope(
      canPop: !_showingSuggestions && _keyword.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        appBar: AppBar(
          toolbarHeight: 64,
          titleSpacing: 16,
          title: Row(
            children: [
              Expanded(
                child: SearchBar(
                  controller: _controller,
                  hintText: l.searchHint,
                  leading: Icon(Icons.search, color: scheme.onSurfaceVariant),
                  elevation: const WidgetStatePropertyAll(0),
                  backgroundColor: WidgetStatePropertyAll(
                    scheme.surfaceContainerHigh,
                  ),
                  side: WidgetStateProperty.resolveWith(
                    (states) => states.contains(WidgetState.focused)
                        ? BorderSide(color: scheme.outline)
                        : BorderSide.none,
                  ),
                  constraints: const BoxConstraints(minHeight: 48),
                  padding: const WidgetStatePropertyAll(
                    EdgeInsetsDirectional.only(start: 16, end: 6),
                  ),
                  textStyle: const WidgetStatePropertyAll(
                    TextStyle(fontSize: 15),
                  ),
                  onSubmitted: _search,
                  trailing: [
                    if (_controller.text.isNotEmpty)
                      _RoundButton(
                        icon: Icons.close_rounded,
                        size: 36,
                        iconSize: 16,
                        color: scheme.surfaceContainerHighest,
                        onPressed: _clear,
                      ),
                  ],
                  onChanged: _onChanged,
                ),
              ),
              if (_controller.text.isEmpty) ...[
                const SizedBox(width: 10),
                _RoundButton(
                  icon: Icons.mic_none_rounded,
                  tooltip: l.recognizeSong,
                  size: 48,
                  iconSize: 22,
                  color: scheme.surfaceContainerHigh,
                  onPressed: () => showRecognizeSheet(context),
                ),
              ],
            ],
          ),
        ),
        body: _body(l),
      ),
    );
  }

  Widget _body(AppLocalizations l) {
    if (_showingSuggestions) {
      return _SuggestionList(
        suggestions: _suggestions,
        query: _controller.text.trim(),
        scroll: _suggestScroll,
        onSearch: _searchFor,
      );
    }
    if (_keyword.isEmpty) {
      return _HotView(
        hot: _hot,
        hotError: _hotError,
        board: _board,
        history: _history,
        scroll: _hotScroll,
        onBoard: (i) => setState(() => _board = i),
        onSearch: _searchFor,
        onClearHistory: _clearHistory,
      );
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: SlidingSegments(
            labels: [for (final k in SearchKind.values) _kindLabel(l, k)],
            selected: _kind.index,
            onSelect: (i) => _selectKind(SearchKind.values[i]),
          ),
        ),
        Expanded(
          child: _ResultView(
            results: _current,
            kind: _kind,
            keyword: _keyword,
            scroll: _scrolls[_kind]!,
            onLoadMore: _loadMore,
            onRetry: _retry,
            onSelectKind: _selectKind,
            onSearch: _searchFor,
            onPlaySinger: _playSinger,
          ),
        ),
      ],
    );
  }
}

String _kindLabel(AppLocalizations l, SearchKind kind) => switch (kind) {
  SearchKind.all => l.searchKindAll,
  SearchKind.song => l.searchKindSong,
  SearchKind.singer => l.searchKindSinger,
  SearchKind.album => l.searchKindAlbum,
  SearchKind.playlist => l.searchKindPlaylist,
  SearchKind.video => l.searchKindVideo,
  SearchKind.lyric => l.searchKindLyric,
  SearchKind.user => l.searchKindUser,
};
