part of 'search_page.dart';

/// 一个分类已经加载的结果；只有和分类对应的列表有内容。
class _Results {
  List<Song> songs = [];
  List<String> lyricSnippets = [];
  List<SingerBrief> singers = [];
  List<AlbumBrief> albums = [];
  List<PlaylistBrief> playlists = [];
  List<VideoBrief> videos = [];
  List<UserBrief> users = [];
  List<List<String>> songTags = [];
  List<SearchDirect> direct = [];
  List<String> related = [];

  /// 综合页第一页的歌曲数；之后翻页来的是放在最下面的“更多单曲”。
  int leadSongs = 0;
  int page = 0;
  int total = 0;
  bool hasMore = true;
  bool loading = false;
  Object? error;

  /// 出错后点了重试、还没出结果；这时继续显示出错插画的重连动画。
  bool retrying = false;

  /// 跟着结果走，切换分类再切回来不会重播入场动画。
  final stagger = EntranceStagger.list();

  int get length =>
      songs.length +
      singers.length +
      albums.length +
      playlists.length +
      videos.length +
      users.length +
      direct.length;

  /// 每次换成新列表：歌曲列表会交给播放队列，不能在原列表上追加。
  void add(SearchResult r) {
    page++;
    total = r.total;
    hasMore = r.hasMore;
    songs = [...songs, ...r.songs];
    lyricSnippets = [...lyricSnippets, ...r.lyricSnippets];
    singers = [...singers, ...r.singers];
    albums = [...albums, ...r.albums];
    playlists = [...playlists, ...r.playlists];
    videos = [...videos, ...r.videos];
    users = [...users, ...r.users];
    songTags = [...songTags, ...r.songTags];
    direct = [...direct, ...r.direct];
    related = [...related, ...r.related];
    if (page == 1) leadSongs = songs.length;
  }
}

/// 当前分类的结果列表，滚到底附近时加载下一页。
class _ResultView extends StatelessWidget {
  const _ResultView({
    required this.results,
    required this.kind,
    required this.keyword,
    required this.scroll,
    required this.onLoadMore,
    required this.onRetry,
    required this.onSelectKind,
    required this.onSearch,
    required this.onPlaySinger,
  });

