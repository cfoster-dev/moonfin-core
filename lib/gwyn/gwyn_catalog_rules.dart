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
  final movies = items
      .where((i) => (i.type ?? '').toLowerCase() == 'movie')
      .take(10)
      .toList();
  final series = items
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
