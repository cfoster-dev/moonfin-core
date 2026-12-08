import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mocktail/mocktail.dart';
import 'package:moonfin/data/models/aggregated_item.dart';
import 'package:moonfin/data/models/home_row.dart';
import 'package:moonfin/data/repositories/item_mutation_repository.dart';
import 'package:moonfin/data/repositories/mdblist_repository.dart';
import 'package:moonfin/data/repositories/tmdb_repository.dart';
import 'package:moonfin/data/repositories/user_views_repository.dart';
import 'package:moonfin/data/services/home_row_cache_store.dart';
import 'package:moonfin/data/viewmodels/item_detail_view_model.dart';
import 'package:moonfin/gwyn/gwyn_catalog_rules.dart';
import 'package:moonfin/gwyn/gwyn_hub_screen.dart';
import 'package:moonfin/gwyn/gwyn_resilience_cache_store.dart';
import 'package:server_core/server_core.dart';

class _FakeImageApi extends Fake implements ImageApi {
  @override
  String getPrimaryImageUrl(String itemId, {int? maxWidth, int? maxHeight, int? quality, String? tag}) =>
      '';

  @override
  String getThumbImageUrl(String itemId, {int? maxWidth, int? maxHeight, int? quality, String? tag}) =>
      '';
}

class _FakeItemsApi extends Fake implements ItemsApi {
  Future<Map<String, dynamic>> Function({
    String? parentId,
    List<String>? ids,
    String? sortBy,
    String? sortOrder,
    int? limit,
  })? onGetItems;

  Future<Map<String, dynamic>> Function(String itemId, {String? mediaSourceId})?
      onGetItem;

  @override
  Future<Map<String, dynamic>> getItems({
    bool? serverWide,
    String? parentId,
    List<String>? ids,
    List<String>? includeItemTypes,
    List<String>? excludeItemTypes,
    String? sortBy,
    String? sortOrder,
    int? startIndex,
    int? limit,
    bool? recursive,
    String? searchTerm,
    String? fields,
    List<String>? personIds,
    List<String>? artistIds,
    List<String>? filters,
    List<String>? seriesStatus,
    String? nameStartsWith,
    String? nameLessThan,
    List<String>? genreIds,
    List<String>? genres,
    bool? isFavorite,
    bool? collapseBoxSetItems,
    bool? enableTotalRecordCount,
    String? enableImageTypes,
    int? imageTypeLimit,
    List<String>? tags,
    List<String>? studios,
    DateTime? minPremiereDate,
    String? maxOfficialRating,
    bool? hasParentalRating,
    String? anyProviderIdEquals,
    List<String>? officialRatings,
    List<int>? years,
    List<String>? videoTypes,
    List<String>? audioLanguages,
    List<String>? subtitleLanguages,
    bool? hasSubtitles,
    bool? hasTrailer,
    bool? hasSpecialFeature,
    bool? hasThemeSong,
    bool? hasThemeVideo,
    bool? isHd,
    bool? is4K,
    bool? is3D,
    bool? enableUserData,
  }) async {
    final cb = onGetItems;
    if (cb != null) {
      return cb(
        parentId: parentId,
        ids: ids,
        sortBy: sortBy,
        sortOrder: sortOrder,
        limit: limit,
      );
    }
    throw const SocketException('Server unreachable');
  }

  @override
  Future<Map<String, dynamic>> getItem(
    String itemId, {
    String? mediaSourceId,
    String? fields,
  }) async {
    final cb = onGetItem;
    if (cb != null) {
      return cb(itemId, mediaSourceId: mediaSourceId);
    }
    throw const SocketException('Server unreachable');
  }
}

class _FakeClient extends Fake implements MediaServerClient {
  @override
  final String baseUrl;

  @override
  final String? userId;

  @override
  final _FakeItemsApi itemsApi = _FakeItemsApi();

  @override
  final ImageApi imageApi = _FakeImageApi();

  _FakeClient({required this.baseUrl, required this.userId});
}

