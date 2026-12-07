import '../data/models/aggregated_item.dart';

/// Locked Gwyn server prefill URL (AIOMetadata Jellyfin endpoint on lugh).
const String gwynServerPrefillUrl =
    'https://lugh.tail1e7b54.ts.net:8443/jellyfin/5278fcd9-b702-465e-a42b-175e7d6f494d';

/// Minimum item floor for Browse sub-folders and Documentaries sub-topic rows.
const int gwynMinItemsFloor = 5;

/// Sub-topic keyword rules for the 5 Documentaries topics (Katie).
const Map<String, Map<String, List<String>>> gwynDocumentariesSubTopics = {
  'True Crime': {
    'Serial Killers': [
      'serial killer',
      'murderer',
      'bundy',
      'dahmer',
      'zodiac',
      'ripper',
      'btk',
      'gacy',
    ],
    'Heists & Robberies': [
      'heist',
      'robbery',
      'bank',
      'theft',
      'stolen',
      'art thief',
    ],
    'Con Artists & Fraud': [
      'con artist',
      'fraud',
      'scam',
      'scammer',
      'swindler',
      'ponzi',
      'imposter',
      'fyre',
      'theranos',
    ],
    'Cold Cases & Unsolved': [
      'cold case',
      'unsolved',
      'disappearance',
      'missing',
      'vanished',
      'mystery',
    ],
    'Cults & Extremism': [
      'cult',
      'sect',
      'commune',
      'leader',
      "heaven's gate",
      'waco',
      'nxivm',
    ],
  },
  'Hidden History': {
    'Lost Civilizations': [
      'lost civilization',
      'atlantis',
      'ancient civilization',
      'prehistoric',
      'gobekli',
      'flood',
    ],
    'Ancient Mysteries': [
      'ancient mystery',
      'pyramid',
      'megalith',
      'stonehenge',
      'temple',
      'sphinx',
    ],
    'Secret Societies & Relics': [
      'templar',
      'secret society',
      'freemason',
      'illuminati',
      'ark',
      'grail',
      'relic',
    ],
    'Suppressed & Forbidden History': [
      'hidden history',
      'forbidden',
      'suppressed',
      'secret history',
      'cover-up',
    ],
  },
  'Ancient Civilizations': {
    'Ancient Egypt': [
      'egypt',
      'pharaoh',
      'pyramid',
      'nile',
      'tutankhamun',
      'cleopatra',
      'sphinx',
    ],
    'Greece & Rome': [
      'rome',
      'roman',
      'greece',
      'greek',
      'pompeii',
      'sparta',
      'athens',
      'caesar',
    ],
    'Americas (Maya / Inca / Aztec)': [
      'maya',
      'mayan',
      'inca',
      'aztec',
      'machu picchu',
      'mesoamerica',
    ],
    'Megaliths & Stone Age': [
      'megalith',
      'stonehenge',
      'neolithic',
      'bronze age',
      'stone age',
    ],
  },
  'Paranormal': {
    'Ghosts & Hauntings': [
      'ghost',
      'haunt',
      'haunted',
      'poltergeist',
      'spirit',
      'apparition',
    ],
    'Cryptids & Monsters': [
      'bigfoot',
      'sasquatch',
      'loch ness',
      'mothman',
      'cryptid',
      'skinwalker',
      'chupacabra',
    ],
    'Psychic & ESP': [
      'psychic',
      'telepathy',
      'clairvoyant',
      'medium',
      'esp',
      'remote viewing',
    ],
    'Unexplained Phenomena': [
      'unexplained',
      'paranormal',
      'supernatural',
      'mystery',
      'phenomena',
    ],
  },
  'UFOs & Aliens': {
    'UFO Sightings & UAP': [
      'ufo',
      'uap',
      'flying saucer',
      'sighting',
      'unidentified',
    ],
    'Alien Abduction & Contact': [
      'abduction',
      'contact',
      'encounter',
      'close encounter',
      'experiencer',
    ],
    'Government Disclosure & Area 51': [
      'roswell',
      'area 51',
      'pentagon',
      'disclosure',
      'cover-up',
      'classified',
    ],
    'Ancient Astronauts': [
      'ancient alien',
      'ancient astronaut',
      'extraterrestrial',
      'space',
    ],
  },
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

/// Canonical Anime genres for the browsable Anime Genres tile section.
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

/// Builds sub-topic rows for a Documentaries topic, hiding any row with <5 items.
List<GwynTopicRow> buildDocumentariesSubTopicRows(
  String topicName,
  List<AggregatedItem> items, {
  int minItems = gwynMinItemsFloor,
}) {
  final rules = gwynDocumentariesSubTopics[topicName];
  if (rules == null || items.isEmpty) return const [];

  final rows = <GwynTopicRow>[];
  for (final entry in rules.entries) {
    final kws = entry.value;
    final matched = items.where((item) {
      final hay = '${item.name} ${item.overview ?? ''}'.toLowerCase();
      return kws.any(hay.contains);
    }).toList();
    if (matched.length >= minItems) {
      rows.add(GwynTopicRow(title: entry.key, items: matched));
    }
  }
  return rows;
}

/// Orders Channel Detail items into ROW 1 = Top 10 Movies, ROW 2 = Top 10 Series.
List<GwynTopicRow> buildChannelTop10Rows(List<AggregatedItem> items) {
  final ranked = gwynSortByPopularityOrRating(items);
  final movies = ranked
      .where((i) => (i.type ?? '').toLowerCase() == 'movie')
      .take(10)
      .toList();
  final series = ranked
      .where((i) => (i.type ?? '').toLowerCase() == 'series')
      .take(10)
      .toList();
  return [
    if (movies.isNotEmpty) GwynTopicRow(title: 'Top 10 Movies', items: movies),
    if (series.isNotEmpty) GwynTopicRow(title: 'Top 10 Series', items: series),
  ];
}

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
  if (inAnimeHub) {
    return t == 'movie' ? 'ANIME·MOVIE' : 'ANIME·SERIES';
  }
  return t == 'movie' ? 'MOVIE' : 'SERIES';
}

