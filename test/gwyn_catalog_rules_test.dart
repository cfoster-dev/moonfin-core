import 'package:flutter_test/flutter_test.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:moonfin/preference/preference_constants.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:moonfin/data/models/aggregated_item.dart';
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
    expect(resolved.hidden, contains('Mecha'));
    expect(resolved.hidden, contains('Cyberpunk'));
  });

  test('B4: Home row specs enforce Chris 5-row isolation and Katie 12-row depth', () {
    final chris = gwynHomeRowSpecsForProfile(isKatie: false);
    final katie = gwynHomeRowSpecsForProfile(isKatie: true);
    expect(chris.length, 4); // + Continue Watching = 5
    expect(chris.any((s) => s.libraryHint == 'awen' || s.libraryHint == 'britannia' || s.libraryHint == 'documentaries'), isFalse);
    expect(katie.length, 11); // + Continue Watching = 12
    expect(katie.any((s) => s.title == 'Gaia (from Awen)'), isTrue);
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
}