class _FakeMutations extends Fake implements ItemMutationRepository {}

class _FakeMdbListRepo extends Fake implements MdbListRepository {}

class _FakeTmdbRepo extends Fake implements TmdbRepository {}

AggregatedItem _makeFolder(String id, String name, {int childCount = 6}) =>
    AggregatedItem(
      id: id,
      serverId: 'srv-1',
      rawData: {
        'Id': id,
        'Name': name,
        'Type': 'Folder',
        'ChildCount': childCount,
      },
    );

AggregatedItem _makeMovie(String id, String name, {double rating = 8.4}) =>
    AggregatedItem(
      id: id,
      serverId: 'srv-1',
      rawData: {
        'Id': id,
        'Name': name,
        'Type': 'Movie',
        'CommunityRating': rating,
        'Overview': 'Overview for $name',
      },
    );

Future<void> _pumpRealIo(WidgetTester tester, [int ms = 120]) async {
  await tester.pump();
  await tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
  await tester.pump();
}

void main() {
  late Directory tempDir;
  late GwynResilienceCacheStore cacheStore;
  late HomeRowCacheStore homeCacheStore;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('gwyn_r4_test_');
    cacheStore = GwynResilienceCacheStore(directoryProvider: () async => tempDir);
    homeCacheStore = HomeRowCacheStore(directoryProvider: () async => tempDir);
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets(
    'R4 Test 1: Warm cache + server unreachable renders Home & Hub last-good in full',
    (tester) async {
      final chrisHomeKey = 'srv-1|chris|sections';
      final chrisRows = [
        HomeRow(
          id: 'gwyn_trending_movies',
          title: 'Trending Movies',
          items: [
            _makeMovie('m1', 'Baraka'),
            _makeMovie('m2', 'Samsara'),
          ],
          rowType: HomeRowType.latestMedia,
        ),
      ];
      await tester.runAsync(() async {
        await homeCacheStore.write(chrisHomeKey, chrisRows);
        final restoredHome = await homeCacheStore.read(chrisHomeKey);
        expect(restoredHome, isNotNull);
        expect(restoredHome!.single.items.map((e) => e.name), ['Baraka', 'Samsara']);

        final folder = _makeFolder('f_trending', 'Trending Movies');
        await cacheStore.writeHub(
          serverId: 'srv-1',
          userId: 'chris',
          libraryId: 'lib_docs',
          snapshot: GwynHubCacheSnapshot(
            title: 'Collections',
            topFolders: [folder],
            childrenByKey: {
              'f_trending:SortName:Ascending:40': [
                _makeMovie('m1', 'Baraka'),
                _makeMovie('m2', 'Samsara'),
                _makeMovie('m3', 'Chronos'),
                _makeMovie('m4', 'Koyaanisqatsi'),
                _makeMovie('m5', 'Powaqqatsi'),
              ],
            },
          ),
        );
      });

      final client = _FakeClient(baseUrl: 'srv-1', userId: 'chris');
      await tester.pumpWidget(
        MaterialApp(
          home: GwynHubScreen(
            libraryId: 'lib_docs',
            serverId: 'srv-1',
            libraryName: 'Collections',
            userId: 'chris',
            client: client,
            cacheStore: cacheStore,
            showNavigationChrome: false,
          ),
        ),
      );
      await _pumpRealIo(tester);

      expect(find.text('Trending Movies'), findsWidgets);
      expect(find.textContaining('Failed to load'), findsNothing);
    },
  );

  testWidgets(
    'R4 Test 2: Server returns empty rows for hub with cached rows -> rendered rows unchanged',
    (tester) async {
      final folder = _makeFolder('f_trending', 'Trending Movies');
      await tester.runAsync(() async {
        await cacheStore.writeHub(
          serverId: 'srv-1',
          userId: 'chris',
          libraryId: 'lib_docs',
          snapshot: GwynHubCacheSnapshot(
            title: 'Collections',
            topFolders: [folder],
            childrenByKey: {
              'f_trending:SortName:Ascending:40': [
                _makeMovie('m1', 'Baraka'),
                _makeMovie('m2', 'Samsara'),
                _makeMovie('m3', 'Chronos'),
                _makeMovie('m4', 'Koyaanisqatsi'),
                _makeMovie('m5', 'Powaqqatsi'),
              ],
            },
          ),
        );
        await homeCacheStore.write('srv-1|chris|sections', [
          HomeRow(
            id: 'gwyn_trending_movies',
            title: 'Trending Movies',
            items: [_makeMovie('m1', 'Baraka')],
            rowType: HomeRowType.latestMedia,
          ),
        ]);
        await homeCacheStore.write('srv-1|chris|sections', const []);
        expect((await homeCacheStore.read('srv-1|chris|sections'))!.single.items.length, 1);
      });

      final client = _FakeClient(baseUrl: 'srv-1', userId: 'chris');
      client.itemsApi.onGetItems = ({parentId, ids, sortBy, sortOrder, limit}) async =>
          {'Items': <Map<String, dynamic>>[]};

      await tester.pumpWidget(
        MaterialApp(
          home: GwynHubScreen(
            libraryId: 'lib_docs',
            serverId: 'srv-1',
            libraryName: 'Collections',
            userId: 'chris',
            client: client,
            cacheStore: cacheStore,
            showNavigationChrome: false,
          ),
        ),
      );
      await _pumpRealIo(tester);

      expect(find.text('Trending Movies'), findsWidgets);
      final persisted = await tester.runAsync(
        () => cacheStore.readHub(
          serverId: 'srv-1',
          userId: 'chris',
          libraryId: 'lib_docs',
        ),
      );
      expect(persisted?.topFolders.length, 1);
    },
  );

  testWidgets(
    'R4 Test 3: Server returns a row at <50% of last-good count -> last-good row kept',
    (tester) async {
      expect(gwynPassesRowCountGuard(lastGoodCount: 10, freshCount: 4), isFalse);
      expect(gwynPassesRowCountGuard(lastGoodCount: 10, freshCount: 5), isTrue);
      expect(gwynPassesRowCountGuard(lastGoodCount: 5, freshCount: 0), isFalse);

      final folder = _makeFolder('f_trending', 'Trending Movies');
      await tester.runAsync(
        () => cacheStore.writeHub(
          serverId: 'srv-1',
          userId: 'chris',
          libraryId: 'lib_docs',
          snapshot: GwynHubCacheSnapshot(
            title: 'Collections',
            topFolders: [folder],
            childrenByKey: {
              'f_trending:SortName:Ascending:40': [
                for (int i = 1; i <= 10; i++) _makeMovie('m$i', 'Movie $i'),
              ],
            },
          ),
        ),
      );

      final client = _FakeClient(baseUrl: 'srv-1', userId: 'chris');
      client.itemsApi.onGetItems = ({parentId, ids, sortBy, sortOrder, limit}) async {
        if (parentId == 'lib_docs') {
          return {
            'Items': [folder.rawData],
          };
        }
        return {
          'Items': [
            _makeMovie('m1', 'Degraded 1').rawData,
            _makeMovie('m2', 'Degraded 2').rawData,
          ],
        };
      };

      await tester.pumpWidget(
        MaterialApp(
          home: GwynHubScreen(
            libraryId: 'lib_docs',
            serverId: 'srv-1',
            libraryName: 'Collections',
            userId: 'chris',
            client: client,
            cacheStore: cacheStore,
            showNavigationChrome: false,
          ),
        ),
      );
      await _pumpRealIo(tester);

      final persisted = await tester.runAsync(
        () => cacheStore.readHub(
          serverId: 'srv-1',
          userId: 'chris',
          libraryId: 'lib_docs',
        ),
      );
      final kids = persisted!.childrenByKey['f_trending:SortName:Ascending:40']!;
      expect(kids.length, 10);
      expect(kids.first.name, 'Movie 1');
    },
  );

  testWidgets(
    'R4 Test 4: Delayed server response (>=3s) renders cached content BEFORE response arrives',
    (tester) async {
      final folderCached = _makeFolder('f_cached', 'Cached Movies Row');
      final folderFresh = _makeFolder('f_fresh', 'Fresh Movies Row');
      await tester.runAsync(
        () => cacheStore.writeHub(
          serverId: 'srv-1',
          userId: 'chris',
          libraryId: 'lib_docs',
          snapshot: GwynHubCacheSnapshot(
            title: 'Collections',
            topFolders: [folderCached],
            childrenByKey: {
              'f_cached:SortName:Ascending:40': [
                _makeMovie('m1', 'Cached Title'),
              ],
            },
          ),
        ),
      );

      final delayedResponse = Completer<Map<String, dynamic>>();
      final client = _FakeClient(baseUrl: 'srv-1', userId: 'chris');
      client.itemsApi.onGetItems = ({parentId, ids, sortBy, sortOrder, limit}) {
        if (parentId == 'lib_docs') {
          return delayedResponse.future;
        }
        return Future.value({
          'Items': [_makeMovie('m2', 'Fresh Title').rawData],
        });
      };

      await tester.pumpWidget(
        MaterialApp(
          home: GwynHubScreen(
            libraryId: 'lib_docs',
            serverId: 'srv-1',
            libraryName: 'Collections',
            userId: 'chris',
            client: client,
            cacheStore: cacheStore,
            showNavigationChrome: false,
          ),
        ),
      );

      // Before server responds, cached row is visible!
      await _pumpRealIo(tester);
      expect(find.text('Cached Movies Row'), findsWidgets);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Fresh Movies Row'), findsNothing);

      // Now complete the delayed server response
      delayedResponse.complete({
        'Items': [folderFresh.rawData],
      });
      await _pumpRealIo(tester);
      expect(find.text('Fresh Movies Row'), findsWidgets);
    },
  );

  testWidgets(
    'R4 Test 5: Profile isolation -> Chris cache does not leak to Katie when offline',
    (tester) async {
      await tester.runAsync(() async {
        await cacheStore.writeHub(
          serverId: 'srv-1',
          userId: 'chris-id',
          libraryId: 'lib_shared',
          snapshot: GwynHubCacheSnapshot(
            title: 'Movies',
            topFolders: [_makeFolder('f_chris', 'Chris Secret Row')],
            childrenByKey: {
              'f_chris:SortName:Ascending:40': [_makeMovie('m1', 'Chris Only Movie')],
            },
          ),
        );
        await homeCacheStore.write('srv-1|chris-id|sections', [
          HomeRow(
            id: 'chris_row',
            title: 'Chris Only Home',
            items: [_makeMovie('m1', 'Chris Only Movie')],
            rowType: HomeRowType.latestMedia,
          ),
        ]);
        expect(await homeCacheStore.read('srv-1|katie-id|sections'), isNull);
      });

      final clientKatie = _FakeClient(baseUrl: 'srv-1', userId: 'katie-id');
      await tester.pumpWidget(
        MaterialApp(
          home: GwynHubScreen(
            libraryId: 'lib_shared',
            serverId: 'srv-1',
            libraryName: 'Collections',
            userId: 'katie-id',
            client: clientKatie,
            cacheStore: cacheStore,
            showNavigationChrome: false,
          ),
        ),
      );
      await _pumpRealIo(tester);

      expect(find.text('Chris Secret Row'), findsNothing);
      expect(find.text('Chris Only Movie'), findsNothing);
      expect(find.textContaining('Failed to load Collections'), findsOneWidget);
    },
  );

  test(
    'R4 Test 6: Detail renders cached item when server unreachable; uncached fails cleanly',
    () async {
      final cachedBaraka = AggregatedItem(
        id: 'baraka-1',
        serverId: 'srv-1',
        rawData: {
          'Id': 'baraka-1',
          'Name': 'Baraka',
          'Type': 'Movie',
          'Overview': 'A nonverbal documentary spanning six continents.',
          'CommunityRating': 8.6,
          'ImageTags': {'Primary': 'tag-123'},
        },
      );
      await cacheStore.writeItem(
        serverId: 'srv-1',
        userId: 'chris-id',
        itemId: 'baraka-1',
        item: cachedBaraka,
      );

      final offlineClient = _FakeClient(baseUrl: 'srv-1', userId: 'chris-id');

      final cachedVm = ItemDetailViewModel(
        itemId: 'baraka-1',
        serverId: 'srv-1',
        client: offlineClient,
        mutations: _FakeMutations(),
        mdbListRepository: _FakeMdbListRepo(),
        tmdbRepository: _FakeTmdbRepo(),
        resilienceCacheStore: cacheStore,
      );
      await cachedVm.load();
      expect(cachedVm.state, ItemDetailState.ready);
      expect(cachedVm.item?.name, 'Baraka');
      expect(cachedVm.item?.overview, contains('six continents'));
      expect(cachedVm.item?.communityRating, 8.6);
      cachedVm.dispose();

      final uncachedVm = ItemDetailViewModel(
        itemId: 'missing-99',
        serverId: 'srv-1',
        client: offlineClient,
        mutations: _FakeMutations(),
        mdbListRepository: _FakeMdbListRepo(),
        tmdbRepository: _FakeTmdbRepo(),
        resilienceCacheStore: cacheStore,
      );
      await uncachedVm.load();
      expect(uncachedVm.state, ItemDetailState.error);
      expect(uncachedVm.item, isNull);
      uncachedVm.dispose();
    },
  );

  test('C8: Home empty-success / omitted row keeps last-good rows intact', () async {
    final k = 'srv-1|chris|sections';
    await homeCacheStore.write(k, [
      HomeRow(
        id: 'gwyn_trending_movies',
        title: 'Trending Movies',
        items: [_makeMovie('m1', 'Baraka'), _makeMovie('m2', 'Samsara'), _makeMovie('m3', 'Chronos')],
        rowType: HomeRowType.latestMedia,
      ),
      HomeRow(
        id: 'gwyn_trending_series',
        title: 'Trending Series',
        items: [_makeMovie('s1', 'Frieren'), _makeMovie('s2', 'Andor')],
        rowType: HomeRowType.latestMedia,
      ),
    ]);
    await homeCacheStore.write(k, [
      HomeRow(
        id: 'gwyn_trending_movies',
        title: 'Trending Movies',
        items: [_makeMovie('m1', 'Baraka')],
        rowType: HomeRowType.latestMedia,
      ),
    ]);
    final after = await homeCacheStore.read(k);
    expect(after, isNotNull);
    expect(after!.map((r) => r.id), ['gwyn_trending_movies', 'gwyn_trending_series']);
    expect(after[0].items.length, 3);
    expect(after[1].items.length, 2);
  });

  test('B2: UserViewsRepository offline fallback preserves Katie hubs', () async {
    SharedPreferences.setMockInitialValues({
      'gwyn_user_views_visible_katie': jsonEncode({
        'Items': [
          {'Id': 'v1', 'Name': 'Documentaries Series', 'CollectionType': 'tvshows'},
          {'Id': 'v2', 'Name': 'Britannia Series', 'CollectionType': 'tvshows'},
          {'Id': 'v3', 'Name': 'Awen Series', 'CollectionType': 'tvshows'},
        ],
      }),
    });
    final offlineClient = _FakeClient(
      baseUrl: 'https://10.255.255.1:8443',
      userId: 'katie',
    );
    final repo = UserViewsRepository(offlineClient);
    final views = await repo.getUserViews();
    expect(views.map((v) => v.name).toList(), [
      'Documentaries Series',
      'Britannia Series',
      'Awen Series',
    ]);
  });
}
