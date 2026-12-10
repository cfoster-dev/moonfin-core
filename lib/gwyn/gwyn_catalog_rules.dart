import 'package:flutter/material.dart';
import '../data/models/aggregated_item.dart';
import '../data/models/aggregated_library.dart';

/// Host-only server prefill URL (C10a: no credential-bearing config path/ID in source).
const String gwynServerPrefillUrl = 'https://lugh.tail1e7b54.ts.net:8443';

/// Minimum item floor for Browse sub-folders, Documentaries sub-topic rows, Britannia services, and Anime tiles.
const int gwynMinItemsFloor = 5;

/// Canonical Documentaries sub-topic folder names (C6: server-traced, no keyword-invented rows).
const Map<String, List<String>> gwynDocumentariesLockedSubTopics = {
  'True Crime': [
    'Serial Killers',
    'Cold Cases & Unsolved',
    'Cults & Extremism',
    'Heists & Robberies',
  ],
  'Hidden History': [
    'Lost Civilizations',
    'Secret Societies & Relics',
  ],
  'Ancient Civilizations': [
    'Ancient Egypt',
    'Greece & Rome',
  ],
  'Paranormal': [
    'Unexplained Phenomena',
    'Ghosts & Hauntings',
    'Psychic & ESP',
    'Cryptids & Monsters',
  ],
  'UFOs & Aliens': [
    'UFO Sightings & UAP',
    'Alien Abduction & Contact',
    'Ancient Astronauts',
    'Government Disclosure & Area 51',
  ],
};

const Set<String> gwynStreamingChannelNames = {
  'Netflix',
  'Apple TV+',
  'HBO Max',
  'Prime Video',
  'Hulu',
  'Disney+',
  'Paramount+',
  'Peacock',
  'Starz',
  'AMC+',
  'MGM+',
  'Crunchyroll',
  'HIDIVE',
  'Shudder',
  'Discovery+',
};

/// Canonical Anime genres for the browsable Anime Genres artwork tile section (C5).
const List<String> gwynAnimeTileGenres = [
  'Action & Adventure',
  'Science Fiction',
  'Magic & Fantasy',
  'Dark Fantasy',
  'Isekai',
  'Dungeon',
  'Psychological',
  'Survival',
  'Post-Apocalyptic',
  'Time Travel',
  'Military',
  'Supernatural',
  'Manga & LN',
  'Superpowers',
  'Martial Arts',
  'Horror',
  'Romance',
  'School Life',
  'Slice of Life',
  'Comedy',
  'Drama',
  'Mystery',
  'Thriller',
  'Mecha',
  'Virtual World',
  'Reincarnation',
  'Shounen',
  'Seinen',
  'Shoujo',
  'Josei',
  'Magical Girl',
  'Time Loop',
  'Demons',
  'Cyberpunk',
  'Space',
  'Samurai',
  'Cooking',
];

class GwynTopicRow {
  final String title;
  final List<AggregatedItem> items;
  const GwynTopicRow({required this.title, required this.items});
}

/// C1: Collapsed canonical hub entry for the top bar.
class GwynCollapsedHub {
  final String roleKey; // 'channels', 'movies', 'series', 'anime', 'collections', 'documentaries', 'britannia', 'awen'
  final String displayName;
  final int rank;
  final AggregatedLibrary primaryLibrary;
  final List<String> libraryIds;

  const GwynCollapsedHub({
    required this.roleKey,
    required this.displayName,
    required this.rank,
    required this.primaryLibrary,
    required this.libraryIds,
  });
}

/// Classifies a raw Jellyfin view name into its canonical Gwyn hub role.
/// Returns null if the view is unmapped / hidden from the locked nav bar.
({String roleKey, String displayName, int rank})? gwynClassifyViewRole(String name) {
  final n = name.trim().toLowerCase();
  if (n.contains('channel')) {
    return (roleKey: 'channels', displayName: 'Channels', rank: 0);
  }
  if (n.contains('anime')) {
    return (roleKey: 'anime', displayName: 'Anime', rank: 3);
  }
  if (n == 'movies' || n == 'movie') {
    return (roleKey: 'movies', displayName: 'Movies', rank: 1);
  }
  if (n == 'series' || n == 'shows' || n == 'tv shows') {
    return (roleKey: 'series', displayName: 'Series', rank: 2);
  }
  if (n == 'collections' || n == 'collection' || n == 'boxsets') {
    return (roleKey: 'collections', displayName: 'Collections', rank: 4);
  }
  if (n.contains('documentar')) {
    return (roleKey: 'documentaries', displayName: 'Documentaries', rank: 5);
  }
  if (n.contains('britannia')) {
    return (roleKey: 'britannia', displayName: 'Britannia', rank: 6);
  }
  if (n.contains('awen')) {
    return (roleKey: 'awen', displayName: 'Awen', rank: 7);
  }
  return null;
}