  final _Results results;
  final SearchKind kind;
  final String keyword;
  final ScrollController scroll;
  final VoidCallback onLoadMore;
  final VoidCallback onRetry;
  final ValueChanged<SearchKind> onSelectKind;
  final ValueChanged<String> onSearch;
  final ValueChanged<String> onPlaySinger;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final r = results;
    if (r.length == 0) {
      if (r.error != null || r.retrying) {
        return ErrorState(
          message: r.error == null
              ? ''
              : l.searchFailed(errorText(l, r.error!)),
          onRetry: onRetry,
          retrying: r.retrying,
        );
      }
      if (r.loading || r.page == 0) {
        return const Center(child: PageLoading());
      }
      return const SearchEmptyState();
    }
    final rows = kind == SearchKind.all ? _allRows(context, l, r) : null;
    final count = rows?.length ?? r.length;
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        // 综合页里横向滚动的歌单不算
        if (n.metrics.axis == Axis.vertical && n.metrics.extentAfter < 400) {
          onLoadMore();
        }
        return false;
      },
      child: CustomScrollView(
        key: ValueKey(kind),
        controller: scroll,
        slivers: [
          SliverList.builder(
            itemCount: count,
            // 结果只往后追加，按序号对得上
            itemBuilder: (context, i) => Entrance(
              delay: r.stagger.delay(i),
              child: rows?[i] ?? _item(context, l, r, i),
            ),
          ),
          // 放在列表外面，新的一页插进来时它还是同一个，才能淡出
          SliverToBoxAdapter(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: _footer(l, r),
            ),
          ),
        ],
      ),
    );
  }

  /// 综合页：直达卡片、单曲、各分类一小段、相关搜索，翻页来的歌放在最后。
  List<Widget> _allRows(BuildContext context, AppLocalizations l, _Results r) {
    final lead = r.leadSongs;
    Widget song(int i) =>
        SongTile(songs: r.songs, index: i, tags: r.songTags[i]);
    return [
      for (final d in r.direct) _directCard(context, l, d),
      if (lead > 0) _moreTitle(context, l, SearchKind.song),
      for (var i = 0; i < lead; i++) song(i),
      if (r.singers.isNotEmpty) _moreTitle(context, l, SearchKind.singer),
      for (final s in r.singers) _singerTile(context, l, s),
      if (r.playlists.isNotEmpty) ...[
        _moreTitle(context, l, SearchKind.playlist),
        _playlistRow(context, l, r.playlists),
      ],
      if (r.albums.isNotEmpty) _moreTitle(context, l, SearchKind.album),
      for (final a in r.albums) AlbumTile(a),
      if (r.videos.isNotEmpty) _moreTitle(context, l, SearchKind.video),
      for (final v in r.videos) VideoTile(v),
      if (r.related.isNotEmpty) ...[
        _sectionTitle(l.searchRelated),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final w in r.related)
                _KeywordChip(w, outlined: true, onTap: () => onSearch(w)),
            ],
          ),
        ),
      ],
      if (r.songs.length > lead) _sectionTitle(l.searchMoreSongs),
      for (var i = lead; i < r.songs.length; i++) song(i),
    ];
  }

  /// 综合页的分段标题，点了切到对应分类。
  Widget _moreTitle(BuildContext context, AppLocalizations l, SearchKind kind) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return InkWell(
      onTap: () => onSelectKind(kind),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 12, 6),
        child: Row(
          children: [
            Expanded(
              child: Text(
                _kindLabel(l, kind),
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Text(l.seeAll, style: TextStyle(fontSize: 12, color: muted)),
            Icon(Icons.chevron_right, size: 16, color: muted),
          ],
        ),
      ),
    );
  }

  Widget _playlistRow(
    BuildContext context,
    AppLocalizations l,
    List<PlaylistBrief> list,
  ) {
    return SizedBox(
      height: 180,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: list.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, i) {
          final p = list[i];
          return SizedBox(
            width: 124,
            child: PlaylistMenuRegion(
              id: p.id,
              child: PlaylistCard(
                title: p.title,
                coverUrl: p.coverUrl,
                badge: p.playCount > BigInt.zero
                    ? '▶ ${formatCount(l, p.playCount.toInt())}'
                    : null,
                onTap: () =>
                    openPage(context, SongListPage.playlist(p.id, p.title)),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _directCard(BuildContext context, AppLocalizations l, SearchDirect d) {
    final scheme = Theme.of(context).colorScheme;
    final singer = d.kind == SearchDirectKind.singer;
    // 歌手卡片的标题是“歌手: 周杰伦”
    final name = singer
        ? d.title.replaceFirst(RegExp(r'^[^:：]*[:：]\s*'), '')
        : d.title;
    final subtitle = [d.tag, d.subtitle].where((x) => x.isNotEmpty).join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Material(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            switch (d.kind) {
              case SearchDirectKind.singer:
                openPage(context, SingerPage.route(d.id, name));
              case SearchDirectKind.playlist:
                openPage(context, SongListPage.playlist(d.id, d.title));
              case SearchDirectKind.album:
                openPage(context, AlbumPage.route(d.id, d.title));
              case SearchDirectKind.video:
                Navigator.of(context).push(MvPage.route(d.id, d.title));
            }
          },
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Cover(d.coverUrl, size: 64, radius: singer ? 32 : 14),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (subtitle.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (singer) ...[
                  const SizedBox(width: 8),
                  _RoundButton(
                    icon: Icons.play_arrow_rounded,
                    tooltip: l.play,
                    size: 44,
                    iconSize: 24,
                    color: scheme.primary,
                    iconColor: scheme.onPrimary,
                    onPressed: () => onPlaySinger(d.id),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _singerTile(BuildContext context, AppLocalizations l, SingerBrief s) =>
      ListTile(
        leading: Cover(s.avatarUrl, size: 52, radius: 26),
        title: Text(
          s.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
        subtitle: Text(l.singerStats(s.songCount, s.albumCount)),
        onTap: () => openPage(context, SingerPage.route(s.mid, s.name)),
      );

  Widget _playlistTile(
    BuildContext context,
    AppLocalizations l,
    PlaylistBrief p,
  ) => PlaylistMenuRegion(
    id: p.id,
    child: ListTile(
      leading: Cover(p.coverUrl, size: 52, radius: 12),
      title: Text(
        p.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        [
          l.songCount(p.songCount),
          if (p.creator.isNotEmpty) p.creator,
          if (p.playCount > BigInt.zero)
            '▶ ${formatCount(l, p.playCount.toInt())}',
        ].join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () => openPage(context, SongListPage.playlist(p.id, p.title)),
    ),
  );

  Widget _footer(AppLocalizations l, _Results r) {
    if (r.error != null) {
      return ListTile(
        key: const ValueKey('error'),
        title: Text(
          l.loadFailed(errorText(l, r.error!)),
          textAlign: TextAlign.center,
        ),
        onTap: onRetry,
      );
    }
    final songs = kind == SearchKind.song || kind == SearchKind.lyric;
    return Padding(
      key: ValueKey(r.loading),
      padding: const EdgeInsets.all(16),
      child: Center(
        child: r.loading
            ? const BouncingDots()
            // 综合页上游不给总数
            : kind == SearchKind.all
            ? null
            : Text(
                songs ? l.searchTotal(r.total) : l.searchTotalItems(r.total),
              ),
      ),
    );
  }

  Widget _item(BuildContext context, AppLocalizations l, _Results r, int i) {
    switch (kind) {
      case SearchKind.all:
        throw StateError('综合页由 _allRows 生成');
      case SearchKind.song:
        return SongTile(songs: r.songs, index: i, tags: r.songTags[i]);
      case SearchKind.lyric:
        return _LyricTile(
          songs: r.songs,
          index: i,
          snippet: r.lyricSnippets[i],
          keyword: keyword,
        );
      case SearchKind.singer:
        return _singerTile(context, l, r.singers[i]);
      case SearchKind.album:
        return AlbumTile(r.albums[i]);
      case SearchKind.playlist:
        return _playlistTile(context, l, r.playlists[i]);
      case SearchKind.video:
        return VideoTile(r.videos[i]);
      case SearchKind.user:
        final u = r.users[i];
        return ListTile(
          leading: Cover(u.avatarUrl, size: 52, radius: 26),
          title: Text(
            u.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            u.description.isNotEmpty
                ? u.description
                // 歌手账号没有歌单标签，不显示“歌单 0”
                : u.playlistCount > 0
                ? l.userBriefStats(
                    formatCount(l, u.fansCount.toInt()),
                    u.playlistCount,
                  )
                : l.userFans(formatCount(l, u.fansCount.toInt())),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          onTap: () => openPage(context, UserPage.route(u.euin, u.name)),
        );
    }
  }

  Widget _sectionTitle(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
    child: Text(
      text,
      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
    ),
  );
}

/// 歌词结果：一张卡片里是歌曲行，下面是命中的歌词，搜的词加亮。
class _LyricTile extends StatelessWidget {
  const _LyricTile({
    required this.songs,
    required this.index,
    required this.snippet,
    required this.keyword,
  });

  final List<Song> songs;
  final int index;
  final String snippet;
  final String keyword;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Material(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SongTile(songs: songs, index: index),
            if (snippet.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                child: Text.rich(
                  _highlight(
                    snippet,
                    keyword,
                    TextStyle(color: scheme.onSurfaceVariant),
                    TextStyle(
                      color: scheme.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, height: 1.5),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