double _numMeta(AggregatedItem item, String key) {
  final v = item.rawData[key];
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v) ?? 0.0;
  return 0.0;
}

DateTime _dateMeta(AggregatedItem item) {
  final dc = item.rawData['DateCreated']?.toString();
  final pd = item.rawData['PremiereDate']?.toString();
  final dt = DateTime.tryParse(dc ?? '') ?? DateTime.tryParse(pd ?? '');
  if (dt != null) return dt;
  final y = item.rawData['ProductionYear'];
  if (y is int && y > 1900) return DateTime(y);
  return DateTime(1900);
}

/// B1: Real popularity/rating ranking (CommunityRating desc -> CriticRating desc -> Year desc -> Name).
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

/// B1: Real New ranking (DateCreated / PremiereDate desc -> ProductionYear desc -> Name).
List<AggregatedItem> gwynSortByNew(List<AggregatedItem> items) {
  final copy = [...items];
  copy.sort((a, b) {
    final dCmp = _dateMeta(b).compareTo(_dateMeta(a));
    if (dCmp != 0) return dCmp;
    return a.name.compareTo(b.name);
  });
  return copy;
}

/// B2: Canonical British services for Britannia By Service grouping (>=5, strict-GB).
const List<String> gwynBritanniaServices = [
  'BritBox',
  'Acorn TV',
  'BBC',
  'PBS Masterpiece',
  'ITV',
  'Channel 4',
  'Sky',
  'Channel 5',
];

bool gwynIsStrictGbItem(AggregatedItem item) {
  final locs = item.rawData['ProductionLocations'];
  if (locs is List && locs.isNotEmpty) {
    return locs.any((l) {
      final s = l.toString().toLowerCase();
      return s == 'gb' || s == 'uk' || s.contains('united kingdom') || s.contains('britain');
    });
  }
  return true; // Curated Britannia folder items without explicit ProductionLocations remain eligible.
}