/// C1: Collapses type-split views (Channels Movies + Channels Series -> Channels;
/// Anime Movies + Anime Series -> Anime) and orders:
/// Chris: Channels, Movies, Series, Anime, Collections
/// Katie: Channels, Movies, Series, Anime, Collections, Documentaries, Britannia, Awen
List<GwynCollapsedHub> gwynCollapseNavLibraries(List<AggregatedLibrary> raw) {
  final grouped = <String, List<AggregatedLibrary>>{};
  final meta = <String, ({String displayName, int rank})>{};

  for (final lib in raw) {
    final c = gwynClassifyViewRole(lib.name);
    if (c == null) continue;
    grouped.putIfAbsent(c.roleKey, () => []).add(lib);
    meta[c.roleKey] = (displayName: c.displayName, rank: c.rank);
  }

  final hubs = <GwynCollapsedHub>[];
  for (final entry in grouped.entries) {
    final libs = entry.value;
    final m = meta[entry.key]!;
    final first = libs.first;
    final primary = AggregatedLibrary(
      id: first.id,
      name: m.displayName,
      collectionType: first.collectionType,
      serverId: first.serverId,
      primaryImageAspectRatio: first.primaryImageAspectRatio,
      imageTags: first.imageTags,
      backdropImageTags: first.backdropImageTags,
      imageItemId: first.imageItemId,
    );
    hubs.add(
      GwynCollapsedHub(
        roleKey: entry.key,
        displayName: m.displayName,
        rank: m.rank,
        primaryLibrary: primary,
        libraryIds: libs.map((l) => l.id).toList(growable: false),
      ),
    );
  }
  hubs.sort((a, b) => a.rank.compareTo(b.rank));
  return hubs;
}

/// C2: Exact hub role lookup for Home row binding (never first substring match).
T? gwynFindLibraryByRole<T>(
  Iterable<T> views,
  String roleKey,
  String Function(T) nameOf,
) {
  final target = roleKey.trim().toLowerCase();
  for (final v in views) {
    final c = gwynClassifyViewRole(nameOf(v));
    if (c != null && c.roleKey == target) return v;
  }
  return null;
}

/// C6: Server-traced Documentaries sub-topic rows.
/// Matches server sub-topic folders under a Documentaries topic against locked names,
/// preserving real counts (`minItems >= 5`), and reporting any unmapped/extra folders.
({List<GwynTopicRow> rows, List<String> extraServerFolders}) resolveDocumentariesServerSubTopics(
  String topicName,
  List<AggregatedItem> subFolders,
  Map<String, List<AggregatedItem>> loadedChildren, {
  int minItems = gwynMinItemsFloor,
}) {
  final locked = gwynDocumentariesLockedSubTopics[topicName] ?? const <String>[];
  final lockedLower = locked.map((s) => s.toLowerCase()).toSet();
  final rows = <GwynTopicRow>[];
  final extra = <String>[];

  for (final targetName in locked) {
    final matches = subFolders.where(
      (f) => f.name.trim().toLowerCase() == targetName.toLowerCase(),
    );
    if (matches.isEmpty) continue;
    final folder = matches.first;
    final kids = loadedChildren[folder.id] ?? const [];
    if (kids.length >= minItems) {
      rows.add(GwynTopicRow(title: targetName, items: gwynSortByPopularityOrRating(kids)));
    }
  }

  for (final f in subFolders) {
    if (!lockedLower.contains(f.name.trim().toLowerCase())) {
      extra.add(f.name);
    }
  }
  return (rows: rows, extraServerFolders: extra);
}

/// Backward-compatible wrapper used in existing unit tests when only item lists are provided.
List<GwynTopicRow> buildDocumentariesSubTopicRows(
  String topicName,
  List<AggregatedItem> items, {
  int minItems = gwynMinItemsFloor,
}) {
  final locked = gwynDocumentariesLockedSubTopics[topicName];
  if (locked == null || items.isEmpty) return const [];
  final rows = <GwynTopicRow>[];
  for (final subName in locked) {
    final subLower = subName.toLowerCase();
    final matched = items.where((item) {
      final parentName = (item.rawData['ParentName'] ?? '').toString().toLowerCase();
      final hay = '${item.name} ${item.overview ?? ''}'.toLowerCase();
      return parentName == subLower ||
          subLower.split(RegExp(r'[\s&]+')).any((tok) => tok.length >= 4 && hay.contains(tok));
    }).toList();
    if (matched.length >= minItems) {
      rows.add(GwynTopicRow(title: subName, items: matched));
    }
  }
  return rows;
}

/// Orders Channel Detail items into ROW 1 = Top 10 Movies, ROW 2 = Top 10 Series (C3).
List<GwynTopicRow> buildChannelTop10RowsFromQueries({
  required List<AggregatedItem> movieItems,
  required List<AggregatedItem> seriesItems,
}) {
  final movies = gwynSortByPopularityOrRating(
    movieItems.where((i) => (i.type ?? '').toLowerCase() == 'movie').toList(),
  ).take(10).toList();
  final series = gwynSortByPopularityOrRating(
    seriesItems.where((i) => (i.type ?? '').toLowerCase() == 'series').toList(),
  ).take(10).toList();
  return [
    if (movies.isNotEmpty) GwynTopicRow(title: 'Top 10 Movies', items: movies),
    if (series.isNotEmpty) GwynTopicRow(title: 'Top 10 Series', items: series),
  ];
}

/// Orders combined Channel Detail items into ROW 1 = Top 10 Movies, ROW 2 = Top 10 Series.
List<GwynTopicRow> buildChannelTop10Rows(List<AggregatedItem> items) =>
    buildChannelTop10RowsFromQueries(movieItems: items, seriesItems: items);

/// Filters out Browse sub-folders whose known child count is below [minItems].
List<AggregatedItem> filterBrowseMinItems(
  List<AggregatedItem> items, {
  int minItems = gwynMinItemsFloor,
}) {
  return items.where((item) {
    final isFolder = (item.type ?? '').toLowerCase() == 'folder' ||
        (item.type ?? '').toLowerCase() == 'collectionfolder' ||
        (item.type ?? '').toLowerCase() == 'boxset';
    if (!isFolder) return true;
    final rawCount = item.rawData['ChildCount'] ?? item.rawData['RecursiveItemCount'];
    if (rawCount is int && rawCount > 0 && rawCount < minItems) {
      return false;
    }
    return true;
  }).toList();
}

