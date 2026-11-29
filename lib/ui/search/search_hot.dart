part of 'search_page.dart';

/// 没有关键词时：最近搜索、推荐词和热搜榜。
class _HotView extends StatelessWidget {
  const _HotView({
    required this.hot,
    required this.hotError,
    required this.board,
    required this.history,
    required this.scroll,
    required this.onBoard,
    required this.onSearch,
    required this.onClearHistory,
  });

  final HotSearch? hot;
  final Object? hotError;
  final int board;
  final List<String> history;
  final ScrollController scroll;
  final ValueChanged<int> onBoard;
  final ValueChanged<String> onSearch;
  final VoidCallback onClearHistory;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final hot = this.hot;
    final scheme = Theme.of(context).colorScheme;
    final board = hot == null || hot.boards.isEmpty
        ? null
        : hot.boards[this.board.clamp(0, hot.boards.length - 1)];
    return ListView(
      controller: scroll,
      // 自己指定 padding 会盖掉 ListView 自动加的底部留白，要把玻璃条的高度算进去
      padding: EdgeInsets.only(
        bottom: MediaQuery.paddingOf(context).bottom + 16,
      ),
      children: [
        if (history.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
            child: Row(
              children: [
                Expanded(child: _label(context, l.searchHistory)),
                IconButton(
                  tooltip: l.searchHistoryClear,
                  iconSize: 18,
                  color: scheme.onSurfaceVariant,
                  onPressed: onClearHistory,
                  icon: const Icon(Icons.delete_outline_rounded),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _HistoryChips(history, onTap: onSearch),
          ),
        ],
        if (hot == null)
          Padding(
            padding: const EdgeInsets.only(top: 120),
            // 热搜加载失败时退回原来的提示，不影响搜索
            child: hotError != null
                ? Center(child: Text(l.searchPrompt))
                : const PageLoading(),
          ),
        if (hot != null && hot.recommended.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 12),
            child: _label(context, l.searchRecommended),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final k in hot.recommended.take(12))
                  _KeywordChip(
                    k.title,
                    outlined: true,
                    onTap: () => onSearch(k.query),
                  ),
              ],
            ),
          ),
        ],
        if (hot != null && board != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 28, 16, 8),
            child: SlidingSegments(
              labels: [for (final b in hot.boards) b.name],
              selected: hot.boards.indexOf(board),
              onSelect: onBoard,
            ),
          ),
        for (final (i, k) in (board?.keywords ?? const <HotKeyword>[]).indexed)
          InkWell(
            onTap: () => onSearch(k.query),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SizedBox(
                height: 46,
                child: Row(
                  children: [
                    SizedBox(
                      width: 22,
                      child: Text(
                        '${i + 1}',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                          color: i < 3
                              ? scheme.onSurface
                              : scheme.onSurfaceVariant.withValues(alpha: 0.6),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    // 标题最多占 3/4、说明最多 1/4 并靠右，窗口再窄也只是省略
                    Flexible(
                      flex: 3,
                      fit: FlexFit.tight,
                      child: Text(
                        k.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 15),
                      ),
                    ),
                    if (k.description.isNotEmpty)
                      Flexible(
                        child: Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: Text(
                            k.description,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.end,
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _label(BuildContext context, String text) => Text(
    text,
    style: TextStyle(
      fontSize: 13,
      letterSpacing: 0.5,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}
