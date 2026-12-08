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
      _item('1', 'Alpha Movie', type: 'Movie', raw: {'CommunityRating': 6.1, 'DateCreated': '2020-01-01T00:00:00Z'}),
      _item('2', 'Zebra Movie', type: 'Movie', raw: {'CommunityRating': 9.4, 'DateCreated': '2025-05-01T00:00:00Z'}),
      _item('3', 'Beta Movie', type: 'Movie', raw: {'CommunityRating': 8.2, 'DateCreated': '2023-03-01T00:00:00Z'}),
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
}
