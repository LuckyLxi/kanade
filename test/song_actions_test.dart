import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanade/download/download_controller.dart';
import 'package:kanade/l10n/app_localizations.dart';
import 'package:kanade/l10n/localizations_delegates.dart';
import 'package:kanade/library/library_controller.dart';
import 'package:kanade/player/player_controller.dart';
import 'package:kanade/src/rust/api/types.dart';
import 'package:kanade/src/rust/frb_generated.dart';
import 'package:kanade/ui/bar_footer.dart';
import 'package:kanade/ui/kanade_dialog.dart';
import 'package:kanade/ui/mv_page.dart';
import 'package:kanade/ui/sheet.dart';
import 'package:kanade/ui/song_list_page.dart';
import 'package:kanade/ui/song_select_page.dart';
import 'package:kanade/ui/song_tile.dart';
import 'package:provider/provider.dart';

class _Api implements RustLibApi {
  final mvRequests = <String>[];
  final similarRequests = <int>[];
  Future<List<Song>> Function() similar = () async => [_song()];

  @override
  Future<MvDetail> crateApiMusicGetMvDetail({required String vid}) {
    mvRequests.add(vid);
    return Completer<MvDetail>().future;
  }

  @override
  Future<List<Song>> crateApiMusicGetSimilarSongs({required int songId}) {
    similarRequests.add(songId);
    return similar();
  }

  @override
  Future<int> crateApiMusicGetSongCommentCount({required int id}) async => 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Downloads extends ChangeNotifier implements DownloadController {
  DownloadItem? done;
  final removed = <String>[];

  @override
  DownloadItem? item(String mid) => done?.song.mid == mid ? done : null;

  @override
  ValueListenable<DownloadItem> live(DownloadItem d) => ValueNotifier(d);

  @override
  Future<void> remove(String mid) async {
    removed.add(mid);
    done = null;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Library extends ChangeNotifier implements LibraryController {
  @override
  bool isLiked(Song song) => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Player extends ChangeNotifier implements PlayerController {
  @override
  Song? get current => null;

  @override
  bool get playing => false;

  List<Song>? played;
  int? start;

  @override
  Future<void> playList(
    List<Song> songs,
    int? start, {
    bool picked = true,
    bool liked = false,
  }) async {
    played = songs;
    this.start = start;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Song _song({String vid = 'video-vid', String coverUrl = ''}) => Song(
  id: 667137632,
  mid: 'song-mid',
  name: 'Turning Around',
  singers: const [],
  albumMid: '',
  albumName: '',
  durationSecs: 247,
  mediaMid: 'song-mid',
  coverUrl: coverUrl,
  vip: false,
  hasHq: false,
  hasFlac: false,
  mvVid: vid,
);

/// 代替播放条底下那一排（多选页的操作按钮）。和播放条一样等下一帧再重建：
/// 多选页关掉时是在拆树的途中清掉它的。
class _Footer extends StatefulWidget {
  const _Footer();

  @override
  State<_Footer> createState() => _FooterState();
}

class _FooterState extends State<_Footer> {
  void _refresh() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) setState(() {});
  });

  @override
  void initState() {
    super.initState();
    BarFooter.current.addListener(_refresh);
  }

  @override
  void dispose() {
    BarFooter.current.removeListener(_refresh);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final footer = BarFooter.current.value;
    if (footer == null) return const SizedBox.shrink();
    return Material(
      child: SizedBox(height: BarFooter.height, child: footer.builder(context)),
    );
  }
}

Future<_Player> _show(
  WidgetTester tester,
  Song song, {
  double dpr = 1,
  _Downloads? downloads,
}) async {
  tester.view.physicalSize = const Size(430, 900) * dpr;
  tester.view.devicePixelRatio = dpr;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final player = _Player();
  final library = _Library();
  addTearDown(player.dispose);
  addTearDown(library.dispose);
  downloads ??= _Downloads();
  addTearDown(downloads.dispose);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<PlayerController>.value(value: player),
        ChangeNotifierProvider<LibraryController>.value(value: library),
        ChangeNotifierProvider<DownloadController>.value(value: downloads),
      ],
      child: MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => Column(
          children: [
            Expanded(child: child!),
            const _Footer(),
          ],
        ),
        home: Scaffold(body: SongTile(songs: [song], index: 0)),
      ),
    ),
  );
  return player;
}

Future<void> _more(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.more_vert).first);
  await tester.pumpAndSettle();
}