/// Returns ANIME·MOVIE / ANIME·SERIES / MOVIE / SERIES badge text for an item.
String gwynTypeBadgeLabel(AggregatedItem item, {bool inAnimeHub = false}) {
  final t = (item.type ?? '').toLowerCase();
  if (t == 'folder' || t == 'collectionfolder' || t == 'boxset') {
    return 'TOPIC';
  }
  if (inAnimeHub) {
    if (t == 'movie') return 'ANIME·MOVIE';
    if (t == 'series' || t == 'episode') return 'ANIME·SERIES';
    return '';
  }
  if (t == 'movie') return 'MOVIE';
  if (t == 'series') return 'SERIES';
  if (t == 'episode') return 'EPISODE';
  return '';
}

/// T2: Strip trailing year "(YYYY)" and country "(CA)/(US)/(UK)/(GB)/(JP)/(AU)" suffixes from display titles.
String gwynStripDisplayTitle(String raw) {
  var s = raw.trim();
  final suffixPattern = RegExp(
    r'(?:\s*\((?:19\d{2}|20\d{2}|[A-Z]{2})\))+\s*$',
  );
  while (suffixPattern.hasMatch(s)) {
    s = s.replaceFirst(suffixPattern, '').trim();
  }
  return s.isEmpty ? raw.trim() : s;
}

/// C1: Normalize title to base series key, stripping ONLY explicit season
/// markers ("Season 2", "The Final Season", "Cour 2", ": Final Season", etc.).
/// Distinct sequels ("Planet Earth II", "Dune Part Two") stay separate.
String gwynFranchiseNormalizedName(String raw) {
  var s = gwynStripDisplayTitle(raw).toLowerCase();
  s = s.replaceAll(
    RegExp(
      r'[:\-–—]\s*(?:the\s+)?(?:final\s+season|\d+(?:st|nd|rd|th)\s+season|season\s+\d+|cour\s+\d+).*$',
    ),
    '',
  );
  s = s.replaceAll(
    RegExp(
      r'\s+(?:the\s+)?(?:final\s+season|\d+(?:st|nd|rd|th)\s+season|season\s+\d+|cour\s+\d+)\s*$',
    ),
    '',
  );
  return s.replaceAll(RegExp(r'[^a-z0-9]+'), '');
}

/// N1: Confine Kids genre (10762) and G / PG / TV-G / TV-PG / TV-Y / TV-Y7 certifications
/// to the Kids genre selection only.
bool gwynIsKidsItem(AggregatedItem item) {
  final genres = (item.rawData['Genres'] as List?)
          ?.map((e) => e.toString().trim().toLowerCase())
          .toList() ??
      const <String>[];
  if (genres.contains('kids') || genres.contains('children')) return true;
  final rating = (item.rawData['OfficialRating'] ?? '').toString().trim().toUpperCase();
  return rating == 'G' ||
      rating == 'PG' ||
      rating == 'TV-G' ||
      rating == 'TV-PG' ||
      rating == 'TV-Y' ||
      rating == 'TV-Y7' ||
      rating == 'TV-Y7-FV';
}

/// A3: True when item carries the Anime genre/provenance (AniList/Kitsu/MAL),
/// leaving Western animation (e.g. Avatar: The Last Airbender) false.
bool gwynIsAnimeItem(AggregatedItem item) {
  final genres = (item.rawData['Genres'] as List?)
          ?.map((e) => e.toString().trim().toLowerCase())
          .toList() ??
      const <String>[];
  return genres.contains('anime');
}

/// 2b Sports Exclusion: exclude sports genres, leagues, wrestling, live/event sports, and sports talk.
const Set<String> gwynSportsGenres = {
  'sport',
  'sports',
  'wrestling',
  'football',
  'soccer',
  'boxing',
  'ufc',
  'mma',
  'racing',
  'motorsport',
  'basketball',
  'baseball',
  'hockey',
  'tennis',
  'golf',
  'cricket',
  'rugby',
  'olympics',
};

final RegExp gwynSportsTitlePattern = RegExp(
  r'\b(wwe|aew|ufc|nfl|nba|mlb|nhl|mls|ncaa|fifa|uefa|premier league|champions league|la liga|bundesliga|serie a|formula 1|f1|nascar|motogp|indycar|wrestlemania|summerslam|royal rumble|smackdown|monday night raw|sportscenter|sportsnight|first take|undisputed|espn|fox sports|match of the day)\b',
  caseSensitive: false,
);

bool gwynIsSportsItem(AggregatedItem item) {
  final genres = (item.rawData['Genres'] as List?)
          ?.map((e) => e.toString().trim().toLowerCase())
          .toList() ??
      const <String>[];
  if (genres.any(gwynSportsGenres.contains)) return true;
  return gwynSportsTitlePattern.hasMatch(item.name);
}

