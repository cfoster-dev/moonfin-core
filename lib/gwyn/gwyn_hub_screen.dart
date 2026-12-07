import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';

import '../data/models/aggregated_item.dart';
import '../data/repositories/multi_server_repository.dart';
import 'package:server_core/server_core.dart';
import '../data/services/media_server_client_factory.dart';
import '../ui/navigation/destinations.dart';
import '../ui/widgets/navigation_layout.dart';
import 'gwyn_catalog_rules.dart';
import 'gwyn_resilience_cache_store.dart';

/// Full-custom Gwyn Hub screen matching gwyn-ui-mockup.html:
/// Hulu-style pill tabs + Netflix-style horizontal poster rows.
/// Replaces flat 150-item library grids for Streaming Channels, Movies,
/// Series, Anime, Documentaries, Britannia, and Awen.
class GwynHubScreen extends StatefulWidget {
  final String libraryId;
  final String? serverId;
  final String? libraryName;
  final MediaServerClient? client;
  final GwynResilienceCacheStore? cacheStore;
  final String? userId;
  final bool showNavigationChrome;

  const GwynHubScreen({
    super.key,
    required this.libraryId,
    this.serverId,
    this.libraryName,
    this.client,
    this.cacheStore,
    this.userId,
    this.showNavigationChrome = true,
  });

  @override
  State<GwynHubScreen> createState() => _GwynHubScreenState();
}

class _GwynHubScreenState extends State<GwynHubScreen> {
  static const _bg = Color(0xFF141D21);
  static const _panel = Color(0xFF1A252A);
  static const _green = Color(0xFF34F5A5);

  late final MediaServerClient _client;
  late final GwynResilienceCacheStore _cacheStore;
  String _hubTitle = '';
  bool _loading = true;
  String? _error;
  int _loadGeneration = 0;

  List<AggregatedItem> _topFolders = [];
  final Map<String, List<AggregatedItem>> _childrenCache = {};
  int _selectedTab = 0;
  String? _selectedSubTitle;
  String? _selectedSubId;

  String get _resolvedServerId {
    final sid = widget.serverId;
    return (sid != null && sid.isNotEmpty) ? sid : _client.baseUrl;
  }

  String get _resolvedUserId => widget.userId ?? _client.userId ?? '';

  @override
  void initState() {
    super.initState();
    final sid = widget.serverId;
    _client = widget.client ??
        ((sid != null && sid.isNotEmpty)
            ? (GetIt.instance<MediaServerClientFactory>().getClientIfExists(sid) ??
                GetIt.instance<MediaServerClient>())
            : GetIt.instance<MediaServerClient>());
    _cacheStore = widget.cacheStore ?? GwynResilienceCacheStore();
    _hubTitle = widget.libraryName ?? '';
    _loadHub();
  }

