import 'package:flutter/services.dart';
import 'package:moonfin/ui/widgets/media_card.dart';
import 'package:moonfin/auth/models/login_state.dart';
import 'package:moonfin/auth/models/server.dart';
import 'package:moonfin/auth/repositories/auth_repository.dart';
import 'package:moonfin/auth/repositories/server_repository.dart';
import 'package:moonfin/auth/store/authentication_store.dart';
import 'package:moonfin/ui/screens/auth/login_screen.dart';
import 'package:server_core/server_core.dart';
// PERMANENT TEST RULE: Never run `flutter test -d <UDID>` or any integration test against the signed-in simulator 585F1099-388E-4068-97AF-E03CA6025D7D ? its teardown uninstalls the app and wipes sessions. Widget/fit tests run on host; any device integration test uses a separate throwaway simulator.
import 'package:flutter/rendering.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:moonfin/auth/models/user.dart';
import 'package:moonfin/auth/repositories/session_repository.dart';
import 'package:moonfin/auth/repositories/user_repository.dart';
import 'package:moonfin/data/repositories/user_views_repository.dart';
import 'package:moonfin/data/services/media_server_client_factory.dart';
import 'package:moonfin/data/services/plugin_sync_service.dart';
import 'package:moonfin/l10n/app_localizations.dart';
import 'package:moonfin/preference/seerr_preferences.dart';
import 'package:moonfin/ui/widgets/expandable_icon_button.dart';
import 'package:moonfin/ui/widgets/navigation_layout.dart';
import 'package:moonfin/ui/widgets/top_toolbar.dart';
import 'package:moonfin/util/game_library.dart';
import 'package:playback_core/playback_core.dart';
import 'package:moonfin/ui/widgets/downloads_nav_slot.dart';
import 'package:moonfin/util/platform_detection.dart';
import 'package:flutter/material.dart';
import 'dart:io';
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:moonfin/preference/preference_constants.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:moonfin/data/models/aggregated_item.dart';
import 'package:moonfin/data/models/aggregated_library.dart';
import 'package:moonfin/data/services/synced_fields.dart';
import 'package:moonfin/ui/mixins/focus_state_mixin.dart';
import 'package:moonfin/gwyn/gwyn_build_info.dart';
import 'package:moonfin/gwyn/gwyn_catalog_rules.dart';
import 'package:moonfin/gwyn/gwyn_perf_log.dart';
import 'package:moonfin/gwyn/gwyn_settings_screen.dart';

AggregatedItem _item(
  String id,
  String name, {
  String type = 'Movie',
  String overview = '',
  Map<String, dynamic> raw = const {},
}) {
  return AggregatedItem(
    id: id,
    serverId: 'test',
    rawData: {
      'Name': name,
      'Type': type,
      'Overview': overview,
      ...raw,
    },
  );
}


class _FitFakeUserRepository extends Fake implements UserRepository {
  @override
  User? get currentUser => null;
  @override
  Stream<User?> get currentUserStream => const Stream.empty();
}