/// Canonical identity key for deduping merged catalogs (IMDb/TMDB/series-season family).
String gwynCanonicalItemKey(AggregatedItem item) {
  final pids = item.rawData['ProviderIds'];
  final t = (item.type ?? '').toLowerCase();
  if (pids is Map) {
    final imdb = (pids['Imdb'] ?? pids['imdb'])?.toString().trim();
    if (imdb != null && imdb.isNotEmpty) return 'imdb:$imdb';
    final tmdb = (pids['Tmdb'] ?? pids['tmdb'])?.toString().trim();
    if (tmdb != null && tmdb.isNotEmpty) return 'tmdb:$t:$tmdb';
  }
  final normFranchise = gwynFranchiseNormalizedName(item.name);
  if (t == 'series' && normFranchise.isNotEmpty) {
    return 'series-franchise:$normFranchise';
  }
  if (normFranchise.isNotEmpty) return 'title:$t:$normFranchise';
  return 'id:${item.id}';
}

List<AggregatedItem> gwynDedupeItemsCanonical(Iterable<AggregatedItem> items) {
  final byKey = <String, AggregatedItem>{};
  final order = <String>[];
  for (final item in items) {
    final key = gwynCanonicalItemKey(item);
    final existing = byKey[key];
    if (existing == null) {
      byKey[key] = item;
      order.add(key);
    } else if (gwynStripDisplayTitle(item.name).length <
        gwynStripDisplayTitle(existing.name).length) {
      // Prefer base entry without season/sequel suffix when both exist.
      byKey[key] = item;
    }
  }
  return [for (final k in order) byKey[k]!];
}

/// A6: Reorder items minimally so no two adjacent items share a franchise key.
List<AggregatedItem> gwynPreventFranchiseAdjacency(List<AggregatedItem> items) {
  if (items.length < 2) return items;
  final pool = [...items];
  final out = <AggregatedItem>[];
  String? lastKey;
  while (pool.isNotEmpty) {
    var pickIdx = pool.indexWhere(
      (it) => gwynFranchiseNormalizedName(it.name) != lastKey,
    );
    if (pickIdx < 0) pickIdx = 0;
    final picked = pool.removeAt(pickIdx);
    out.add(picked);
    lastKey = gwynFranchiseNormalizedName(picked.name);
  }
  return out;
}

List<GwynTopicRow> gwynDedupeRowsAcrossScreen(List<GwynTopicRow> rows) {
  final seen = <String>{};
  final out = <GwynTopicRow>[];
  for (final row in rows) {
    final unique = <AggregatedItem>[];
    for (final item in row.items) {
      if (seen.add(gwynCanonicalItemKey(item))) {
        unique.add(item);
      }
    }
    if (unique.isNotEmpty) {
      out.add(GwynTopicRow(title: row.title, items: unique));
    }
  }
  return out;
}

double _numMeta(AggregatedItem item, String key) {
  final v = item.rawData[key];
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v) ?? 0.0;
  return 0.0;
}

DateTime _dateMeta(AggregatedItem item) {
  final pd = item.rawData['PremiereDate']?.toString();
  final py = item.rawData['ProductionYear'];
  final dt = DateTime.tryParse(pd ?? '');
  if (dt != null) return dt;
  if (py is num && py > 1800) return DateTime(py.toInt(), 1, 1);
  final dc = item.rawData['DateCreated']?.toString();
  return DateTime.tryParse(dc ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0);
}

/// B1/C3: Real popularity/rating ranking (CommunityRating desc -> CriticRating desc -> Year desc -> Name).
List<AggregatedItem> gwynSortByPopularityOrRating(List<AggregatedItem> items) {
  final copy = [...items];
  copy.sort((a, b) {
    final rCmp = _numMeta(b, 'CommunityRating').compareTo(_numMeta(a, 'CommunityRating'));
    if (rCmp != 0) return rCmp;
    final cCmp = _numMeta(b, 'CriticRating').compareTo(_numMeta(a, 'CriticRating'));
    if (cCmp != 0) return cCmp;
    final yCmp = _numMeta(b, 'ProductionYear').compareTo(_numMeta(a, 'ProductionYear'));
    if (yCmp != 0) return yCmp;
    return a.name.compareTo(b.name);
  });
  return copy;
}

/// T5: Real New ranking (12-month floor >= 2025-12-10, DateCreated / PremiereDate desc -> Name).
List<AggregatedItem> gwynSortByNew(List<AggregatedItem> items) {
  final cutoff = DateTime(2025, 12, 10);
  final pool = items.where((i) => !_dateMeta(i).isBefore(cutoff)).toList();
  pool.sort((a, b) {
    final dCmp = _dateMeta(b).compareTo(_dateMeta(a));
    if (dCmp != 0) return dCmp;
    return a.name.compareTo(b.name);
  });
  return pool;
}

/// C4: Exact locked 9 British services for Britannia By Service grouping (>=5, provider GB origin).
const List<String> gwynBritanniaServices = [
  'BBC iPlayer',
  'ITVX',
  'Channel 4',
  'BritBox',
  'Acorn TV',
  'BBC Select',
  'PBS Masterpiece',
  'PBS',
  'MHz Choice',
];

bool _isGbToken(String s) {
  final v = s.trim().toLowerCase();
  return v == 'gb' ||
      v == 'uk' ||
      v == 'united kingdom' ||
      v == 'great britain' ||
      v == 'england' ||
      v == 'scotland' ||
      v == 'wales' ||
      v == 'northern ireland';
}

