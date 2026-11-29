part of 'search_page.dart';

/// 正在输入时的联想列表；歌手是一张卡片，其余是一行关键词。
class _SuggestionList extends StatelessWidget {
  const _SuggestionList({
    required this.suggestions,
    required this.query,
    required this.scroll,
    required this.onSearch,
  });

  final List<SearchSuggestion> suggestions;
  final String query;
  final ScrollController scroll;
  final ValueChanged<String> onSearch;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      controller: scroll,
      padding: EdgeInsets.only(
        top: 8,
        bottom: MediaQuery.paddingOf(context).bottom + 16,
      ),
      children: [
        for (final s in suggestions)
          if (s.kind == SuggestionKind.singer)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Material(
                color: scheme.surfaceContainer,
                borderRadius: BorderRadius.circular(20),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () =>
                      openPage(context, SingerPage.route(s.mid, s.title)),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        Cover(s.coverUrl, size: 52, radius: 26),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                s.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                l.searchKindSinger,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          Icons.chevron_right,
                          color: scheme.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            )
          else
            InkWell(
              onTap: () => onSearch(s.title),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 16, 0),
                child: SizedBox(
                  height: 52,
                  child: Row(
                    children: [
                      Icon(
                        Icons.search,
                        size: 18,
                        color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Text.rich(
                          _highlight(
                            s.title,
                            query,
                            TextStyle(color: scheme.onSurfaceVariant),
                            TextStyle(
                              color: scheme.onSurface,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 15),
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
}

/// [text] 里第一次出现的 [keyword]（不分大小写）用 [hit]，其余用 [base]。
TextSpan _highlight(
  String text,
  String keyword,
  TextStyle base,
  TextStyle hit,
) {
  final at = keyword.isEmpty
      ? -1
      : text.toLowerCase().indexOf(keyword.toLowerCase());
  if (at < 0) return TextSpan(text: text, style: base);
  final end = at + keyword.length;
  return TextSpan(
    style: base,
    children: [
      TextSpan(text: text.substring(0, at)),
      TextSpan(text: text.substring(at, end), style: hit),
      TextSpan(text: text.substring(end)),
    ],
  );
}