void main() {
  final api = _Api();
  setUpAll(() => RustLib.initMock(api: api));
  setUp(() {
    api.mvRequests.clear();
    api.similarRequests.clear();
    api.similar = () async => [_song()];
  });

  testWidgets('Android song rows decode QQ square covers at physical size', (
    tester,
  ) async {
    await _show(
      tester,
      _song(
        coverUrl: 'https://y.gtimg.cn/music/photo_new/T002R300x300M000test.jpg',
      ),
      dpr: 3.5,
    );
    final image = tester.widget<Image>(find.byType(Image));
    expect(image.width, 48);
    expect(image.height, 48);
    expect(
      image.image,
      isA<ResizeImage>().having((provider) => provider.width, 'width', 168),
    );
  }, variant: const TargetPlatformVariant({TargetPlatform.android}));

  for (final longPress in [false, true]) {
    testWidgets(
      '${longPress ? 'long press' : 'more button'} opens MV with the song VID',
      (tester) async {
        await _show(tester, _song());
        if (longPress) {
          await tester.longPress(find.byType(SongTile));
          await tester.pumpAndSettle();
        } else {
          await _more(tester);
        }
        expect(find.text('观看 MV'), findsOneWidget);
        expect(find.text('查找相似歌曲'), findsOneWidget);
        expect(api.mvRequests, isEmpty);
        expect(api.similarRequests, isEmpty);
        await tester.tap(find.text('观看 MV'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(SheetHeader), findsNothing);
        expect(tester.widget<MvPage>(find.byType(MvPage)).vid, 'video-vid');
        expect(api.mvRequests, ['video-vid']);
      },
    );
  }

  testWidgets(
    'song without VID offers similar songs and the returned list is playable',
    (tester) async {
      final player = await _show(tester, _song(vid: ''));
      await _more(tester);
      expect(find.text('观看 MV'), findsNothing);
      await tester.tap(find.text('查找相似歌曲'));
      await tester.pumpAndSettle();
      expect(find.byType(SheetHeader), findsNothing);
      expect(find.byType(SongListPage), findsOneWidget);
      expect(api.similarRequests, [667137632]);
      final tile = find.descendant(
        of: find.byType(SongListPage),
        matching: find.byType(SongTile),
      );
      expect(tile, findsOneWidget);
      await tester.tap(tile);
      expect(player.played!.single.mid, 'song-mid');
      expect(player.start, 0);
    },
  );

  testWidgets('similar songs show an error and retry the same song', (
    tester,
  ) async {
    api.similar = () async => throw StateError('rejected');
    await _show(tester, _song());
    await _more(tester);
    await tester.tap(find.text('查找相似歌曲'));
    await tester.pumpAndSettle();
    expect(find.text('重试'), findsOneWidget);
    api.similar = () async => [_song()];
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(api.similarRequests, [667137632, 667137632]);
    expect(find.byType(SongTile), findsOneWidget);
  });

  testWidgets('empty similar songs cannot start playback', (tester) async {
    api.similar = () async => [];
    final player = await _show(tester, _song());
    await _more(tester);
    await tester.tap(find.text('查找相似歌曲'));
    await tester.pumpAndSettle();
    expect(find.byType(SongTile), findsNothing);
    for (final icon in [Icons.play_arrow_rounded, Icons.shuffle_rounded]) {
      final play = find.descendant(
        of: find.byType(SongListPage),
        matching: find.widgetWithIcon(IconButton, icon),
      );
      expect(play, findsOneWidget);
      expect(tester.widget<IconButton>(play).onPressed, isNull);
      await tester.tap(play);
      await tester.pump();
    }
    expect(player.played, isNull);
  });

  testWidgets('downloaded song can be deleted after confirming', (
    tester,
  ) async {
    final song = _song();
    final downloads = _Downloads()
      ..done = DownloadItem(
        song: song,
        quality: Quality.high,
        state: DownloadState.done,
        received: BigInt.one,
        total: BigInt.one,
        file: 'x.mp3',
      );
    await _show(tester, song, downloads: downloads);
    await _more(tester);
    await tester.tap(find.text('删除歌曲'));
    await tester.pumpAndSettle();
    expect(find.text('删除「Turning Around」下载的歌曲文件和歌词？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(downloads.removed, isEmpty);

    await _more(tester);
    await tester.tap(find.text('删除歌曲'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(downloads.removed, ['song-mid']);
    await _more(tester);
    expect(find.text('删除歌曲'), findsNothing);
  });

  testWidgets('cancelling an unfinished download asks first', (tester) async {
    final song = _song();
    final downloads = _Downloads()
      ..done = DownloadItem(
        song: song,
        quality: Quality.high,
        state: DownloadState.running,
        received: BigInt.one,
        total: BigInt.two,
        file: '',
      );
    await _show(tester, song, downloads: downloads);
    Future<void> cancel() async {
      await _more(tester);
      expect(find.text('删除歌曲'), findsNothing);
      await tester.tap(find.text('下载中'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消下载'));
      await tester.pumpAndSettle();
      expect(find.text('取消下载「Turning Around」？已经下了的部分会删掉。'), findsOneWidget);
    }

    await cancel();
    await tester.tap(find.text('不取消'));
    await tester.pumpAndSettle();
    expect(downloads.removed, isEmpty);

    await cancel();
    await tester.tap(find.widgetWithText(KanadeDialogAction, '取消下载'));
    await tester.pumpAndSettle();
    expect(downloads.removed, ['song-mid']);
  });

  testWidgets('multi-select plays the picked songs and closes', (tester) async {
    api.similar = () async => [_song(), _song()];
    final player = await _show(tester, _song());
    await _more(tester);
    await tester.tap(find.text('查找相似歌曲'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithIcon(IconButton, Icons.checklist_rounded));
    await tester.pumpAndSettle();
    expect(find.byType(SongSelectPage), findsOneWidget);
    // 数字单独滚动，“已选 N 首”拆成了三段
    expect(find.text('已选 '), findsOneWidget);
    expect(find.text('0'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.done_all_rounded));
    await tester.pumpAndSettle();
    expect(find.text('0'), findsNothing);
    expect(find.text('2'), findsOneWidget);
    await tester.tap(find.text('下一首播放'));
    await tester.pumpAndSettle();
    // 选了不止一首，先确认
    await tester.tap(find.widgetWithText(KanadeDialogAction, '下一首播放'));
    await tester.pumpAndSettle();
    expect(player.played, hasLength(2));
    expect(find.byType(SongSelectPage), findsNothing);
  });
}