/// Britannia GB-origin rule:
/// - By Service shelves (`allowDocumentaries: true, trustProviderGbOrigin: true`):
///   documentaries are included and TMDB `with_origin_country=GB` is trusted when
///   `ProductionLocations` is empty or contains GB/UK (only explicit non-GB-only locations are excluded).
/// - Curated Britannia rows (`allowDocumentaries: false, trustProviderGbOrigin: false`):
///   `ProductionLocations` must be present with GB/UK primary, and documentaries are excluded.
bool gwynIsStrictGbItem(
  AggregatedItem item, {
  bool allowDocumentaries = false,
  bool trustProviderGbOrigin = false,
}) {
  final lowerName = item.name.toLowerCase();
  if (lowerName.contains('british documentaries')) return false;
  if (!allowDocumentaries) {
    final genres = (item.rawData['Genres'] as List?)
            ?.map((e) => e.toString().toLowerCase())
            .toList() ??
        const [];
    if (genres.contains('documentary')) return false;
  }

  final locs = item.rawData['ProductionLocations'];
  if (locs is! List || locs.isEmpty) {
    return trustProviderGbOrigin;
  }
  if (trustProviderGbOrigin) {
    return locs.any((e) => _isGbToken(e.toString()));
  }
  final primary = locs.first.toString();
  return _isGbToken(primary);
}

String _britanniaCanonicalKey(AggregatedItem item) {
  final type = (item.type ?? '').toLowerCase();
  final pids = item.rawData['ProviderIds'];
  if (pids is Map) {
    final tmdb = pids['Tmdb']?.toString().trim() ?? '';
    if (tmdb.isNotEmpty) return '$type:tmdb:$tmdb';
    final imdb = pids['Imdb']?.toString().trim() ?? '';
    if (imdb.isNotEmpty) return '$type:imdb:$imdb';
  }
  return '$type:id:${item.id}';
}

List<AggregatedItem> filterByMediaType(List<AggregatedItem> items, String targetType) {
  final t = targetType.toLowerCase();
  return items.where((i) => (i.type ?? '').toLowerCase() == t).toList();
}

/// C4: Groups Britannia folders/items by the locked 8 services (>= minItems, strict-GB).
List<GwynTopicRow> buildBritanniaServiceGroups(
  List<AggregatedItem> folders,
  Map<String, List<AggregatedItem>> loadedChildren, {
  int minItems = gwynMinItemsFloor,
}) {
  final rows = <GwynTopicRow>[];
  for (final service in gwynBritanniaServices) {
    final sLower = service.toLowerCase();
    final collected = <AggregatedItem>[];
    final seenKeys = <String>{};

    void tryAdd(AggregatedItem item) {
      if (!gwynIsStrictGbItem(item, allowDocumentaries: true, trustProviderGbOrigin: true)) return;
      final key = _britanniaCanonicalKey(item);
      if (seenKeys.add(key)) {
        collected.add(item);
      }
    }

    // Match explicit service folders only (excluding British Documentaries and substring collisions like PBS vs PBS Masterpiece)
    final matchingFolders = folders.where((f) {
      final fn = f.name.trim().toLowerCase();
      if (fn.contains('documentar')) return false;
      return fn == sLower ||
          fn == '$sLower series' ||
          fn == '$sLower movies';
    });
    for (final f in matchingFolders) {
      final kids = loadedChildren[f.id] ?? const [];
      for (final item in kids) {
        tryAdd(item);
      }
    }

    if (collected.length >= minItems) {
      rows.add(GwynTopicRow(title: service, items: gwynSortByPopularityOrRating(collected)));
    }
  }
  return rows;
}

const Map<String, String> gwynAnimeGenreAliases = <String, String>{
  'action': 'Action & Adventure',
  'fantasy': 'Magic & Fantasy',
  'sci-fi': 'Science Fiction',
};

/// B6: Maps Anime Movies short genre names (Action, Fantasy, Sci-Fi) to canonical tile names.
String gwynCanonicalAnimeGenreName(String rawName) {
  final trimmed = rawName.trim();
  return gwynAnimeGenreAliases[trimmed.toLowerCase()] ?? trimmed;
}

/// C5/B6: Resolves all Anime genre tiles (Series + Movies) with alias mapping and
/// real counts >= minItems, returning all matching folders (47 when Series+Movies loaded).
({
  List<({String canonicalName, AggregatedItem folder, List<AggregatedItem> folders, int count})> visible,
  List<String> hidden,
  List<String> tilesWithoutServerFolder,
  List<String> serverFoldersWithoutTile,
  int foldersMapped,
}) resolveAnimeGenreTiles(
  List<AggregatedItem> folders,
  Map<String, List<AggregatedItem>> loadedChildren, {
  int minItems = gwynMinItemsFloor,
}) {
  final visible = <({String canonicalName, AggregatedItem folder, List<AggregatedItem> folders, int count})>[];
  final hidden = <String>[];
  final tilesWithoutServerFolder = <String>[];
  final tileLower = gwynAnimeTileGenres.map((g) => g.toLowerCase()).toSet();
  var foldersMapped = 0;

  for (final genre in gwynAnimeTileGenres) {
    final matches = folders
        .where((f) => gwynCanonicalAnimeGenreName(f.name).toLowerCase() == genre.toLowerCase())
        .toList();
    if (matches.isEmpty) {
      hidden.add(genre);
      tilesWithoutServerFolder.add(genre);
      continue;
    }
    var count = 0;
    final seenIds = <String>{};
    var hasLoaded = false;
    for (final folder in matches) {
      final loaded = loadedChildren[folder.id];
      if (loaded != null) {
        hasLoaded = true;
        for (final item in loaded) {
          if (seenIds.add(item.id)) count++;
        }
      } else {
        final rawCount = folder.rawData['ChildCount'] ?? folder.rawData['RecursiveItemCount'];
        count += rawCount is int ? rawCount : 0;
      }
    }
    if (!hasLoaded && count == 0) {
      for (final folder in matches) {
        final rawCount = folder.rawData['ChildCount'] ?? folder.rawData['RecursiveItemCount'];
        count += rawCount is int ? rawCount : 0;
      }
    }
    foldersMapped += matches.length;
    if (count >= minItems) {
      visible.add((canonicalName: genre, folder: matches.first, folders: matches, count: count));
    } else {
      hidden.add('$genre ($count)');
    }
  }

  visible.sort((a, b) => a.canonicalName.toLowerCase().compareTo(b.canonicalName.toLowerCase()));

  final serverFoldersWithoutTile = folders
      .map((f) => f.name)
      .where((name) => !tileLower.contains(gwynCanonicalAnimeGenreName(name).toLowerCase()))
      .toList();

  return (
    visible: visible,
    hidden: hidden,
    tilesWithoutServerFolder: tilesWithoutServerFolder,
    serverFoldersWithoutTile: serverFoldersWithoutTile,
    foldersMapped: foldersMapped,
  );
}