List<AggregatedItem> filterByMediaType(List<AggregatedItem> items, String targetType) {
  final t = targetType.toLowerCase();
  return items.where((i) => (i.type ?? '').toLowerCase() == t).toList();
}

/// B2: Groups Britannia folders/items by service (>= minItems, strict-GB).
List<GwynTopicRow> buildBritanniaServiceGroups(
  List<AggregatedItem> folders,
  Map<String, List<AggregatedItem>> loadedChildren, {
  int minItems = gwynMinItemsFloor,
}) {
  final rows = <GwynTopicRow>[];
  for (final service in gwynBritanniaServices) {
    final sLower = service.toLowerCase();
    final matchingFolder = folders.where((f) => f.name.toLowerCase().contains(sLower)).toList();
    final collected = <AggregatedItem>[];
    for (final f in matchingFolder) {
      final kids = loadedChildren[f.id] ?? const [];
      collected.addAll(kids.where(gwynIsStrictGbItem));
    }
    if (collected.length < minItems) {
      // Also scan all loaded children studios/tags
      for (final kids in loadedChildren.values) {
        for (final item in kids) {
          if (!gwynIsStrictGbItem(item)) continue;
          final studios = (item.rawData['Studios'] as List?)
                  ?.map((e) => (e is Map ? e['Name'] : e).toString().toLowerCase())
                  .toList() ??
              const [];
          if (studios.any((st) => st.contains(sLower)) && !collected.any((c) => c.id == item.id)) {
            collected.add(item);
          }
        }
      }
    }
    if (collected.length >= minItems) {
      rows.add(GwynTopicRow(title: service, items: gwynSortByPopularityOrRating(collected)));
    }
  }
  return rows;
}

/// B3: Resolves Anime genre tiles with real counts >= minItems; hides + reports no-data tiles.
({List<({AggregatedItem folder, int count})> visible, List<String> hidden}) resolveAnimeGenreTiles(
  List<AggregatedItem> folders,
  Map<String, List<AggregatedItem>> loadedChildren, {
  int minItems = gwynMinItemsFloor,
}) {
  final visible = <({AggregatedItem folder, int count})>[];
  final hidden = <String>[];
  for (final genre in gwynAnimeTileGenres) {
    final match = folders.where((f) => f.name.toLowerCase() == genre.toLowerCase()).toList();
    if (match.isEmpty) {
      hidden.add(genre);
      continue;
    }
    final folder = match.first;
    final loaded = loadedChildren[folder.id];
    final rawCount = folder.rawData['ChildCount'] ?? folder.rawData['RecursiveItemCount'];
    final count = loaded != null ? loaded.length : (rawCount is int ? rawCount : 0);
    if (count >= minItems) {
      visible.add((folder: folder, count: count));
    } else {
      hidden.add(genre);
    }
  }
  return (visible: visible, hidden: hidden);
}

/// B4: Locked per-profile Home row specs (Chris = 5 rows, Katie = 12 rows incl. Continue Watching).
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
  const base = [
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
      ...base,
      GwynHomeRowSpec(
        id: 'gwyn_new_movies',
        title: 'New Movies',
        libraryHint: 'movies',
        includeItemType: 'Movie',
        sortBy: 'DateCreated,PremiereDate',
        sortOrder: 'Descending',
      ),
      GwynHomeRowSpec(
        id: 'gwyn_new_series',
        title: 'New Series',
        libraryHint: 'series',
        includeItemType: 'Series',
        sortBy: 'DateCreated,PremiereDate',
        sortOrder: 'Descending',
      ),
    ];
  }
  return const [
    ...base,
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
      title: 'Gaia (from Awen)',
      libraryHint: 'awen',
      subfolderHint: 'gaia',
      sortBy: 'CommunityRating,PremiereDate',
      sortOrder: 'Descending',
    ),
    GwynHomeRowSpec(
      id: 'gwyn_awen_spirituality',
      title: 'Spirituality (from Awen)',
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