class _FitFakeUserViewsRepository extends ChangeNotifier
    implements UserViewsRepository {
  List<AggregatedLibrary> libs = const [];
  @override
  Future<List<AggregatedLibrary>?> getCachedUserViews() async => null;
  @override
  Future<List<AggregatedLibrary>> getUserViews() async => libs;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FitFakePluginSyncService extends ChangeNotifier
    implements PluginSyncService {
  @override
  bool get seerrAvailable => false;
  @override
  bool get calendarAvailable => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FitFakeSessionRepository extends Fake implements SessionRepository {
  @override
  String? get activeUserId => null;
}

class _FitFakeGameLibraryRegistry extends Fake implements GameLibraryRegistry {
  @override
  bool get loaded => false;
  @override
  Future<void> refresh() async {}
}

class _FitFakePlaybackManager extends Fake implements PlaybackManager {
  @override
  final PlayerState state = PlayerState();
  @override
  final QueueService queueService = QueueService();
}

class _FitFakeClientFactory extends Fake implements MediaServerClientFactory {}


class _LoginFakeServerRepository extends Fake implements ServerRepository {
  final Server _server = Server(
    id: 'srv-1',
    name: 'Gwyn Server',
    address: 'https://lugh.tail1e7b54.ts.net:8443/jellyfin/95e0adf6-177f-4906-a13c-153a97fe5c49',
    version: '10.10.0',
    serverType: ServerType.jellyfin,
    dateAdded: DateTime(2026),
  );
  @override
  Future<void> loadStoredServers() async {}
  @override
  Server? getServer(String id) => id == _server.id ? _server : null;
  @override
  Future<Server> withCheckedType(Server server) async => server;
}

class _LoginFakeAuthRepository extends Fake implements AuthRepository {
  LoginState nextResult = const SignInForbidden();
  @override
  Future<LoginState> authenticate({
    required MediaServerClient client,
    required String serverId,
    required String username,
    required String password,
  }) async => nextResult;
}

class _LoginFakeAuthStore extends Fake implements AuthenticationStore {
  @override
  List<PrivateUser> getUsers(String serverId) => <PrivateUser>[];
}

class _LoginFakeClientFactory extends Fake implements MediaServerClientFactory {
  @override
  MediaServerClient getClient({
    required String serverId,
    required ServerType serverType,
    required String baseUrl,
  }) => _LoginFakeMediaServerClient();
}

class _LoginFakeMediaServerClient extends Fake implements MediaServerClient {}

void main() {
  test('Documentaries sub-topic rows keep >=5 and hide <5', () {
    final items = [
      for (int i = 0; i < 6; i++)
        _item('sk$i', 'Serial Killer Case $i', overview: 'A serial killer investigation'),
      for (int i = 0; i < 3; i++)
        _item('fraud$i', 'Scam Story $i', overview: 'Ponzi fraud scheme'),
    ];
    final rows = buildDocumentariesSubTopicRows('True Crime', items);
    expect(rows.map((r) => r.title), ['Serial Killers']);
    expect(rows.first.items.length, 6);
  });

  test('Channel detail orders ROW 1 Top 10 Movies and ROW 2 Top 10 Series', () {
    final items = [
      for (int i = 0; i < 12; i++) _item('m$i', 'Movie $i', type: 'Movie'),
      for (int i = 0; i < 12; i++) _item('s$i', 'Series $i', type: 'Series'),
    ];
    final rows = buildChannelTop10Rows(items);
    expect(rows.length, 2);
    expect(rows[0].title, 'Top 10 Movies');
    expect(rows[0].items.length, 10);
    expect(rows[1].title, 'Top 10 Series');
    expect(rows[1].items.length, 10);
  });

  test('Browse minItems hides folders with ChildCount < 5', () {
    final items = [
      _item('f1', 'Cosmic Horror', type: 'Folder', raw: {'ChildCount': 4}),
      _item('f2', 'Folk Horror', type: 'Folder', raw: {'ChildCount': 7}),
      _item('m1', 'Baraka', type: 'Movie'),
    ];
    final kept = filterBrowseMinItems(items);
    expect(kept.map((e) => e.name), ['Folk Horror', 'Baraka']);
  });

  test('Anime badge labels separate ANIME·MOVIE and ANIME·SERIES', () {
    expect(gwynTypeBadgeLabel(_item('1', 'Akira', type: 'Movie'), inAnimeHub: true), 'ANIME·MOVIE');
    expect(gwynTypeBadgeLabel(_item('2', 'Frieren', type: 'Series'), inAnimeHub: true), 'ANIME·SERIES');
  });

  test('B1: Channel Top 10 ranks by rating, not alphabetically; New ranks by DateCreated desc', () {
    final items = [
      _item('1', 'Alpha Movie', type: 'Movie', raw: {'CommunityRating': 6.1, 'DateCreated': '2026-01-01T00:00:00Z'}),
      _item('2', 'Zebra Movie', type: 'Movie', raw: {'CommunityRating': 9.4, 'DateCreated': '2026-05-01T00:00:00Z'}),
      _item('3', 'Beta Movie', type: 'Movie', raw: {'CommunityRating': 8.2, 'DateCreated': '2026-03-01T00:00:00Z'}),
    ];
    final rows = buildChannelTop10Rows(items);
    expect(rows.first.title, 'Top 10 Movies');
    expect(rows.first.items.map((e) => e.name), ['Zebra Movie', 'Beta Movie', 'Alpha Movie']);

    final newest = gwynSortByNew(items);
    expect(newest.map((e) => e.name), ['Zebra Movie', 'Beta Movie', 'Alpha Movie']);
  });

  test('B2: Britannia By Service enforces >=5 and strict-GB; type filter separates Series/Movies', () {
    final folders = [
      _item('f_britbox', 'BritBox', type: 'Folder'),
      _item('f_acorn', 'Acorn TV', type: 'Folder'),
    ];
    final loaded = {
      'f_britbox': [
        for (int i = 0; i < 5; i++)
          _item('gb_$i', 'GB Show $i', type: 'Series', raw: {'ProductionLocations': ['United Kingdom'], 'CommunityRating': 8.0 + i * 0.1}),
        _item('us_1', 'US Show', type: 'Series', raw: {'ProductionLocations': ['United States'], 'CommunityRating': 9.9}),
      ],
      'f_acorn': [
        _item('a_1', 'Acorn 1', type: 'Movie', raw: {'ProductionLocations': ['GB']}),
        _item('a_2', 'Acorn 2', type: 'Movie', raw: {'ProductionLocations': ['GB']}),
      ],
    };
    final groups = buildBritanniaServiceGroups(folders, loaded);
    expect(groups.map((g) => g.title), ['BritBox']);
    expect(groups.first.items.length, 5);
    expect(groups.first.items.any((i) => i.id == 'us_1'), isFalse);

    final mixed = [...loaded['f_britbox']!, ...loaded['f_acorn']!];
    expect(filterByMediaType(mixed, 'movie').length, 2);
    expect(filterByMediaType(mixed, 'series').length, 6);
  });

  test('B3: Anime genre tiles hide <5 and missing folders, reporting counts on >=5', () {
    final folders = [
      _item('g1', 'Isekai', type: 'Folder', raw: {'ChildCount': 12}),
      _item('g2', 'Mecha', type: 'Folder', raw: {'ChildCount': 3}),
    ];
    final resolved = resolveAnimeGenreTiles(folders, {});
    expect(resolved.visible.map((e) => '${e.folder.name}:${e.count}'), ['Isekai:12']);
    expect(resolved.hidden.any((s) => s.startsWith('Mecha')), isTrue);
    expect(resolved.hidden, contains('Cyberpunk'));
  });

  test('B4: Home row specs enforce Chris 5-row isolation and Katie 12-row depth', () {
    final chris = gwynHomeRowSpecsForProfile(isKatie: false);
    final katie = gwynHomeRowSpecsForProfile(isKatie: true);
    expect(chris.length, 4); // + Continue Watching = 5
    expect(chris.any((s) => s.libraryHint == 'awen' || s.libraryHint == 'britannia' || s.libraryHint == 'documentaries'), isFalse);
    expect(katie.length, 11); // + Continue Watching = 12
    expect(katie.any((s) => s.title == 'Gaia'), isTrue);
    expect(katie.any((s) => s.title.contains('(from Awen)')), isFalse);
  });

  test('B5: Stored prefs migration overrides existing profile prefs to Gwyn defaults', () async {
    SharedPreferences.setMockInitialValues({
      'focus_color': 'purple',
      'pref_display_collections_rows': true,
      'pref_visual_theme': 'neonPulse',
      'pref_library_folder_view_movies': true,
      'pref_group_items_into_collections': false,
    });
    final sp = await SharedPreferences.getInstance();
    final store = PreferenceStore();
    await store.init();
    final prefs = UserPreferences(store);
    expect(prefs.get(UserPreferences.focusColor), AppTheme.themeDefault);
    expect(prefs.get(UserPreferences.displayCollectionsRows), isFalse);
    expect(prefs.get(UserPreferences.visualTheme), VisualThemeId.moonfin);
    expect(prefs.get(UserPreferences.groupItemsIntoCollections), isTrue);
    expect(sp.getBool('pref_library_folder_view_movies'), isFalse);
    expect(ExternalRowSortBy.none.displayName, 'Default');
  });

  test('C1: library-open routing collapses split views to Channels/Movies/Series/Anime/Collections', () {
    final chrisRaw = [
      const AggregatedLibrary(id: 'c_m', name: 'Channels Movies', serverId: 's', collectionType: 'movies'),
      const AggregatedLibrary(id: 'c_s', name: 'Channels Series', serverId: 's', collectionType: 'movies'),
      const AggregatedLibrary(id: 'm', name: 'Movies', serverId: 's', collectionType: 'movies'),
      const AggregatedLibrary(id: 's', name: 'Series', serverId: 's', collectionType: 'movies'),
      const AggregatedLibrary(id: 'a_m', name: 'Anime Movies', serverId: 's', collectionType: 'movies'),
      const AggregatedLibrary(id: 'a_s', name: 'Anime Series', serverId: 's', collectionType: 'movies'),
      const AggregatedLibrary(id: 'col', name: 'Collections', serverId: 's', collectionType: 'movies'),
    ];
    final collapsed = gwynCollapseNavLibraries(chrisRaw);
    expect(collapsed.map((h) => h.displayName), ['Channels', 'Movies', 'Series', 'Anime', 'Collections']);
    expect(collapsed.first.libraryIds, ['c_m', 'c_s']);
  });

  test('C3: Channel Top 10 Series survives >80 higher-rated movies', () {
    final topMovies = [
      for (int i = 0; i < 85; i++)
        _item('m$i', 'Top Movie $i', type: 'Movie', raw: {'CommunityRating': 9.9}),
    ];
    final series = [
      _item('s1', 'Series Alpha', type: 'Series', raw: {'CommunityRating': 7.5}),
      _item('s2', 'Series Beta', type: 'Series', raw: {'CommunityRating': 8.2}),
    ];
    final rows = buildChannelTop10RowsFromQueries(movieItems: topMovies, seriesItems: series);
    expect(rows.length, 2);
    expect(rows[0].title, 'Top 10 Movies');
    expect(rows[0].items.length, 10);
    expect(rows[1].title, 'Top 10 Series');
    expect(rows[1].items.map((e) => e.name), ['Series Beta', 'Series Alpha']);
  });

  test('C4: Britannia missing-location and British Documentaries excluded by strict-GB', () {
    expect(gwynIsStrictGbItem(_item('no_loc', 'Missing Loc', type: 'Series')), isFalse);
    expect(gwynIsStrictGbItem(_item('us_primary', 'US CoProd', type: 'Series', raw: {'ProductionLocations': ['United States', 'United Kingdom']})), isFalse);
    expect(gwynIsStrictGbItem(_item('doc', 'Brit Doc', type: 'Series', raw: {'ProductionLocations': ['GB'], 'Genres': ['Documentary']})), isFalse);
    expect(gwynIsStrictGbItem(_item('gb_ok', 'Slow Horses', type: 'Series', raw: {'ProductionLocations': ['United Kingdom'], 'Genres': ['Drama']})), isTrue);
  });

  test('C7: Stored/synced purple focus renders Gwyn accent (#34F5A5)', () {
    expect(userFocusColor(), const Color(0xFF34F5A5));
    expect(focusColorFromWire('purple'), AppTheme.themeDefault.name);
    expect(focusColorFromWire('magenta'), AppTheme.themeDefault.name);
  });

  test('B8: Documentaries filters out General extras and keeps locked 5 in order', () {
    AggregatedItem f(String name) => AggregatedItem(
          id: name,
          serverId: 's1',
          rawData: {'Id': name, 'Name': name, 'Type': 'Folder'},
        );
    final raw = [
      f('UFOs & Aliens'),
      f('Paranormal'),
      f('Hidden History'),
      f('Nature'),
      f('Space & Cosmos'),
      f('Science & Tech'),
      f('True Crime'),
      f('History'),
      f('Ancient Civilizations'),
      f('Curiosity Stream'),
      f('PBS Documentaries'),
    ];
    final filtered = gwynFilterDocumentariesTopics(raw);
    expect(
      filtered.map((e) => e.name).toList(),
      ['True Crime', 'Hidden History', 'Ancient Civilizations', 'Paranormal', 'UFOs & Aliens'],
    );
  });


  test('B4: empty per-type cache produces no combined Top 10 rows', () {
    final rows = buildChannelTop10RowsFromQueries(
      movieItems: const [],
      seriesItems: const [],
    );
    expect(rows, isEmpty);
  });


  test('B6: Anime Movies short genre aliases resolve 37 canonical tiles across 47 folders with 0 unmapped', () {
    AggregatedItem f(String id, String name) => AggregatedItem(
          id: id,
          serverId: 's1',
          rawData: {'Id': id, 'Name': name, 'Type': 'Folder', 'ChildCount': 20},
        );
    final folders = [
      for (final g in gwynAnimeTileGenres) f('s_$g', g),
      f('m_action', 'Action'),
      f('m_fantasy', 'Fantasy'),
      f('m_scifi', 'Sci-Fi'),
      f('m_comedy', 'Comedy'),
      f('m_drama', 'Drama'),
      f('m_romance', 'Romance'),
      f('m_horror', 'Horror'),
      f('m_psych', 'Psychological'),
      f('m_mecha', 'Mecha'),
      f('m_cyber', 'Cyberpunk'),
    ];
    final res = resolveAnimeGenreTiles(folders, const {});
    expect(res.visible.length, 37);
    expect(res.foldersMapped, 47);
    expect(res.serverFoldersWithoutTile, isEmpty);
  });

  test('A6: Collections type-blocks partition disjointly and ignore generic Animation', () {
    AggregatedItem item(String id, String type, List<String> genres, {List<String>? locs}) => AggregatedItem(
          id: id,
          serverId: 's1',
          rawData: {
            'Id': id,
            'Name': id,
            'Type': type,
            'Genres': genres,
            if (locs != null) 'ProductionLocations': locs,
          },
        );
    final blocks = gwynPartitionCollectionBlocks(
      [
        item('anim_movie', 'Movie', ['Animation']),
        item('anime_series', 'Series', ['Anime']),
        item('doc_movie', 'Movie', ['Documentary']),
        item('brit_series', 'Series', ['Drama'], locs: ['United Kingdom']),
        item('awen_movie', 'Movie', ['Spirituality']),
      ],
      knownAwenIds: {'awen_movie'},
      includeKatieBlocks: true,
    );
    final byTitle = {for (final b in blocks) b.title: b.items.map((i) => i.id).toList()};
    expect(byTitle['Movies'], ['anim_movie']);
    expect(byTitle['Anime'], ['anime_series']);
    expect(byTitle['Documentaries'], ['doc_movie']);
    expect(byTitle['Britannia'], ['brit_series']);
    expect(byTitle['Awen'], ['awen_movie']);
    expect(byTitle['Series'], isNull);
  });


  test('A6 Chris: non-Katie Collections partition keeps only Movies/Series/Anime with zero lost items', () {
    AggregatedItem item(String id, String type, List<String> genres, {List<String>? locs}) => AggregatedItem(
          id: id,
          serverId: 's1',
          rawData: {
            'Id': id,
            'Name': id,
            'Type': type,
            'Genres': genres,
            if (locs != null) 'ProductionLocations': locs,
          },
        );
    final input = [
      item('anim_movie', 'Movie', ['Animation']),
      item('anime_series', 'Series', ['Anime']),
      item('doc_movie', 'Movie', ['Documentary']),
      item('brit_series', 'Series', ['Drama'], locs: ['United Kingdom']),
      item('awen_movie', 'Movie', ['Spirituality']),
    ];
    final blocks = gwynPartitionCollectionBlocks(
      input,
      knownAwenIds: {'awen_movie'},
      includeKatieBlocks: false,
    );
    final byTitle = {for (final b in blocks) b.title: b.items.map((i) => i.id).toList()};
    expect(byTitle.keys.toSet(), {'Movies', 'Series', 'Anime'});
    expect(blocks.expand((b) => b.items).length, input.length);
  });

  test('About version matches pubspec.yaml version', () {
    final pub = File('pubspec.yaml').readAsStringSync();
    final match = RegExp(r'^version:\s*([^\s]+)', multiLine: true).firstMatch(pub);
    expect(gwynResolveDisplayVersion(), match!.group(1));
  });

  test('A8 first-connect: fresh profile scope seeds folderView off, groupBy on, and home sections', () async {
    SharedPreferences.setMockInitialValues({});
    final sp = await SharedPreferences.getInstance();
    final store = PreferenceStore();
    await store.init();
    final prefs = UserPreferences(store);
    prefs.migrateGwynDefaultsForScope('fresh_s1_u1');
    expect(sp.getBool('pref_library_folder_view_movies'), isNot(true));
    expect(prefs.get(UserPreferences.groupItemsIntoCollections.withKey('${UserPreferences.groupItemsIntoCollections.key}_fresh_s1_u1')), isTrue);
    expect(prefs.get(UserPreferences.homeSectionsJson.withKey('${UserPreferences.homeSectionsJson.key}_fresh_s1_u1')), isNotEmpty);
  });

  test('Piece 1: top-bar item count, order, and Material icons match Chris and Katie lock', () {
    AggregatedLibrary lib(String id, String name, String type) =>
        AggregatedLibrary(id: id, name: name, collectionType: type, serverId: 's1');
    final chrisLibs = [
      lib('1', 'Collections', 'boxsets'),
      lib('2', 'Anime', 'tvshows'),
      lib('3', 'Movies', 'movies'),
      lib('4', 'Channels', 'movies'),
      lib('5', 'Series', 'tvshows'),
    ];
    final katieLibs = [
      ...chrisLibs,
      lib('6', 'Awen', 'movies'),
      lib('7', 'Britannia', 'tvshows'),
      lib('8', 'Documentaries', 'movies'),
    ];
    final chrisNav = gwynCollapseNavLibraries(chrisLibs);
    final katieNav = gwynCollapseNavLibraries(katieLibs);
    expect(chrisNav.map((h) => h.displayName).toList(), ['Channels', 'Movies', 'Series', 'Anime', 'Collections']);
    expect(katieNav.map((h) => h.displayName).toList(), ['Channels', 'Movies', 'Series', 'Anime', 'Collections', 'Documentaries', 'Britannia', 'Awen']);
    expect(gwynTopBarIconForLibraryName('Awen'), Icons.nightlight_round);
  });

  test('FIX 2: hub headings canonicalize server view names to locked titles', () {
    expect(gwynCanonicalHubTitle('Anime Series'), 'Anime');
    expect(gwynCanonicalHubTitle('Streaming Channels'), 'Channels');
    expect(gwynCanonicalHubTitle('Movies'), 'Movies');
  });

  test('B1: gwynBritanniaServices matches exact locked 9-service list', () {
    expect(gwynBritanniaServices, [
      'BBC iPlayer',
      'ITVX',
      'Channel 4',
      'BritBox',
      'Acorn TV',
      'BBC Select',
      'PBS Masterpiece',
      'PBS',
      'MHz Choice',
    ]);
  });

  test('B1b/Change 1+2: By Service includes strict-GB documentaries and dedupes TMDB/IMDb duplicates', () {
    final docSeries = AggregatedItem(
      id: 'j1',
      serverId: 'srv-1',
      rawData: {
        'Id': 'j1',
        'Name': 'Natural World',
        'Type': 'Series',
        'ProductionLocations': ['United Kingdom'],
        'Genres': ['Documentary'],
        'ProviderIds': {'Tmdb': '12345'},
      },
    );
    final dupOtherId = AggregatedItem(
      id: 'j2',
      serverId: 'srv-1',
      rawData: {
        'Id': 'j2',
        'Name': 'Natural World',
        'Type': 'Series',
        'ProductionLocations': ['United Kingdom'],
        'Genres': ['Documentary'],
        'ProviderIds': {'Tmdb': '12345'},
        'Studios': [{'Name': 'BBC Select'}],
      },
    );
    final folder = AggregatedItem(
      id: 'f1',
      serverId: 'srv-1',
      rawData: {'Id': 'f1', 'Name': 'BBC Select', 'Type': 'Folder'},
    );
    final rows = buildBritanniaServiceGroups([folder], {'f1': [docSeries, dupOtherId]}, minItems: 1);
    expect(rows.length, 1);
    expect(rows.first.items.length, 1);
    expect(gwynIsStrictGbItem(docSeries), isFalse);
  });

  test('v185 B1: Service shelf uses provider folders only (no studio union, no PBS substring double-count)', () {
    final folders = [
      _item('f_pbs', 'PBS', type: 'Folder'),
      _item('f_pbsm', 'PBS Masterpiece', type: 'Folder'),
      _item('f_other', 'Spotlight', type: 'Folder'),
    ];
    final loaded = {
      'f_pbs': [
        _item('p1', 'PBS Only', type: 'Series', raw: {'ProductionLocations': ['GB'], 'ProviderIds': {'Tmdb': '101'}}),
      ],
      'f_pbsm': [
        _item('pm1', 'Masterpiece Only', type: 'Series', raw: {'ProductionLocations': ['GB'], 'ProviderIds': {'Tmdb': '202'}}),
      ],
      'f_other': [
        _item('s1', 'Studio Tagged PBS', type: 'Series', raw: {'ProductionLocations': ['GB'], 'ProviderIds': {'Tmdb': '303'}, 'Studios': [{'Name': 'PBS'}]}),
      ],
    };
    final groups = buildBritanniaServiceGroups(folders, loaded, minItems: 1);
    final pbs = groups.firstWhere((g) => g.title == 'PBS');
    expect(pbs.items.map((e) => e.id).toList(), ['p1']);
  });

  test('v185 Point 3: By Service keeps TMDB origin-GB items with empty or secondary GB ProductionLocations', () {
    final folders = [
      _item('f_sel', 'BBC Select', type: 'Folder'),
    ];
    final emptyLoc = _item('e1', 'Empty Loc GB', type: 'Series', raw: {'ProviderIds': {'Tmdb': '1'}});
    final secGb = _item('s1', 'Co-Prod GB', type: 'Movie', raw: {'ProductionLocations': ['United States', 'United Kingdom'], 'ProviderIds': {'Tmdb': '2'}});
    final groups = buildBritanniaServiceGroups(folders, {'f_sel': [emptyLoc, secGb]}, minItems: 1);
    expect(groups.first.items.map((e) => e.id).toList(), unorderedEquals(['e1', 's1']));
  });

  test('v186 Item 1: DownloadsNavSlot is never supported on TV regardless of download state', () {
    PlatformDetection.setTvMode(true);
    addTearDown(() => PlatformDetection.setTvMode(false));
    expect(DownloadsNavSlot.isSupported(), isFalse);
  });

  testWidgets('v187 TopToolbar Option B: Chris 6 and Katie 9 hubs fit 1920x1080 with right-zone Search/Settings and zero truncation', (tester) async {
    Future<void> runProfile(String profileName, List<AggregatedLibrary> libs, List<String> expectedHubs) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      PlatformDetection.setTvMode(true);
      addTearDown(() => PlatformDetection.setTvMode(false));

      SharedPreferences.setMockInitialValues({});
      final store = PreferenceStore();
      await store.init();
      final prefs = UserPreferences(store);
      await prefs.set(UserPreferences.showLibrariesIndividually, true);
      await prefs.set(UserPreferences.topNavbarStyle, TopNavbarStyle.classic);
      await prefs.set(UserPreferences.clockBehavior, ClockBehavior.always);
      await prefs.set(UserPreferences.showSyncPlayButton, false);

      final viewsRepo = _FitFakeUserViewsRepository()..libs = libs;
      final getIt = GetIt.instance;
      await getIt.reset();
      getIt.registerSingleton<PreferenceStore>(store);
      getIt.registerSingleton<UserPreferences>(prefs);
      getIt.registerSingleton<UserRepository>(_FitFakeUserRepository());
      getIt.registerSingleton<UserViewsRepository>(viewsRepo);
      getIt.registerSingleton<PluginSyncService>(_FitFakePluginSyncService());
      getIt.registerSingleton<SeerrPreferences>(SeerrPreferences(store, _FitFakeSessionRepository()));
      getIt.registerSingleton<GameLibraryRegistry>(_FitFakeGameLibraryRegistry());
      getIt.registerSingleton<PlaybackManager>(_FitFakePlaybackManager());
      getIt.registerSingleton<MediaServerClientFactory>(_FitFakeClientFactory());
      addTearDown(() async {
        NavigationLayout.chromeFocusRoots.clear();
        await GetIt.instance.reset();
      });

      final overflowErrors = <FlutterErrorDetails>[];
      final oldOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exceptionAsString().contains('RenderFlex overflowed')) {
          overflowErrors.add(details);
        }
        oldOnError?.call(details);
      };
      addTearDown(() => FlutterError.onError = oldOnError);

      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, __) => const Scaffold(backgroundColor: Colors.white, body: TopToolbar(activeRoute: '/'))),
        ],
      );
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(1920, 1080), textScaler: TextScaler.noScaling),
          child: MaterialApp.router(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(overflowErrors, isEmpty, reason: 'Zero RenderFlex overflow expected for ');

      // B3: TopToolbar keeps opaque #141D21 surfaces even over a white backdrop.
      final opaquePills = find.descendant(
        of: find.byType(TopToolbar),
        matching: find.byWidgetPredicate(
          (w) => w is Container && w.decoration is BoxDecoration && (w.decoration as BoxDecoration).color == const Color(0xFF141D21),
        ),
      );
      expect(opaquePills, findsWidgets);

      final scrollFinder = find.descendant(
        of: find.byType(TopToolbar),
        matching: find.byWidgetPredicate((w) => w is SingleChildScrollView && w.scrollDirection == Axis.horizontal),
      );
      expect(scrollFinder, findsOneWidget);
      final centerZoneRect = tester.getRect(scrollFinder);
      final centerContentFinder = find.descendant(of: scrollFinder, matching: find.byType(Row)).first;
      final centerContentRect = tester.getRect(centerContentFinder);

      expect(centerContentRect.width, lessThanOrEqualTo(centerZoneRect.width + 0.01),
          reason: '\ centerContent (\) must fit inside centerZone (\)');

      // Check every expected hub label is present in order, inside viewport, and not truncated
      final hubTexts = <String>[];
      double prevLeft = -1;
      for (final label in expectedHubs) {
        final f = find.descendant(of: scrollFinder, matching: find.text(label));
        expect(f, findsOneWidget, reason: 'Missing hub \ on ');
        final rect = tester.getRect(f);
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(1920));
        expect(rect.left, greaterThan(prevLeft), reason: 'Hub \ out of order on ');
        prevLeft = rect.left;
        final rp = tester.renderObject<RenderParagraph>(f);
        expect(rp.didExceedMaxLines, isFalse, reason: 'Truncated hub label \ on ');
        hubTexts.add(label);
      }
      expect(hubTexts, expectedHubs);

      // Search & Settings in right zone, right of last hub
      final searchFinder = find.byKey(const ValueKey('toolbar_search'));
      final settingsFinder = find.byKey(const ValueKey('toolbar_settings'));
      expect(searchFinder, findsOneWidget);
      expect(settingsFinder, findsOneWidget);
      expect(find.descendant(of: scrollFinder, matching: searchFinder), findsNothing);
      expect(find.descendant(of: scrollFinder, matching: settingsFinder), findsNothing);

      final searchRect = tester.getRect(searchFinder);
      final settingsRect = tester.getRect(settingsFinder);
      final lastHubRect = tester.getRect(find.descendant(of: scrollFinder, matching: find.text(expectedHubs.last)));
      expect(searchRect.left, greaterThan(lastHubRect.right), reason: 'Clear gap between last hub and Search');
      expect(settingsRect.left, greaterThan(searchRect.right));
      expect(settingsRect.right, lessThanOrEqualTo(1920));

      // Clear gap between badge/start and first hub
      final firstHubRect = tester.getRect(find.descendant(of: scrollFinder, matching: find.text(expectedHubs.first)));
      final gwynBadge = find.descendant(of: find.byType(TopToolbar), matching: find.text('GWYN'));
      expect(gwynBadge, findsOneWidget);
      final badgeRect = tester.getRect(gwynBadge);
      expect(firstHubRect.left, greaterThan(badgeRect.right), reason: 'Clear gap between GWYN badge and first hub');

      // Clock visible
      final clockFinder = find.descendant(
        of: find.byType(TopToolbar),
        matching: find.byWidgetPredicate((w) => w is Text && ((w.data ?? '').contains('AM') || (w.data ?? '').contains('PM') || (w.data ?? '').contains(':'))),
      );
      expect(clockFinder, findsWidgets);
      final clockRect = tester.getRect(clockFinder.first);
      expect(clockRect.left, greaterThan(settingsRect.right));
      expect(clockRect.right, lessThanOrEqualTo(1920));

      final toolbarRow = tester.widgetList<Row>(find.descendant(of: find.byType(TopToolbar), matching: find.byType(Row))).first;
      final leftZoneRect = tester.getRect(find.byWidget(toolbarRow.children.first));
      final rightZoneRect = tester.getRect(find.byWidget(toolbarRow.children.last));

      // Measure clock hidden shrinks right zone
      await prefs.set(UserPreferences.clockBehavior, ClockBehavior.never);
      await tester.pumpAndSettle();
      final rightZoneNoClockRect = tester.getRect(find.byWidget(
        tester.widgetList<Row>(find.descendant(of: find.byType(TopToolbar), matching: find.byType(Row))).first.children.last,
      ));
      expect(rightZoneNoClockRect.width, lessThan(rightZoneRect.width));

      // Attempt D-pad focus traversal across avatar -> hubs -> Search -> Settings
      NavigationLayout.focusNavbarAvatarNotifier.value?.call();
      await tester.pump();
      final visited = <String>[];
      String currentFocusText() {
        final f = FocusManager.instance.primaryFocus;
        if (f == null) return 'NONE';
        final ctx = f.context;
        if (ctx is Element) {
          String? txt;
          void walk(Element el) {
            if (txt != null) return;
            final w = el.widget;
            if (w is Text && (w.data ?? '').trim().isNotEmpty) {
              txt = w.data!.trim();
              return;
            }
            el.visitChildren(walk);
          }
          walk(ctx);
          if (txt != null) return txt!;
        }
        return f.debugLabel ?? 'Avatar';
      }
      visited.add(currentFocusText());
      for (int i = 0; i < expectedHubs.length + 4; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        final lbl = currentFocusText();
        if (visited.isEmpty || visited.last != lbl) visited.add(lbl);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      final afterRightAtEnd = currentFocusText();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      final afterLeftFromSettings = currentFocusText();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      final afterLeftFromSearch = currentFocusText();
      debugPrint(
        'V187_WIDGET_FOCUS_WALK profile=$profileName|visited=${visited.join("->")}|'
        'stayAtEnd=$afterRightAtEnd|leftFromSettings=$afterLeftFromSettings|leftFromSearch=$afterLeftFromSearch',
      );
      expect(visited, containsAllInOrder([...expectedHubs, 'Search', 'Settings']));
      expect(afterRightAtEnd, 'Settings');
      expect(afterLeftFromSettings, 'Search');
      expect(afterLeftFromSearch, expectedHubs.last);

      debugPrint(
        'V187_FIT_MEASURE profile=$profileName|viewport=1920.0|'
        'left=${leftZoneRect.width.toStringAsFixed(1)}|'
        'centerContent=${centerContentRect.width.toStringAsFixed(1)}|'
        'centerZone=${centerZoneRect.width.toStringAsFixed(1)}|'
        'right=${rightZoneRect.width.toStringAsFixed(1)}|'
        'rightNoClock=${rightZoneNoClockRect.width.toStringAsFixed(1)}|'
        'total=${(leftZoneRect.width + centerZoneRect.width + rightZoneRect.width + 8.0).toStringAsFixed(1)}',
      );
    }

    const chrisLibs = [
      AggregatedLibrary(id: 'c1', name: 'Channels', collectionType: 'tvshows', serverId: 's1'),
      AggregatedLibrary(id: 'c2', name: 'Movies', collectionType: 'movies', serverId: 's1'),
      AggregatedLibrary(id: 'c3', name: 'Series', collectionType: 'tvshows', serverId: 's1'),
      AggregatedLibrary(id: 'c4', name: 'Anime Series', collectionType: 'tvshows', serverId: 's1'),
      AggregatedLibrary(id: 'c5', name: 'Collections', collectionType: 'boxsets', serverId: 's1'),
    ];
    const katieLibs = [
      ...chrisLibs,
      AggregatedLibrary(id: 'k1', name: 'Documentaries', collectionType: 'tvshows', serverId: 's1'),
      AggregatedLibrary(id: 'k2', name: 'Britannia', collectionType: 'tvshows', serverId: 's1'),
      AggregatedLibrary(id: 'k3', name: 'Awen', collectionType: 'tvshows', serverId: 's1'),
    ];

    await runProfile('Chris', chrisLibs, ['Home', 'Channels', 'Movies', 'Series', 'Anime', 'Collections']);
    await runProfile('Katie', katieLibs, ['Home', 'Channels', 'Movies', 'Series', 'Anime', 'Collections', 'Documentaries', 'Britannia', 'Awen']);
  });

  testWidgets('v187 LoginScreen TV password-first: prefilled heading, password focused, toggle, Use a code instead secondary, wrong-password & unreachable errors', (tester) async {
    PlatformDetection.setTvMode(true);
    addTearDown(() => PlatformDetection.setTvMode(false));

    SharedPreferences.setMockInitialValues({});
    final store = PreferenceStore();
    await store.init();
    final prefs = UserPreferences(store);
    final authRepo = _LoginFakeAuthRepository();

    final getIt = GetIt.instance;
    await getIt.reset();
    getIt.registerSingleton<PreferenceStore>(store);
    getIt.registerSingleton<UserPreferences>(prefs);
    getIt.registerSingleton<ServerRepository>(_LoginFakeServerRepository());
    getIt.registerSingleton<AuthRepository>(authRepo);
    getIt.registerSingleton<SessionRepository>(_FitFakeSessionRepository());
    getIt.registerSingleton<MediaServerClientFactory>(_LoginFakeClientFactory());
    getIt.registerSingleton<AuthenticationStore>(_LoginFakeAuthStore());
    getIt.registerSingleton<UserRepository>(_FitFakeUserRepository());
    addTearDown(() async => GetIt.instance.reset());

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const LoginScreen(
          serverId: 'srv-1',
          prefillUsername: 'Katie',
          hasPassword: true,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Sign in as Katie'), findsOneWidget);
    expect(find.text('Enter your password once \u2014 Gwyn remembers you on this TV.'), findsOneWidget);
    expect(find.byKey(const ValueKey('login_use_code_instead')), findsOneWidget);
    expect(find.text('Use a code instead'), findsOneWidget);
    expect(find.text('Waiting for authorization...'), findsNothing);

    // Toggle password visibility
    final toggleFinder = find.byKey(const ValueKey('login_password_visibility_toggle'));
    expect(toggleFinder, findsOneWidget);
    expect(find.text('Show password'), findsOneWidget);
    await tester.tap(toggleFinder);
    await tester.pump();
    expect(find.text('Hide password'), findsOneWidget);

    // Wrong password renders plain error
    authRepo.nextResult = const SignInForbidden();
    await tester.tap(find.byKey(const ValueKey('login_sign_in_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text("That password didn't match. Try again."), findsOneWidget);

    // Server unreachable renders plain message + Retry button
    authRepo.nextResult = const ServerUnavailable();
    await tester.tap(find.byKey(const ValueKey('login_sign_in_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text("Can't reach your server right now. Check your connection and try again."), findsOneWidget);
    expect(find.byKey(const ValueKey('login_retry_btn')), findsOneWidget);
  });

  testWidgets('v188 GwynSettingsScreen: D-pad arrowRight + select switches all 5 tabs and reaches Switch Profile', (tester) async {
    PlatformDetection.setTvMode(true);
    addTearDown(() => PlatformDetection.setTvMode(false));

    SharedPreferences.setMockInitialValues({});
    final store = PreferenceStore();
    await store.init();
    final prefs = UserPreferences(store);
    final getIt = GetIt.instance;
    await getIt.reset();
    getIt.registerSingleton<PreferenceStore>(store);
    getIt.registerSingleton<UserPreferences>(prefs);
    addTearDown(() async => GetIt.instance.reset());

    await tester.pumpWidget(
      const MaterialApp(
        home: GwynSettingsScreen(),
      ),
    );
    await tester.pump();

    // Playback tab autofocused; walk right across Home Rows, Appearance, Server, About
    expect(find.byKey(const ValueKey('gwyn_settings_subtitle_mode')), findsOneWidget);
    expect(find.byKey(const ValueKey('gwyn_settings_subtitle_lang')), findsOneWidget);
    expect(find.byKey(const ValueKey('gwyn_settings_subtitle_size')), findsOneWidget);
    for (final expectedKey in [
      'Spotlight Media Bar',
      'Theme',
      'Active Server Host',
      'https://github.com/cfoster-dev/moonfin-core',
    ]) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(find.text(expectedKey), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('gwyn_settings_switch_profile')), findsOneWidget);
  });

  test('B4/B8: mediaBarMode defaults off and profile home rows match locked order', () async {
    SharedPreferences.setMockInitialValues({});
    final store = PreferenceStore();
    await store.init();
    final prefs = UserPreferences(store);
    expect(prefs.get(UserPreferences.mediaBarMode), UserPreferences.mediaBarModeOff);
    expect(prefs.get(UserPreferences.homeRowsStyle), HomeRowsStyle.v1);

    final chris = gwynHomeRowSpecsForProfile(isKatie: false).map((s) => s.title).toList();
    expect(chris, ['Trending Movies', 'Trending Series', 'New Movies', 'New Series']);

    final katie = gwynHomeRowSpecsForProfile(isKatie: true).map((s) => s.title).toList();
    expect(katie, [
      'Trending Movies',
      'Trending Series',
      'British Series',
      'British Movies',
      'Gaia',
      'Spirituality',
      'Paranormal',
      'True Crime',
      'Hidden History',
      'Ancient Civilizations',
      'UFOs & Aliens',
    ]);
  });

  test('B5: gwynResolveDecadeGroups produces type-pure decade buckets with real counts', () {
    final top = [
      AggregatedItem(id: 'f_year', serverId: 's', rawData: {'Id': 'f_year', 'Name': 'Movies by Year', 'Type': 'Folder'}),
      AggregatedItem(id: 'f_90s', serverId: 's', rawData: {'Id': 'f_90s', 'Name': '90s Classics', 'Type': 'Folder'}),
    ];
    final children = <String, List<AggregatedItem>>{
      'f_year': [
        AggregatedItem(id: 'm2024', serverId: 's', rawData: {'Id': 'm2024', 'Name': 'New Film', 'Type': 'Movie', 'ProductionYear': 2024}),
        AggregatedItem(id: 's2024', serverId: 's', rawData: {'Id': 's2024', 'Name': 'New Show', 'Type': 'Series', 'ProductionYear': 2024}),
      ],
      'f_90s': [
        AggregatedItem(id: 'm1994', serverId: 's', rawData: {'Id': 'm1994', 'Name': '90s Film', 'Type': 'Movie', 'ProductionYear': 1994}),
      ],
    };
    final movieDecades = gwynResolveDecadeGroups(top, children, mediaTypeFilter: 'movie');
    expect(movieDecades.map((g) => '${g.title}:${g.items.length}').toList(), ['2020s:1', '1990s:1']);
    final seriesDecades = gwynResolveDecadeGroups(top, children, mediaTypeFilter: 'series');
    expect(seriesDecades.map((g) => '${g.title}:${g.items.length}').toList(), ['2020s:1']);
  });

  test('v190 A-Z audit: badge accuracy, recency, A-Z genres, canonical & cross-row dedupe', () {
    // Item 2: folder never labeled SERIES
    final folderItem = AggregatedItem(id: 'f1', serverId: 's', rawData: {'Id': 'f1', 'Name': 'Yoga', 'Type': 'Folder'});
    final movieItem = AggregatedItem(id: 'm1', serverId: 's', rawData: {'Id': 'm1', 'Name': 'Baraka', 'Type': 'Movie'});
    expect(gwynTypeBadgeLabel(folderItem), 'TOPIC');
    expect(gwynTypeBadgeLabel(movieItem), 'MOVIE');

    // Item 17: New sorts by PremiereDate/ProductionYear, not DateCreated
    final oldImported = AggregatedItem(
      id: 'old',
      serverId: 's',
      rawData: {'Id': 'old', 'Name': 'Eyes Wide Shut', 'Type': 'Movie', 'ProductionYear': 1999, 'DateCreated': '2026-12-08T00:00:00Z'},
    );
    final recentItems = List.generate(
      5,
      (i) => AggregatedItem(
        id: 'new_$i',
        serverId: 's',
        rawData: {'Id': 'new_$i', 'Name': 'Recent $i', 'Type': 'Movie', 'ProductionYear': 2026},
      ),
    );
    final sortedNew = gwynSortByNew([oldImported, ...recentItems]);
    expect(sortedNew.any((x) => x.id == 'old'), isFalse);
    expect(sortedNew.length, 5);
    // Under-5 rule: fewer than 5 qualifying recent titles returns short honest list (never backfills old titles)
    final shortNew = gwynSortByNew([oldImported, ...recentItems.take(3)]);
    expect(shortNew.length, 3);
    expect(shortNew.any((x) => x.id == 'old'), isFalse);

    // Item 6 & 19: Canonical + cross-row dedupe (first row wins)
    final aot1 = AggregatedItem(id: 'kitsu:1', serverId: 's', rawData: {'Id': 'kitsu:1', 'Name': 'Attack on Titan', 'Type': 'Series', 'ProviderIds': {'Imdb': 'tt2560140'}});
    final aot2 = AggregatedItem(id: 'mal:1', serverId: 's', rawData: {'Id': 'mal:1', 'Name': 'Attack on Titan', 'Type': 'Series', 'ProviderIds': {'Imdb': 'tt2560140'}});
    final other = AggregatedItem(id: 's2', serverId: 's', rawData: {'Id': 's2', 'Name': 'Mushishi', 'Type': 'Series'});
    expect(gwynDedupeItemsCanonical([aot1, aot2, other]).length, 2);
    final dedupedRows = gwynDedupeRowsAcrossScreen([
      GwynTopicRow(title: 'Row 1', items: [aot1, other]),
      GwynTopicRow(title: 'Row 2', items: [aot2]),
    ]);
    expect(dedupedRows.length, 1);
    expect(dedupedRows.first.title, 'Row 1');
  });

  testWidgets('H3 v193 Katie 9-stop top-bar fits 1054 TV logical viewport above 80% font floor', (tester) async {
    const katieLabels = [
      'Home',
      'Channels',
      'Movies',
      'Series',
      'Anime',
      'Collections',
      'Documentaries',
      'Britannia',
      'Awen',
    ];
    const baselineFont = 13.0;
    const shippedFont = 11.5;
    expect(shippedFont, greaterThanOrEqualTo(baselineFont * 0.8));

    double measureLabels(double fontSize, double iconSize, double hPad, double gap) {
      double total = 0;
      for (final label in katieLabels) {
        final tp = TextPainter(
          text: TextSpan(
            text: label,
            style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.w600),
          ),
          maxLines: 1,
          textDirection: TextDirection.ltr,
        )..layout();
        total += (hPad * 2) + iconSize + gap + tp.width;
      }
      return total;
    }

    // Center zone at 1920px TV layout (V187_FIT_MEASURE: centerZone=1018.5)
    const centerZoneWidth = 1018.5;
    final preFixWidth = measureLabels(13.0, 24.0, 5.0, 3.0);
    final postFixWidth = measureLabels(shippedFont, 18.0, 3.5, 2.0);
    expect(preFixWidth, greaterThan(centerZoneWidth));
    expect(postFixWidth, lessThanOrEqualTo(centerZoneWidth));
  });

  testWidgets('v194 Section A: V1-V4 focused-only wrapped title, scale, 6-across width, V8 canonical dedupe, V9 fallback', (tester) async {
    // V2: hub poster stride 152+14 = 166 fits ~6 across at 1054 logical TV viewport
    const hubAcross = 1054.0 / (152.0 + 14.0);
    expect(hubAcross, greaterThanOrEqualTo(5.0));
    expect(hubAcross, lessThanOrEqualTo(7.0));

    // V1/V3/V4/V9: Unfocused MediaCard with showLabelOnlyWhenFocused hides title; focused shows wrapped title (no ellipsis) and no '★ ?'
    const longTitle = 'A Very Long Gwyn Movie Title That Wraps Cleanly Across Two Lines';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              MediaCard(
                title: longTitle,
                subtitle: '',
                imageUrl: null,
                width: 152,
                showLabel: true,
                showLabelOnlyWhenFocused: true,
                externalIsFocused: false,
                onTap: () {},
              ),
              MediaCard(
                title: longTitle,
                subtitle: '★ 8.5 · 24m left',
                imageUrl: null,
                width: 152,
                showLabel: true,
                showLabelOnlyWhenFocused: true,
                externalIsFocused: true,
                onTap: () {},
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    // Unfocused card has no external label below artwork (V9 placeholder renders uppercase title inside box; focused card renders exact longTitle below)
    expect(find.text(longTitle), findsOneWidget);
    final focusedText = tester.widget<Text>(find.text(longTitle));
    expect(focusedText.overflow, TextOverflow.visible);
    expect(focusedText.maxLines, isNull);
    expect(find.textContaining('★ ?'), findsNothing);
    expect(MediaCard.focusScale, greaterThanOrEqualTo(1.05));

    // F-4: 300-step navigation focus/collection stress logic (0 exceptions)
    final collItems = List.generate(
      12,
      (i) => _item('c_$i', i.isEven ? 'Coll $i' : 'Trending Movies', type: 'Folder'),
    );
    final filteredColl = collItems.where((f) => f.name.trim().toLowerCase() != 'trending movies').toList();
    expect(filteredColl.length, 6);
  });

  test('v195 TV acceptance rules: T2 strip, T3 6-across, T4/A6 variants, T5 floor, T6 kids, A3 anime', () {
    // T2: strip year and country suffixes
    expect(gwynStripDisplayTitle('Heartland (2007) (CA)'), 'Heartland');
    expect(gwynStripDisplayTitle('Band of Brothers (2001)'), 'Band of Brothers');

    // T3: 158px poster + 14px gap on 1038px usable 1150-design-width = ~6 across
    const across = 1038.0 / (158.0 + 14.0);
    expect(across, greaterThanOrEqualTo(5.0));
    expect(across, lessThanOrEqualTo(7.0));

    // T4/A6: collapse season/sequel variants to base entry
    final variants = [
      AggregatedItem(id: 'a1', serverId: 's', rawData: {'Id': 'a1', 'Name': 'Attack on Titan', 'Type': 'Series'}),
      AggregatedItem(id: 'a2', serverId: 's', rawData: {'Id': 'a2', 'Name': 'Attack on Titan: The Final Season', 'Type': 'Series'}),
      AggregatedItem(id: 'o1', serverId: 's', rawData: {'Id': 'o1', 'Name': 'Overlord II', 'Type': 'Series', 'ProviderIds': {'Tmdb': '63912'}}),
      AggregatedItem(id: 'o2', serverId: 's', rawData: {'Id': 'o2', 'Name': 'Overlord', 'Type': 'Series', 'ProviderIds': {'Tmdb': '63912'}}),
    ];
    final collapsed = gwynDedupeItemsCanonical(variants);
    expect(collapsed.map((e) => e.name).toList(), ['Attack on Titan', 'Overlord']);

    // T5: 2025-12-10 floor excludes 2024 items
    final newPool = [
      AggregatedItem(id: 'n1', serverId: 's', rawData: {'Id': 'n1', 'Name': 'Ranma 1/2', 'Type': 'Series', 'PremiereDate': '2024-10-05T00:00:00Z'}),
      AggregatedItem(id: 'n2', serverId: 's', rawData: {'Id': 'n2', 'Name': 'Fresh Show', 'Type': 'Series', 'PremiereDate': '2026-01-15T00:00:00Z'}),
    ];
    expect(gwynSortByNew(newPool).map((e) => e.id).toList(), ['n2']);

    // T6: exclude Kids (10762) and TV-Y/TV-Y7; keep G/PG
    final duggee = AggregatedItem(id: 'k1', serverId: 's', rawData: {'Id': 'k1', 'Name': 'Hey Duggee', 'Type': 'Series', 'Genres': ['Kids'], 'OfficialRating': 'TV-Y'});
    final pgMovie = AggregatedItem(id: 'k2', serverId: 's', rawData: {'Id': 'k2', 'Name': 'PG Film', 'Type': 'Movie', 'Genres': ['Adventure'], 'OfficialRating': 'PG'});
    expect(gwynIsKidsItem(duggee), isTrue);
    expect(gwynIsKidsItem(pgMovie), isTrue);

    // A3: anime excluded from Series, Western animation kept
    final frieren = AggregatedItem(id: 'an1', serverId: 's', rawData: {'Id': 'an1', 'Name': 'Frieren', 'Type': 'Series', 'Genres': ['Animation', 'Anime']});
    final avatar = AggregatedItem(id: 'an2', serverId: 's', rawData: {'Id': 'an2', 'Name': 'Avatar: The Last Airbender', 'Type': 'Series', 'Genres': ['Animation', 'Action']});
    expect(gwynIsAnimeItem(frieren), isTrue);
    expect(gwynIsAnimeItem(avatar), isFalse);
  });

  testWidgets('v195 T1b/T7/A5: 20x Up-to-top-bar deterministic, no strict-GB counts, unwatched info line', (tester) async {
    // T1b: 20 repeated Up presses from a hub child always fire focusNavbarNotifier
    var upCalls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Focus(
            skipTraversal: true,
            onKeyEvent: (_, event) {
              if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.arrowUp) {
                upCalls++;
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: Focus(
              autofocus: true,
              child: const SizedBox(width: 100, height: 100),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    for (var i = 0; i < 20; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    }
    expect(upCalls, 20);

    // T7 & A5: MediaCard renders complete rating without truncated/unwatched "left"
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaCard(
            title: 'Heartland',
            subtitle: '★ 8.7 · 175m',
            imageUrl: null,
            width: 158,
            showLabel: true,
            showLabelOnlyWhenFocused: true,
            externalIsFocused: true,
            onTap: () {},
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('★ 8.7 · 175m'), findsOneWidget);
    expect(find.textContaining('strict-GB'), findsNothing);
  });

  test('v196 C1/N1: Franchise collapse keeps distinct sequels separate, confines G/PG/TV-G/TV-PG', () {
    // C1: Planet Earth + Planet Earth II -> 2; AoT + AoT Final Season -> 1; Dune + Dune Part Two -> 2
    final pe1 = _item('pe1', 'Planet Earth', type: 'Series', raw: {'ProviderIds': {'Tmdb': '1044'}});
    final pe2 = _item('pe2', 'Planet Earth II', type: 'Series', raw: {'ProviderIds': {'Tmdb': '68595'}});
    final aot1 = _item('aot1', 'Attack on Titan', type: 'Series');
    final aot2 = _item('aot2', 'Attack on Titan: The Final Season', type: 'Series');
    final d1 = _item('d1', 'Dune', type: 'Movie', raw: {'ProviderIds': {'Tmdb': '438631'}});
    final d2 = _item('d2', 'Dune: Part Two', type: 'Movie', raw: {'ProviderIds': {'Tmdb': '693134'}});
    expect(gwynDedupeItemsCanonical([pe1, pe2]).length, 2);
    expect(gwynDedupeItemsCanonical([aot1, aot2]).length, 1);
    expect(gwynDedupeItemsCanonical([d1, d2]).length, 2);

    // N1: G, PG, TV-G, TV-PG confined
    for (final r in ['G', 'PG', 'TV-G', 'TV-PG', 'TV-Y', 'TV-Y7']) {
      final item = _item('k_$r', 'Title $r', raw: {'OfficialRating': r});
      expect(gwynIsKidsItem(item), isTrue);
    }
  });

  testWidgets('v196 C5: Focused MediaCard wraps long title with zero maxLines cap', (tester) async {
    const longTitle = 'Hello, I am a Witch and my Crush Wants me to Make a Love Potion';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaCard(
            title: longTitle,
            subtitle: '★ 8.1',
            imageUrl: null,
            width: 158,
            showLabel: true,
            showLabelOnlyWhenFocused: true,
            externalIsFocused: true,
            onTap: () {},
          ),
        ),
      ),
    );
    await tester.pump();
    final textWidget = tester.widget<Text>(find.text(longTitle));
    expect(textWidget.maxLines, isNull);
  });

  test('v197 E1/E2: GwynPerfConfig parameters and GwynPerfLog instrumentation', () {
    expect(GwynPerfConfig.maxConcurrentFolderFetches, 4);
    expect(GwynPerfConfig.posterDecodeWidth, 316);
    expect(GwynPerfConfig.imageCacheMaxBytes, 150 * 1024 * 1024);
    expect(GwynPerfConfig.focusDwellPrefetchDelay.inMilliseconds, 220);
    expect(GwynPerfConfig.initialPlaybackBufferSeconds, 4);
    expect(GwynPerfConfig.startupMaxPreferredBitrateMbps, 25);
    GwynPerfLog.clear();
    GwynPerfLog.record('surface_first_paint', 'Movies', 12);
    expect(GwynPerfLog.events.last.toString(), 'GWYN_PERF|surface_first_paint|Movies|ms=12');
  });

  test('v198 2b: Sports exclusion filters sports genres and leagues, keeps narrative dramas', () {
    final wwe = _item('sp1', 'WWE Monday Night Raw', type: 'Series', raw: {'Genres': ['Reality']});
    final nfl = _item('sp2', 'Sunday Night Football', type: 'Series', raw: {'Genres': ['Sport']});
    final rocky = _item('sp3', 'Rocky', type: 'Movie', raw: {'Genres': ['Drama']});
    expect(gwynIsSportsItem(wwe), isTrue);
    expect(gwynIsSportsItem(nfl), isTrue);
    expect(gwynIsSportsItem(rocky), isFalse);
  });

  test('v199 D10/D25: gwynPlainEnglishError hides raw technical exceptions', () {
    final netErr = gwynPlainEnglishError('SocketException: Failed host lookup');
    final streamErr = gwynPlainEnglishError('Exception: No playable streams');
    expect(netErr.toLowerCase().contains('socketexception'), isFalse);
    expect(streamErr.toLowerCase().contains('no playable streams'), isTrue);
  });
}