/// A6: Disjointly partitions Collection leaf items into lock-ordered type blocks:
/// Movies -> Series -> Anime (plus Katie's Documentaries, Britannia, Awen).
/// Each item appears in at most one block; generic 'Animation' alone is not Anime.
List<GwynTopicRow> gwynPartitionCollectionBlocks(
  List<AggregatedItem> items, {
  Set<String> knownAnimeIds = const <String>{},
  Set<String> knownDocIds = const <String>{},
  Set<String> knownAwenIds = const <String>{},
  bool includeKatieBlocks = false,
}) {
  final movies = <AggregatedItem>[];
  final series = <AggregatedItem>[];
  final anime = <AggregatedItem>[];
  final docs = <AggregatedItem>[];
  final brit = <AggregatedItem>[];
  final awen = <AggregatedItem>[];

  bool hasExactGenre(AggregatedItem item, String gLower) {
    final gs = (item.rawData['Genres'] as List?)?.map((e) => e.toString().trim().toLowerCase()) ?? const [];
    return gs.contains(gLower);
  }

  final seen = <String>{};
  for (final item in items) {
    if (!seen.add(item.id)) continue;
    final t = (item.type ?? '').toLowerCase();
    if (t == 'folder' || t == 'collectionfolder' || t == 'boxset') continue;

    final isAnime = knownAnimeIds.contains(item.id) || hasExactGenre(item, 'anime');
    if (isAnime) {
      anime.add(item);
      continue;
    }
    final isDoc = knownDocIds.contains(item.id) || hasExactGenre(item, 'documentary');
    if (includeKatieBlocks && isDoc) {
      docs.add(item);
      continue;
    }
    if (includeKatieBlocks && gwynIsStrictGbItem(item)) {
      brit.add(item);
      continue;
    }
    if (includeKatieBlocks && knownAwenIds.contains(item.id)) {
      awen.add(item);
      continue;
    }
    if (t == 'movie') {
      movies.add(item);
    } else if (t == 'series') {
      series.add(item);
    }
  }

  return <GwynTopicRow>[
    if (movies.isNotEmpty) GwynTopicRow(title: 'Movies', items: movies),
    if (series.isNotEmpty) GwynTopicRow(title: 'Series', items: series),
    if (anime.isNotEmpty) GwynTopicRow(title: 'Anime', items: anime),
    if (docs.isNotEmpty) GwynTopicRow(title: 'Documentaries', items: docs),
    if (brit.isNotEmpty) GwynTopicRow(title: 'Britannia', items: brit),
    if (awen.isNotEmpty) GwynTopicRow(title: 'Awen', items: awen),
  ];
}


const List<String> gwynLockedDocumentariesTopics = <String>[
  'True Crime',
  'Hidden History',
  'Ancient Civilizations',
  'Paranormal',
  'UFOs & Aliens',
];

/// B8: Filters Documentaries topics to the locked five in locked order,
/// excluding General-folder extras (Nature, Space & Cosmos, etc.).
List<AggregatedItem> gwynFilterDocumentariesTopics(List<AggregatedItem> topics) {
  final byLower = <String, AggregatedItem>{};
  for (final t in topics) {
    byLower.putIfAbsent(t.name.trim().toLowerCase(), () => t);
  }
  final out = <AggregatedItem>[];
  for (final name in gwynLockedDocumentariesTopics) {
    final hit = byLower[name.toLowerCase()];
    if (hit != null) out.add(hit);
  }
  return out;
}

/// C6: Filters and orders Awen topics: Gaia first, Sound Healing cut.
List<AggregatedItem> gwynOrderAwenTopics(List<AggregatedItem> topics) {
  final filtered = topics
      .where((f) => !f.name.toLowerCase().contains('sound healing'))
      .toList();
  return [
    ...filtered.where((f) => f.name.trim().toLowerCase() == 'gaia'),
    ...filtered.where((f) => f.name.trim().toLowerCase() != 'gaia'),
  ];
}

/// C2: Locked per-profile Home row specs.
/// Chris (5 rows incl. CW): Trending Movies, Trending Series, New Movies, New Series.
/// Katie (14 rows incl. CW): adds British Series, British Movies, Gaia, Spirituality,
/// Paranormal, True Crime, Hidden History, Ancient Civilizations, UFOs & Aliens.
class GwynHomeRowSpec {
  final String id;
  final String title;
  final String libraryHint;
  final String? subfolderHint;
  final String? includeItemType;
  final String sortBy;
  final String sortOrder;
  const GwynHomeRowSpec({
    required this.id,
    required this.title,
    required this.libraryHint,
    this.subfolderHint,
    this.includeItemType,
    required this.sortBy,
    required this.sortOrder,
  });
}