  @override
  void didUpdateWidget(covariant GwynHubScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.libraryId != widget.libraryId ||
        oldWidget.userId != widget.userId ||
        oldWidget.serverId != widget.serverId) {
      _hubTitle = widget.libraryName ?? '';
      _selectedTab = 0;
      _selectedSubTitle = null;
      _selectedSubId = null;
      _topFolders = [];
      _childrenCache.clear();
      _loadHub();
    }
  }

  String _childCacheKey(
    String parentId, {
    int limit = 60,
    String sortBy = 'SortName',
    String sortOrder = 'Ascending',
  }) =>
      '$parentId:$sortBy:$sortOrder:$limit';

  Future<List<AggregatedItem>> _fetchChildren(
    String parentId, {
    int limit = 60,
    String sortBy = 'SortName',
    String sortOrder = 'Ascending',
    bool skipCache = false,
  }) async {
    final key = _childCacheKey(
      parentId,
      limit: limit,
      sortBy: sortBy,
      sortOrder: sortOrder,
    );
    if (!skipCache && _childrenCache.containsKey(key)) {
      return _childrenCache[key]!;
    }
    final res = await _client.itemsApi.getItems(
      parentId: parentId,
      recursive: false,
      sortBy: sortBy,
      sortOrder: sortOrder,
      startIndex: 0,
      limit: limit,
      enableTotalRecordCount: true,
    );
    final raw = (res['Items'] as List?) ?? const [];
    final sid = _resolvedServerId;
    final list = raw
        .whereType<Map<String, dynamic>>()
        .map((m) => AggregatedItem(
              id: (m['Id'] ?? '').toString(),
              serverId: sid,
              rawData: m,
            ))
        .where((i) => i.id.isNotEmpty)
        .toList();
    // R4 guarded swap: only overwrite existing cached child list if non-empty
    // and not shrunk below 50% of its last-good item count.
    final prev = _childrenCache[key];
    if (prev != null && prev.isNotEmpty) {
      if (!gwynPassesRowCountGuard(
        lastGoodCount: prev.length,
        freshCount: list.length,
      )) {
        return prev;
      }
    }
    if (list.isNotEmpty) {
      _childrenCache[key] = list;
    }
    return _childrenCache[key] ?? list;
  }

  Future<void> _persistHubSnapshot() async {
    if (_topFolders.isEmpty) return;
    await _cacheStore.writeHub(
      serverId: _resolvedServerId,
      userId: _resolvedUserId,
      libraryId: widget.libraryId,
      snapshot: GwynHubCacheSnapshot(
        title: _hubTitle,
        topFolders: _topFolders,
        childrenByKey: Map<String, List<AggregatedItem>>.from(_childrenCache),
      ),
    );
  }

  Future<void> _loadHub() async {
    final gen = ++_loadGeneration;
    setState(() {
      _loading = true;
      _error = null;
    });

    // R4 Step 1: Hydrate last-good hub payload immediately before any network call.
    final cached = await _cacheStore.readHub(
      serverId: _resolvedServerId,
      userId: _resolvedUserId,
      libraryId: widget.libraryId,
    );
    if (!mounted || gen != _loadGeneration) return;
    if (cached != null && !cached.isEmpty) {
      setState(() {
        if (cached.title.isNotEmpty) _hubTitle = cached.title;
        _topFolders = cached.topFolders;
        _childrenCache
          ..clear()
          ..addAll(cached.childrenByKey);
        _loading = false;
        _error = null;
      });
    }

    // R4 Step 2: Quiet background refresh with guarded swap.
    try {
      if (_hubTitle.isEmpty) {
        final itemRes = await _client.itemsApi.getItems(ids: [widget.libraryId], limit: 1);
        final itemsList = (itemRes['Items'] as List?) ?? const [];
        if (itemsList.isNotEmpty && itemsList.first is Map) {
          _hubTitle = (itemsList.first['Name'] ?? '').toString();
        }
      }
      final folders = await _fetchChildren(
        widget.libraryId,
        limit: 100,
        skipCache: true,
      );
      if (!mounted || gen != _loadGeneration) return;

      // Guarded swap: empty or <50% shrunk folder list leaves last-good intact.
      if (folders.isEmpty ||
          (_topFolders.isNotEmpty &&
              !gwynPassesRowCountGuard(
                lastGoodCount: _topFolders.length,
                freshCount: folders.length,
              ))) {
        if (_topFolders.isNotEmpty) {
          setState(() {
            _loading = false;
            _error = null;
          });
        }
        return;
      }

      // Preload folders for accurate counts, Britannia By Service, and Anime genre tiles.
      for (final f in folders.take(45)) {
        try {
          await _fetchChildren(f.id, limit: 40, skipCache: true);
        } catch (_) {
          // Keep any cached children for this folder on partial failure.
        }
      }
      if (!mounted || gen != _loadGeneration) return;
      setState(() {
        _topFolders = folders;
        _loading = false;
        _error = null;
      });
      unawaited(_persistHubSnapshot());
    } catch (e) {
      if (!mounted || gen != _loadGeneration) return;
      if (_topFolders.isNotEmpty) {
        // R4: Errors never clear cached content and never show a stale/error UI.
        setState(() {
          _loading = false;
          _error = null;
        });
      } else {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  Future<void> _selectSubfolder(AggregatedItem folder) async {
    setState(() {
      _selectedSubTitle = folder.name;
      _selectedSubId = folder.id;
    });
    try {
      await Future.wait([
        _fetchChildren(
          folder.id,
          limit: 80,
          sortBy: 'CommunityRating,PremiereDate',
          sortOrder: 'Descending',
          skipCache: true,
        ),
        _fetchChildren(
          folder.id,
          limit: 80,
          sortBy: 'DateCreated,PremiereDate',
          sortOrder: 'Descending',
          skipCache: true,
        ),
        _fetchChildren(
          folder.id,
          limit: 80,
          sortBy: 'SortName',
          sortOrder: 'Ascending',
          skipCache: true,
        ),
      ]);
      unawaited(_persistHubSnapshot());
    } catch (_) {
      // R4: keep cached subfolder rows visible on network failure.
    }
    if (mounted) setState(() {});
  }

  Widget _posterPlaceholder(String title) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Text(
          title,
          textAlign: TextAlign.center,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white70, fontSize: 12),
        ),
      ),
    );
  }

  String? _posterUrl(AggregatedItem item) {
    final tags = item.rawData['ImageTags'];
    if (tags is Map) {
      final p = tags['Primary'] as String?;
      if (p != null) {
        return _client.imageApi.getPrimaryImageUrl(item.id, maxWidth: 360, tag: p);
      }
      final t = tags['Thumb'] as String?;
      if (t != null) {
        return _client.imageApi.getThumbImageUrl(item.id, maxWidth: 480, tag: t);
      }
    }
    return null;
  }

  void _openItem(AggregatedItem item) {
    final t = (item.type ?? '').toLowerCase();
    if (t == 'folder' || t == 'collectionfolder' || t == 'boxset') {
      context.push(Destinations.folder(item.id, serverId: widget.serverId));
      return;
    }
    context.push(
      Destinations.itemOrPhoto(
        item.id,
        serverId: widget.serverId,
        type: item.type,
        channelId: item.channelId,
      ),
    );
  }

  List<String> _tabsForHub(String title) {
    final lower = title.toLowerCase();
    if (lower.contains('channel')) return const ['Channels'];
    if (lower.contains('anime')) return const ['Overview', 'Anime Series', 'Anime Movies'];
    if (lower.contains('doc')) return const ['Topics'];
    if (lower.contains('brit')) return const ['Overview', 'By Service', 'Series', 'Movies'];
    if (lower.contains('awen')) return const ['Topics'];
    return const ['Spotlight', 'Genres', 'Decades', 'Browse'];
  }

  @override
  Widget build(BuildContext context) {
    final title = _hubTitle.isEmpty ? 'Gwyn' : _hubTitle;
    final tabs = _tabsForHub(title);
    final safeTab = _selectedTab.clamp(0, tabs.length - 1);

    final content = SafeArea(
      child: Padding(
        padding: EdgeInsets.only(top: widget.showNavigationChrome ? 76 : 16),
        child: _loading
            ? const Center(child: CircularProgressIndicator(color: _green))
            : _error != null
                ? Center(
                    child: Text(
                      'Failed to load $title: $_error',
                      style: const TextStyle(color: Colors.white70),
                    ),
                  )
                : _selectedSubId != null
                    ? _buildSubfolderDetail(title)
                    : _buildHubMain(title, tabs, safeTab),
      ),
    );
    return Scaffold(
      backgroundColor: _bg,
      body: widget.showNavigationChrome
          ? NavigationLayout(
              activeRoute: Destinations.libraryBrowse.replaceAll(':libraryId', widget.libraryId),
              showBackButton: true,
              child: content,
            )
          : content,
    );
  }

  Widget _buildHubMain(String title, List<String> tabs, int safeTab) {
    final lower = title.toLowerCase();
    final isChannels = lower.contains('channel');
    final isAnime = lower.contains('anime');
    final isDocs = lower.contains('doc');
    final isAwen = lower.contains('awen');
    final isBrit = lower.contains('brit');

    return ListView(
      padding: const EdgeInsets.fromLTRB(28, 8, 28, 36),
      children: [
        // Hub header + Hulu-style pill tabs
        Row(
          children: [
            Text(
              title,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 28,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(width: 24),
            if (tabs.length > 1)
              Expanded(
                child: Wrap(
                spacing: 8,
                children: [
                  for (int i = 0; i < tabs.length; i++)
                    ChoiceChip(
                      label: Text(tabs[i]),
                      selected: safeTab == i,
                      selectedColor: _green,
                      backgroundColor: _panel,
                      labelStyle: TextStyle(
                        color: safeTab == i ? const Color(0xFF0A1412) : Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                      side: const BorderSide(color: Color(0x5534F5A5)),
                      onSelected: (_) => setState(() => _selectedTab = i),
                    ),
                ],
              ),
              ),
          ],
        ),
        const SizedBox(height: 18),

        // Channels Hub: channel tiles ONLY (no Top-10 rows on hub)
        if (isChannels)
          _buildTileGrid(_topFolders, subtitle: 'Channel'),

        // Documentaries Hub (5 topics) or Awen Hub (24 topics, Gaia first)
        if (isDocs || isAwen) ...[
          _buildTileGrid(
            isAwen
                ? ([
                    ..._topFolders.where((f) => f.name.toLowerCase() == 'gaia'),
                    ..._topFolders.where((f) => f.name.toLowerCase() != 'gaia'),
                  ])
                : _topFolders,
            subtitle: isAwen ? 'Awen Topic' : 'Documentary Topic',
          ),
        ],

        // Britannia Hub: By Service tiles + Spotlight/Genre rows
        if (isBrit) ...[
          _buildBritanniaBody(tabs[safeTab]),
        ],

        // Anime Hub: tabs + Browsable Anime Genres TILE SECTION + ANIME·MOVIE / ANIME·SERIES badges
        if (isAnime) ...[
          if (tabs[safeTab] == 'Overview') ...[
            _buildAnimeGenreTiles(),
            const SizedBox(height: 16),
          ],
          for (final sec in _topFolders)
            _buildFolderPreviewRow(
              sec,
              inAnime: true,
              typeFilter: tabs[safeTab] == 'Anime Series'
                  ? 'series'
                  : (tabs[safeTab] == 'Anime Movies' ? 'movie' : null),
            ),
        ],

        // Movies / Series Hubs: Spotlight / Genres / Decades / Browse
        if (!isChannels && !isDocs && !isAwen && !isBrit && !isAnime)
          _buildMoviesSeriesBody(tabs[safeTab]),
      ],
    );
  }

  Widget _buildMoviesSeriesBody(String tab) {
    final targetFolder = _topFolders.where(
      (f) => f.name.toLowerCase() == tab.toLowerCase(),
    );
    if (targetFolder.isEmpty) {
      return Column(
        children: [
          for (final f in _topFolders) _buildFolderPreviewRow(f),
        ],
      );
    }

    final f = targetFolder.first;
    final children = _childrenCache['${f.id}:SortName:Ascending:60'] ?? const [];
    if (children.isEmpty) {
      _fetchChildren(f.id, limit: 60).then((_) {
        if (mounted) setState(() {});
      });
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator(color: _green)),
      );
    }

    final filtered = tab == 'Browse' ? filterBrowseMinItems(children) : children;
    if (tab == 'Genres' || tab == 'Browse') {
      return _buildTileGrid(filtered, subtitle: tab);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final sub in filtered.take(12)) _buildFolderPreviewRow(sub),
      ],
    );
  }

  Map<String, List<AggregatedItem>> _flatFolderCache() {
    final out = <String, List<AggregatedItem>>{};
    for (final f in _topFolders) {
      final kids = _childrenCache['${f.id}:SortName:Ascending:40'] ??
          _childrenCache['${f.id}:SortName:Ascending:60'] ??
          _childrenCache['${f.id}:SortName:Ascending:80'];
      if (kids != null) out[f.id] = kids;
    }
    return out;
  }

  Widget _buildBritanniaBody(String tab) {
    final loaded = _flatFolderCache();
    final serviceGroups = buildBritanniaServiceGroups(_topFolders, loaded);

    if (tab == 'By Service') {
      if (serviceGroups.isEmpty) {
        return const Text(
          'No British service groups with >= 5 titles found.',
          style: TextStyle(color: Colors.white70),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 14,
            runSpacing: 14,
            children: [
              for (final g in serviceGroups)
                InkWell(
                  onTap: () {
                    final match = _topFolders.where(
                      (f) => f.name.toLowerCase().contains(g.title.toLowerCase()),
                    );
                    if (match.isNotEmpty) {
                      _selectSubfolder(match.first);
                    }
                  },
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    width: 210,
                    height: 112,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: _panel,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0x6634F5A5)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'GB SERVICE · ${g.items.length}',
                          style: const TextStyle(
                            color: _green,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.0,
                          ),
                        ),
                        Text(
                          g.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 18),
          for (final g in serviceGroups) _buildPosterRow(g.title, g.items),
        ],
      );
    }

    if (tab == 'Series' || tab == 'Movies') {
      final target = tab == 'Series' ? 'series' : 'movie';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final sec in _topFolders)
            _buildFolderPreviewRow(sec, typeFilter: target, strictGb: true),
        ],
      );
    }

    // Overview: By Service summary + folder rows
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final g in serviceGroups) _buildPosterRow(g.title, g.items),
        for (final sec in _topFolders) _buildFolderPreviewRow(sec, strictGb: true),
      ],
    );
  }

  Widget _buildAnimeGenreTiles() {
    final resolved = resolveAnimeGenreTiles(_topFolders, _flatFolderCache());
    if (resolved.hidden.isNotEmpty) {
      debugPrint('[GwynAnime] Hidden <5 / no-data genre tiles (${resolved.hidden.length}): ${resolved.hidden.join(", ")}');
    }
    if (resolved.visible.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Anime Genres (${resolved.visible.length})',
          style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final entry in resolved.visible)
              InkWell(
                onTap: () => _selectSubfolder(entry.folder),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: _panel,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0x5534F5A5)),
                  ),
                  child: Text(
                    '${entry.folder.name} (${entry.count})',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildSubfolderDetail(String hubTitle) {
    final sid = _selectedSubId!;
    final alphaItems = _childrenCache['$sid:SortName:Ascending:80'] ?? const [];
    final ratingItems = _childrenCache['$sid:CommunityRating,PremiereDate:Descending:80'] ??
        gwynSortByPopularityOrRating(alphaItems);
    final newItems = _childrenCache['$sid:DateCreated,PremiereDate:Descending:80'] ??
        gwynSortByNew(alphaItems);
    final topicName = _selectedSubTitle ?? '';
    final isChannel = hubTitle.toLowerCase().contains('channel') ||
        gwynStreamingChannelNames.contains(topicName);
    final docRows = buildDocumentariesSubTopicRows(topicName, ratingItems);
    final channelRows = isChannel ? buildChannelTop10Rows(ratingItems) : const <GwynTopicRow>[];
    final extraRows = [...channelRows, ...docRows];

    final trending = gwynSortByPopularityOrRating(ratingItems).take(20).toList();
    final popular = ([...ratingItems]..sort((a, b) {
          final ca = (a.rawData['CriticRating'] as num?)?.toDouble() ?? (a.rawData['CommunityRating'] as num?)?.toDouble() ?? 0.0;
          final cb = (b.rawData['CriticRating'] as num?)?.toDouble() ?? (b.rawData['CommunityRating'] as num?)?.toDouble() ?? 0.0;
          final cmp = cb.compareTo(ca);
          return cmp != 0 ? cmp : a.name.compareTo(b.name);
        })).take(20).toList();
    final newest = gwynSortByNew(newItems).take(20).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(28, 8, 28, 36),
      children: [
        Row(
          children: [
            OutlinedButton.icon(
              onPressed: () => setState(() {
                _selectedSubId = null;
                _selectedSubTitle = null;
              }),
              icon: const Icon(Icons.arrow_back, color: _green, size: 18),
              label: Text('Back to $hubTitle', style: const TextStyle(color: _green)),
              style: OutlinedButton.styleFrom(side: const BorderSide(color: _green)),
            ),
            const SizedBox(width: 16),
            Text(
              topicName,
              style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800),
            ),
          ],
        ),
        const SizedBox(height: 16),
        for (final row in extraRows) _buildPosterRow(row.title, row.items),
        _buildPosterRow('Trending', trending),
        _buildPosterRow('Popular', popular),
        _buildPosterRow('New', newest),
        _buildPosterRow(
          'A–Z',
          ([...alphaItems]..sort((a, b) => a.name.compareTo(b.name))).take(20).toList(),
        ),
      ],
    );
  }

  Widget _buildTileGrid(List<AggregatedItem> folders, {required String subtitle}) {
    return Wrap(
      spacing: 14,
      runSpacing: 14,
      children: [
        for (final f in folders)
          InkWell(
            onTap: () => _selectSubfolder(f),
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: 210,
              height: 112,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: _panel,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0x6634F5A5)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    subtitle.toUpperCase(),
                    style: const TextStyle(
                      color: _green,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.0,
                    ),
                  ),
                  Text(
                    f.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildFolderPreviewRow(
    AggregatedItem folder, {
    bool inAnime = false,
    String? typeFilter,
    bool strictGb = false,
  }) {
    var items = _childrenCache['${folder.id}:SortName:Ascending:40'];
    if (items == null) {
      _fetchChildren(folder.id, limit: 40).then((_) {
        if (mounted) setState(() {});
      });
      return const SizedBox.shrink();
    }
    if (strictGb) {
      items = items.where(gwynIsStrictGbItem).toList();
    }
    if (typeFilter != null) {
      items = filterByMediaType(items, typeFilter);
    }
    if (items.isEmpty) return const SizedBox.shrink();
    return _buildPosterRow(
      folder.name,
      gwynSortByPopularityOrRating(items),
      inAnime: inAnime,
      onHeaderTap: () => _selectSubfolder(folder),
    );
  }

  Widget _buildPosterRow(
    String title,
    List<AggregatedItem> items, {
    bool inAnime = false,
    VoidCallback? onHeaderTap,
  }) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: onHeaderTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                Text(
                  title,
                  style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800),
                ),
                if (onHeaderTap != null) ...[
                  const SizedBox(width: 8),
                  const Icon(Icons.chevron_right, color: _green, size: 20),
                ],
              ],
            ),
          ),
        ),
        SizedBox(
          height: 215,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, idx) {
              final item = items[idx];
              final url = _posterUrl(item);
              final badge = gwynTypeBadgeLabel(item, inAnimeHub: inAnime);
              return InkWell(
                onTap: () => _openItem(item),
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 124,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Container(
                          decoration: BoxDecoration(
                            color: _panel,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0x4434F5A5)),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              if (url != null)
                                CachedNetworkImage(
                                  imageUrl: url,
                                  fit: BoxFit.cover,
                                  fadeInDuration: Duration.zero,
                                  placeholder: (_, __) => _posterPlaceholder(item.name),
                                  errorWidget: (_, __, ___) => _posterPlaceholder(item.name),
                                )
                              else
                                _posterPlaceholder(item.name),
                              Positioned(
                                top: 6,
                                left: 6,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xDD141D21),
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(color: _green, width: 0.8),
                                  ),
                                  child: Text(
                                    badge,
                                    style: const TextStyle(
                                      color: _green,
                                      fontSize: 9,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 12),
      ],
    );
  }
}