List<GwynHomeRowSpec> gwynHomeRowSpecsForProfile({required bool isKatie}) {
  const trending = [
    GwynHomeRowSpec(
      id: 'gwyn_trending_movies',
      title: 'Trending Movies',
      libraryHint: 'movies',
      includeItemType: 'Movie',
      sortBy: 'CommunityRating,PremiereDate',
      sortOrder: 'Descending',
    ),
    GwynHomeRowSpec(
      id: 'gwyn_trending_series',
      title: 'Trending Series',
      libraryHint: 'series',
      includeItemType: 'Series',
      sortBy: 'CommunityRating,PremiereDate',
      sortOrder: 'Descending',
    ),
  ];
  if (!isKatie) {
    return const [
      ...trending,
      GwynHomeRowSpec(
        id: 'gwyn_new_movies',
        title: 'New Movies',
        libraryHint: 'movies',
        includeItemType: 'Movie',
        sortBy: 'PremiereDate,ProductionYear',
        sortOrder: 'Descending',
      ),
      GwynHomeRowSpec(
        id: 'gwyn_new_series',
        title: 'New Series',
        libraryHint: 'series',
        includeItemType: 'Series',
        sortBy: 'PremiereDate,ProductionYear',
        sortOrder: 'Descending',
      ),
    ];
  }

  // K1: Katie = Continue Watching + 11 locked rows (no New Movies / New Series).
  return const [
    ...trending,
    GwynHomeRowSpec(
      id: 'gwyn_british_series',
      title: 'British Series',
      libraryHint: 'britannia',
      includeItemType: 'Series',
      sortBy: 'CommunityRating,PremiereDate',
      sortOrder: 'Descending',
    ),
    GwynHomeRowSpec(
      id: 'gwyn_british_movies',
      title: 'British Movies',
      libraryHint: 'britannia',
      includeItemType: 'Movie',
      sortBy: 'CommunityRating,PremiereDate',
      sortOrder: 'Descending',
    ),
    GwynHomeRowSpec(
      id: 'gwyn_awen_gaia',
      title: 'Gaia',
      libraryHint: 'awen',
      subfolderHint: 'gaia',
      sortBy: 'CommunityRating,PremiereDate',
      sortOrder: 'Descending',
    ),
    GwynHomeRowSpec(
      id: 'gwyn_awen_spirituality',
      title: 'Spirituality',
      libraryHint: 'awen',
      subfolderHint: 'spirituality',
      sortBy: 'CommunityRating,PremiereDate',
      sortOrder: 'Descending',
    ),
    GwynHomeRowSpec(
      id: 'gwyn_doc_paranormal',
      title: 'Paranormal',
      libraryHint: 'documentaries',
      subfolderHint: 'paranormal',
      sortBy: 'CommunityRating,PremiereDate',
      sortOrder: 'Descending',
    ),
    GwynHomeRowSpec(
      id: 'gwyn_doc_true_crime',
      title: 'True Crime',
      libraryHint: 'documentaries',
      subfolderHint: 'true crime',
      sortBy: 'CommunityRating,PremiereDate',
      sortOrder: 'Descending',
    ),
    GwynHomeRowSpec(
      id: 'gwyn_doc_hidden_history',
      title: 'Hidden History',
      libraryHint: 'documentaries',
      subfolderHint: 'hidden history',
      sortBy: 'CommunityRating,PremiereDate',
      sortOrder: 'Descending',
    ),
    GwynHomeRowSpec(
      id: 'gwyn_doc_ancient_civ',
      title: 'Ancient Civilizations',
      libraryHint: 'documentaries',
      subfolderHint: 'ancient civilizations',
      sortBy: 'CommunityRating,PremiereDate',
      sortOrder: 'Descending',
    ),
    GwynHomeRowSpec(
      id: 'gwyn_doc_ufos',
      title: 'UFOs & Aliens',
      libraryHint: 'documentaries',
      subfolderHint: 'ufos',
      sortBy: 'CommunityRating,PremiereDate',
      sortOrder: 'Descending',
    ),
  ];
}

/// Client R4 guard: rejects empty payloads and any row that shrinks below 50%
/// of its last-good item count (`freshCount * 2 < lastGoodCount`).
bool gwynPassesRowCountGuard({
  required int lastGoodCount,
  required int freshCount,
}) {
  if (freshCount <= 0) return false;
  if (lastGoodCount <= 0) return true;
  return freshCount * 2 >= lastGoodCount;
}

/// Deterministic 64-bit FNV-1a hex digest for collision-free cache filenames.
String gwynStableHashHex(String input) {
  var hash = 0xcbf29ce484222325;
  const prime = 0x100000001b3;
  for (final codeUnit in input.codeUnits) {
    hash ^= codeUnit;
    hash = (hash * prime) & 0xffffffffffffffff;
  }
  return hash.toRadixString(16).padLeft(16, '0');
}

/// Piece 1: Locked Gwyn top bar Material icons by library role.
IconData? gwynTopBarIconForLibraryName(String name) {
  final c = gwynClassifyViewRole(name);
  if (c == null) return null;
  return switch (c.roleKey) {
    'channels' => Icons.grid_view_rounded,
    'movies' => Icons.movie_rounded,
    'series' => Icons.video_library_rounded,
    'anime' => Icons.auto_awesome,
    'collections' => Icons.layers_rounded,
    'documentaries' => Icons.public,
    'britannia' => Icons.workspace_premium,
    'awen' => Icons.nightlight_round,
    _ => null,
  };
}

/// FIX 2: Maps any server view name (e.g. "Anime Series") to its locked hub heading.
String gwynCanonicalHubTitle(String rawName) {
  final c = gwynClassifyViewRole(rawName);
  if (c != null) return c.displayName;
  return rawName;
}

/// B5: Maps a release year (or folder name) to a canonical decade label.
String? gwynDecadeBucketForYear(int? year) {
  if (year == null || year < 1900 || year > 2099) return null;
  if (year >= 2020) return '2020s';
  if (year >= 2010) return '2010s';
  if (year >= 2000) return '2000s';
  if (year >= 1990) return '1990s';
  if (year >= 1980) return '1980s';
  return '1970s & Earlier';
}

String? _decadeBucketForFolderName(String name) {
  final lower = name.toLowerCase();
  if (lower.contains('2020')) return '2020s';
  if (lower.contains('2010')) return '2010s';
  if (lower.contains('2000')) return '2000s';
  if (lower.contains('1990') || lower.contains('90s')) return '1990s';
  if (lower.contains('1980') || lower.contains('80s')) return '1980s';
  if (lower.contains('1970') || lower.contains('70s') || lower.contains('before 1980')) {
    return '1970s & Earlier';
  }
  if (lower.contains('cult classic') || lower == 'classic movies') {
    return 'Cult Classics';
  }
  final yearMatch = RegExp(r'\b(19\d\d|20[0-2]\d)\b').firstMatch(lower);
  if (yearMatch != null) {
    return gwynDecadeBucketForYear(int.tryParse(yearMatch.group(1)!));
  }
  return null;
}

int? _itemProductionYear(AggregatedItem item) {
  final py = item.rawData['ProductionYear'];
  if (py is int) return py;
  if (py is num) return py.toInt();
  final pd = (item.rawData['PremiereDate'] ?? '').toString();
  if (pd.length >= 4) return int.tryParse(pd.substring(0, 4));
  return null;
}

/// B5: Resolves type-pure Decade groups from decade/year/classics folders and
/// loaded items' ProductionYear / PremiereDate so Movies, Series, and Anime
/// Decades tabs always render real counts and type-pure interiors.
List<GwynTopicRow> gwynResolveDecadeGroups(
  List<AggregatedItem> topFolders,
  Map<String, List<AggregatedItem>> childrenByFolderId, {
  String? mediaTypeFilter,
}) {
  const order = <String>[
    '2020s',
    '2010s',
    '2000s',
    '1990s',
    '1980s',
    '1970s & Earlier',
    'Cult Classics',
  ];
  final buckets = <String, List<AggregatedItem>>{};
  final seenByBucket = <String, Set<String>>{};

  void addItem(String bucket, AggregatedItem item) {
    final t = (item.type ?? '').toLowerCase();
    if (t == 'folder' || t == 'collectionfolder' || t == 'boxset') return;
    if (mediaTypeFilter != null) {
      if (filterByMediaType([item], mediaTypeFilter).isEmpty) return;
    }
    final seen = seenByBucket.putIfAbsent(bucket, () => <String>{});
    if (seen.add(item.id)) {
      buckets.putIfAbsent(bucket, () => <AggregatedItem>[]).add(item);
    }
  }

  for (final top in topFolders) {
    final topBucket = _decadeBucketForFolderName(top.name);
    final kids = childrenByFolderId[top.id] ?? const <AggregatedItem>[];
    for (final k in kids) {
      final kt = (k.type ?? '').toLowerCase();
      if (kt == 'folder' || kt == 'collectionfolder' || kt == 'boxset') {
        final subBucket = _decadeBucketForFolderName(k.name) ?? topBucket;
        final subKids = childrenByFolderId[k.id] ?? const <AggregatedItem>[];
        for (final sk in subKids) {
          final bucket = subBucket ?? gwynDecadeBucketForYear(_itemProductionYear(sk));
          if (bucket != null) addItem(bucket, sk);
        }
      } else {
        final bucket = topBucket ?? gwynDecadeBucketForYear(_itemProductionYear(k));
        if (bucket != null) addItem(bucket, k);
      }
    }
  }

  return [
    for (final label in order)
      if ((buckets[label] ?? const <AggregatedItem>[]).isNotEmpty)
        GwynTopicRow(
          title: label,
          items: gwynSortByPopularityOrRating(buckets[label]!),
        ),
  ];
}

/// D10/D25: Converts technical exceptions into plain-English user messages.
String gwynPlainEnglishError(Object error) {
  final raw = error.toString().trim();
  final lower = raw.toLowerCase();
  if (lower.contains('no stream') ||
      lower.contains('no playable') ||
      lower.contains('no media source')) {
    return 'No playable streams are available for this title right now. Please try again shortly.';
  }
  if (lower.contains('socketexception') ||
      lower.contains('dioexception') ||
      lower.contains('timeout') ||
      lower.contains('failed host lookup') ||
      lower.contains('connection refused') ||
      lower.contains('connection reset') ||
      lower.contains('network is unreachable') ||
      lower.contains('502') ||
      lower.contains('503') ||
      lower.contains('504')) {
    return 'Unable to reach the server right now. Please try again.';
  }
  if (lower.contains('401') || lower.contains('403') || lower.contains('unauthorized')) {
    return 'Your session needs to be refreshed. Please sign in again.';
  }
  return 'Something went wrong loading this content. Please try again.';
}
