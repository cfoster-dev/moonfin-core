import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';

import '../data/models/aggregated_item.dart';
import '../data/repositories/multi_server_repository.dart';
import '../data/repositories/user_views_repository.dart';
import 'package:server_core/server_core.dart';
import '../data/services/media_server_client_factory.dart';
import '../ui/navigation/destinations.dart';
import '../ui/widgets/nav_styles/nav_back_guard.dart';
import '../ui/widgets/navigation_layout.dart';
import '../util/focus/dpad_keys.dart';
import 'gwyn_catalog_rules.dart';
import 'gwyn_perf_log.dart';
import 'gwyn_resilience_cache_store.dart';

/// Full-custom Gwyn Hub screen matching gwyn-ui-mockup.html:
/// Hulu-style pill tabs + Netflix-style horizontal poster rows.
/// Replaces flat 150-item library grids for Streaming Channels, Movies,
/// Series, Anime, Documentaries, Britannia, and Awen.
class GwynHubScreen extends StatefulWidget {
  final String libraryId;
  final List<String>? libraryIds;
  final String? serverId;
  final String? libraryName;
  final MediaServerClient? client;
  final GwynResilienceCacheStore? cacheStore;
  final String? userId;
  final bool showNavigationChrome;

  const GwynHubScreen({
    super.key,
    required this.libraryId,
    this.libraryIds,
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
  bool _preloading = false;
  bool _preloadTimedOut = false;
  Timer? _preloadTimeoutTimer;
  static const Duration _kTabLoadTimeout = Duration(seconds: 12);
  String? _error;
  int _loadGeneration = 0;

  List<AggregatedItem> _topFolders = [];
  final Map<String, List<String>> _collapsedChannelFolderIds = {};
  final Map<String, List<AggregatedItem>> _childrenCache = {};
  int _selectedTab = 0;
  String? _selectedSubTitle;
  String? _selectedSubId;
  GwynTopicRow? _selectedServiceGroup;
  bool _isKatieProfile = false;
  final ScrollController _scrollController = ScrollController();
  final List<FocusNode> _tabFocusNodes = <FocusNode>[];
  FocusNode? _savedHubFocusNode;
  FocusNode? _savedInteriorFocusNode;

  FocusNode _tabFocusNodeAt(int index) {
    while (_tabFocusNodes.length <= index) {
      _tabFocusNodes.add(FocusNode(debugLabel: 'gwyn_hub_tab_${_tabFocusNodes.length}'));
    }
    return _tabFocusNodes[index];
  }

  List<AggregatedItem>? _cachedChildren(String folderId) =>
      _childrenCache['$folderId:SortName:Ascending:200'] ??
      _childrenCache['$folderId:SortName:Ascending:80'] ??
      _childrenCache['$folderId:SortName:Ascending:60'] ??
      _childrenCache['$folderId:SortName:Ascending:40'];

  void _saveFocusForHub() {
    final current = FocusManager.instance.primaryFocus;
    if (current != null && current.context != null) {
      _savedHubFocusNode = current;
    }
  }

  void _stepBackOneLevel() {
    if (!mounted) return;
    if (_selectedServiceGroup == null && _selectedSubId == null) return;
    setState(() {
      _selectedServiceGroup = null;
      _selectedSubId = null;
      _selectedSubTitle = null;
    });
    final target = _savedHubFocusNode;
    if (target != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (target.canRequestFocus && target.context != null) {
          target.requestFocus();
        }
      });
    }
  }

  void _openTopicGroup(GwynTopicRow group) {
    _saveFocusForHub();
    setState(() => _selectedServiceGroup = group);
  }

  @override
  void dispose() {
    _preloadTimeoutTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  String get _resolvedServerId {
    final sid = widget.serverId;
    if (sid != null && sid.isNotEmpty) return sid;
    if (GetIt.instance.isRegistered<MediaServerClientFactory>()) {
      return GetIt.instance<MediaServerClientFactory>().serverIdOf(_client);
    }
    return _client.baseUrl;
  }

  String get _resolvedUserId => widget.userId ?? _client.userId ?? '';

  @override
  void initState() {
    super.initState();
    GwynPerfConfig.applyImageCacheLimits();
    final sid = widget.serverId;
    _client = widget.client ??
        ((sid != null && sid.isNotEmpty)
            ? (GetIt.instance<MediaServerClientFactory>().getClientIfExists(sid) ??
                GetIt.instance<MediaServerClient>())
            : GetIt.instance<MediaServerClient>());
    _cacheStore = widget.cacheStore ?? GwynResilienceCacheStore();
    if (GetIt.instance.isRegistered<UserViewsRepository>()) {
      GetIt.instance<UserViewsRepository>().getUserViews().then((views) {
        if (!mounted) return;
        final isKatie = views.any((v) {
          final n = v.name.toLowerCase();
          return n.contains('awen') || n.contains('britannia') || n.contains('documentar');
        });
        if (isKatie != _isKatieProfile) setState(() => _isKatieProfile = isKatie);
      }).catchError((_) {});
    }
    _hubTitle = gwynCanonicalHubTitle(widget.libraryName ?? '');
    _loadHub();
  }

  @override
  void didUpdateWidget(covariant GwynHubScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.libraryId != widget.libraryId ||
        oldWidget.userId != widget.userId ||
        oldWidget.serverId != widget.serverId) {
      _hubTitle = gwynCanonicalHubTitle(widget.libraryName ?? '');
      _selectedTab = 0;
      _selectedSubTitle = null;
      _selectedSubId = null;
      _selectedServiceGroup = null;
      _savedHubFocusNode = null;
      _savedInteriorFocusNode = null;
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
    String? includeItemType,
  }) =>
      includeItemType == null
          ? '$parentId:$sortBy:$sortOrder:$limit'
          : '$parentId:$sortBy:$sortOrder:$limit:$includeItemType';

  Future<List<AggregatedItem>> _fetchChildren(
    String parentId, {
    int limit = 60,
    String sortBy = 'SortName',
    String sortOrder = 'Ascending',
    String? includeItemType,
    bool skipCache = false,
    bool paginateAll = false,
  }) async {
    final key = _childCacheKey(
      parentId,
      limit: limit,
      sortBy: sortBy,
      sortOrder: sortOrder,
      includeItemType: includeItemType,
    );
    if (!skipCache && _childrenCache.containsKey(key)) {
      return _childrenCache[key]!;
    }
    final sid = _resolvedServerId;
    final list = <AggregatedItem>[];
    final seenIds = <String>{};
    if (!paginateAll) {
      final res = await _client.itemsApi.getItems(
        parentId: parentId,
        recursive: includeItemType != null,
        includeItemTypes: includeItemType != null ? [includeItemType] : null,
        sortBy: sortBy,
        sortOrder: sortOrder,
        startIndex: 0,
        limit: limit,
        fields: 'ProductionLocations,Studios,Tags,Genres,Overview',
        enableTotalRecordCount: true,
      );
      final raw = (res['Items'] as List?) ?? const [];
      for (final m in raw.whereType<Map<String, dynamic>>()) {
        final item = AggregatedItem(
          id: (m['Id'] ?? '').toString(),
          serverId: sid,
          rawData: m,
        );
        if (item.id.isNotEmpty && seenIds.add(item.id)) list.add(item);
      }
    } else {
      const pageSize = 50;
      const maxPages = 30;
      var startIndex = 0;
      var pages = 0;
      int? lastTotalCount;
      var lastStartIndex = 0;
      while (pages < maxPages) {
        lastStartIndex = startIndex;
        final res = await _client.itemsApi.getItems(
          parentId: parentId,
          recursive: includeItemType != null,
          includeItemTypes: includeItemType != null ? [includeItemType] : null,
          sortBy: sortBy,
          sortOrder: sortOrder,
          startIndex: startIndex,
          limit: pageSize,
          fields: 'ProductionLocations,Studios,Tags,Genres,Overview',
          enableTotalRecordCount: true,
        );
        pages++;
        final totalCount = (res['TotalRecordCount'] as num?)?.toInt();
        if (totalCount != null) lastTotalCount = totalCount;
        final raw = (res['Items'] as List?) ?? const [];
        if (raw.isEmpty) break;
        for (final m in raw.whereType<Map<String, dynamic>>()) {
          final item = AggregatedItem(
            id: (m['Id'] ?? '').toString(),
            serverId: sid,
            rawData: m,
          );
          if (item.id.isNotEmpty && seenIds.add(item.id)) list.add(item);
        }
        startIndex += raw.length;
        if (totalCount != null && startIndex >= totalCount) break;
        if (totalCount == null && raw.length < pageSize) break;
      }
      debugPrint('GWYN_EXHAUST:$parentId:pages=$pages:fetched=${list.length}:total=$lastTotalCount:lastStart=$lastStartIndex:limit=$pageSize');
    }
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
      _loading = _topFolders.isEmpty;
      _preloading = true;
      _preloadTimedOut = false;
      _error = null;
    });
    _preloadTimeoutTimer?.cancel();
    _preloadTimeoutTimer = Timer(_kTabLoadTimeout, () {
      if (mounted && gen == _loadGeneration && _preloading) {
        setState(() => _preloadTimedOut = true);
      }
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
        if (cached.title.isNotEmpty) _hubTitle = gwynCanonicalHubTitle(cached.title);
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
          _hubTitle = gwynCanonicalHubTitle((itemsList.first['Name'] ?? '').toString());
        }
      }
      final sourceLibIds = (widget.libraryIds != null && widget.libraryIds!.isNotEmpty)
          ? widget.libraryIds!
          : <String>[widget.libraryId];
      final rawFolders = <AggregatedItem>[];
      _collapsedChannelFolderIds.clear();
      for (final libId in sourceLibIds) {
        final batch = await _fetchChildren(libId, limit: 150, skipCache: true);
        for (final f in batch) {
          final lowerName = f.name.trim().toLowerCase();
          _collapsedChannelFolderIds.putIfAbsent(lowerName, () => []).add(f.id);
          if (!rawFolders.any((existing) => existing.name.trim().toLowerCase() == lowerName)) {
            rawFolders.add(f);
          }
        }
      }
      final folders = rawFolders;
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

      // Render top folders immediately without waiting on 80-folder preloads.
      final sw = Stopwatch()..start();
      setState(() {
        _topFolders = folders;
        _loading = false;
        _error = null;
      });
      GwynPerfLog.record('surface_first_paint', _hubTitle, sw.elapsedMilliseconds);

      // Prioritize active/Spotlight and core tab folders first so Spotlight
      // renders immediately without waiting behind 70+ genre/decade folders.
      int folderPriority(AggregatedItem f) {
        final fn = f.name.trim().toLowerCase();
        if (fn == 'spotlight') return 0;
        if (fn == 'by service' || fn == "katie's topics") return 1;
        if (fn == 'genres' || fn == 'decades' || fn.contains('by year')) return 2;
        if (fn.contains('trending') || fn.contains('popular') || fn.contains('top rated') || fn.contains('new')) return 3;
        return 4;
      }

      final topList = folders.take(75).toList()
        ..sort((a, b) => folderPriority(a).compareTo(folderPriority(b)));
      final useSkipCache = _childrenCache.isEmpty;
      const batchSize = GwynPerfConfig.maxConcurrentFolderFetches;
      for (var i = 0; i < topList.length; i += batchSize) {
        if (!mounted || gen != _loadGeneration) return;
        final batch = topList.skip(i).take(batchSize);
        await Future.wait(
          batch.map((f) async {
            try {
              final kids = await _fetchChildren(f.id, limit: 200, skipCache: useSkipCache);
              final fn = f.name.trim().toLowerCase();
              if (fn == 'genres' ||
                  fn == 'spotlight' ||
                  fn == 'decades' ||
                  fn.contains('by year') ||
                  fn.contains('explore') ||
                  fn.contains('classic') ||
                  fn == 'by service' ||
                  fn == "katie's topics" ||
                  fn == 'general') {
                final collapsedIds = _collapsedChannelFolderIds[fn] ?? [f.id];
                for (final fid in collapsedIds) {
                  final fKids = fid == f.id
                      ? kids
                      : await _fetchChildren(fid, limit: 200, skipCache: useSkipCache);
                  final subList = fKids.take(80).where((sub) {
                    final st = (sub.type ?? '').toLowerCase();
                    return st == 'folder' || st == 'collectionfolder' || st == 'boxset';
                  }).toList();
                  for (var j = 0; j < subList.length; j += batchSize) {
                    if (!mounted || gen != _loadGeneration) return;
                    await Future.wait(
                      subList.skip(j).take(batchSize).map((sub) async {
                        try {
                          await _fetchChildren(
                            sub.id,
                            limit: 200,
                            skipCache: useSkipCache,
                            paginateAll: fn == 'by service',
                          );
                        } catch (_) {}
                      }),
                    );
                  }
                }
              }
            } catch (_) {
              // Keep any cached children for this folder on partial failure.
            }
          }),
        );
        if (mounted && gen == _loadGeneration) setState(() {});
      }
      if (!mounted || gen != _loadGeneration) return;
      setState(() {
        _preloading = false;
      });
      GwynPerfLog.record('surface_full_paint', _hubTitle, sw.elapsedMilliseconds, detail: 'folders=${topList.length}');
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
          _error = gwynPlainEnglishError(e);
          _loading = false;
        });
      }
    }
  }

  Future<void> _selectSubfolder(
    AggregatedItem folder, {
    String? titleOverride,
    List<String>? mergedFolderIds,
  }) async {
    _saveFocusForHub();
    final effectiveTitle = titleOverride ?? folder.name;
    final key = effectiveTitle.trim().toLowerCase();
    if (mergedFolderIds != null && mergedFolderIds.isNotEmpty) {
      _collapsedChannelFolderIds[key] = mergedFolderIds;
    }
    setState(() {
      _selectedServiceGroup = null;
      _selectedSubTitle = effectiveTitle;
      _selectedSubId = folder.id;
    });
    final folderIds = mergedFolderIds ?? _collapsedChannelFolderIds[key] ?? [folder.id];
    try {
      final fetches = <Future<List<AggregatedItem>>>[
        for (final fid in folderIds) ...[
          _fetchChildren(fid, limit: 80, sortBy: 'CommunityRating,PremiereDate', sortOrder: 'Descending', skipCache: true),
          _fetchChildren(fid, limit: 40, sortBy: 'CriticRating,CommunityRating,PlayCount', sortOrder: 'Descending', skipCache: true),
          _fetchChildren(fid, limit: 80, sortBy: 'DateCreated,PremiereDate', sortOrder: 'Descending', skipCache: true),
          _fetchChildren(fid, limit: 200, sortBy: 'SortName', sortOrder: 'Ascending', skipCache: true),
          _fetchChildren(fid, limit: 10, sortBy: 'CommunityRating,PremiereDate', sortOrder: 'Descending', includeItemType: 'Movie', skipCache: true),
          _fetchChildren(fid, limit: 10, sortBy: 'CommunityRating,PremiereDate', sortOrder: 'Descending', includeItemType: 'Series', skipCache: true),
        ],
      ];
      await Future.wait(fetches);
      // C6: Preload server sub-topic folders under Documentaries topics.
      final subFolders = _childrenCache['${folder.id}:SortName:Ascending:200'] ?? const [];
      for (final sf in subFolders) {
        final t = (sf.type ?? '').toLowerCase();
        if (t == 'folder' || t == 'collectionfolder' || t == 'boxset') {
          await _fetchChildren(sf.id, limit: 40, sortBy: 'CommunityRating,PremiereDate', sortOrder: 'Descending', skipCache: true);
        }
      }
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
    }
    return null;
  }

  Future<void> _openItem(AggregatedItem item) async {
    final t = (item.type ?? '').toLowerCase();
    if (t == 'folder' || t == 'collectionfolder' || t == 'boxset') {
      await _selectSubfolder(item);
      return;
    }
    final current = FocusManager.instance.primaryFocus;
    if (current != null && current.context != null) {
      _savedInteriorFocusNode = current;
    }
    await context.push(
      Destinations.itemOrPhoto(
        item.id,
        serverId: widget.serverId,
        type: item.type,
        channelId: item.channelId,
      ),
    );
    final restore = _savedInteriorFocusNode;
    if (mounted && restore != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (restore.canRequestFocus && restore.context != null) {
          restore.requestFocus();
        }
      });
    }
  }

  List<String> _tabsForHub(String title) {
    final lower = title.toLowerCase();
    if (lower.contains('channel')) return const ['Channels'];
    if (lower.contains('anime')) return const ['Spotlight', 'Genres', 'Decades'];
    if (lower.contains('collection')) return const ['Collections'];
    if (lower.contains('doc')) return const ['Topics'];
    if (lower.contains('brit')) return const ['Overview', 'By Service', 'Series', 'Movies'];
    if (lower.contains('awen')) return const ['Topics'];
    return const ['Spotlight', 'Genres', 'Decades', 'Browse'];
  }

  @override
  Widget build(BuildContext context) {
    final title = _hubTitle.isEmpty ? 'Gwyn' : gwynCanonicalHubTitle(_hubTitle);
    final tabs = _tabsForHub(title);
    final safeTab = _selectedTab.clamp(0, tabs.length - 1);

    final content = Focus(
      skipTraversal: true,
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.arrowUp) {
          NavigationLayout.focusNavbarNotifier.value?.call();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: SafeArea(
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
                  : _selectedServiceGroup != null
                      ? _buildBritanniaServiceDetail(title, _selectedServiceGroup!)
                      : _selectedSubId != null
                          ? _buildSubfolderDetail(title)
                          : _buildHubMain(title, tabs, safeTab),
        ),
      ),
    );
    final inInterior = _selectedServiceGroup != null || _selectedSubId != null;
    final scaffold = Scaffold(
      backgroundColor: _bg,
      body: widget.showNavigationChrome
          ? NavigationLayout(
              activeRoute: Destinations.libraryBrowse.replaceAll(':libraryId', widget.libraryId),
              showBackButton: true,
              child: content,
            )
          : content,
    );
    return PopScope(
      canPop: !inInterior,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && inInterior) {
          _stepBackOneLevel();
        }
      },
      child: NavBackGuard(
        open: inInterior,
        onClose: _stepBackOneLevel,
        child: scaffold,
      ),
    );
  }

  Widget _buildHubMain(String title, List<String> tabs, int safeTab) {
    final lower = title.toLowerCase();
    final isChannels = lower.contains('channel');
    final isAnime = lower.contains('anime');
    final isDocs = lower.contains('doc');
    final isAwen = lower.contains('awen');
    final isBrit = lower.contains('brit');
    final isCollections = lower.contains('collection');

    return ListView(
      key: PageStorageKey('gwyn_hub_${widget.libraryId}'),
      controller: _scrollController,
      padding: const EdgeInsets.fromLTRB(56, 8, 56, 36),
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
                child: FocusTraversalGroup(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (int i = 0; i < tabs.length; i++)
                        _GwynHubTabPill(
                          label: tabs[i],
                          focusNode: _tabFocusNodeAt(i),
                          autofocus: i == safeTab,
                          selected: safeTab == i,
                          onArrowUp: () => NavigationLayout.focusNavbarNotifier.value?.call(),
                          onPressed: () {
                            setState(() => _selectedTab = i);
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (mounted) _tabFocusNodeAt(i).requestFocus();
                            });
                          },
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 18),

        // Channels Hub: channel tiles ONLY (no Top-10 rows on hub)
        if (isChannels)
          _buildTileGrid(_topFolders, subtitle: 'Channel'),

        // Documentaries Hub (5 topics) or Awen Hub (24 topics, Gaia first, Sound Healing cut)
        if (isDocs || isAwen) ...[
          Builder(
            builder: (_) {
              final topics = isAwen ? gwynOrderAwenTopics(_topFolders) : _flattenedDocsTopics();
              if (isAwen) {
                debugPrint('AWEN_TOPICS:${topics.length}|${topics.map((t) => t.name).join(", ")}');
              } else {
                debugPrint('DOCS_TOPICS:${topics.length}|${topics.map((t) => t.name).join(", ")}');
              }
              return _buildTileGrid(
                topics,
                subtitle: isAwen ? 'Awen Topic' : 'Documentary Topic',
              );
            },
          ),
        ],

        // Britannia Hub: By Service tiles + Spotlight/Genre rows
        if (isBrit) ...[
          _buildBritanniaBody(tabs[safeTab]),
        ],

        // Anime Hub: Spotlight (rows only) / Genres (37 pills A-Z) / Decades (decade rows only)
        if (isAnime) ...[
          if (tabs[safeTab] == 'Genres') ...[
            _buildAnimeGenreTiles(),
            const SizedBox(height: 18),
          ],
          _buildAnimeTabRows(tabs[safeTab]),
        ],

        // Collections Hub: boxset / collection tiles (exclude generic pseudo-collections)
        if (isCollections)
          _buildTileGrid(
            _topFolders.where((f) {
              final fn = f.name.trim().toLowerCase();
              return fn != 'trending movies' &&
                  fn != 'new movies' &&
                  fn != 'popular movies' &&
                  fn != 'top rated movies' &&
                  fn != 'trending series' &&
                  fn != 'new series' &&
                  fn != 'popular series' &&
                  fn != 'top rated series';
            }).toList(),
            subtitle: 'Collection',
          ),

        // Movies / Series Hubs: Spotlight / Genres / Decades / Browse
        if (!isChannels && !isDocs && !isAwen && !isBrit && !isAnime && !isCollections)
          _buildMoviesSeriesBody(tabs[safeTab]),
      ],
    );
  }

  Widget _buildMoviesSeriesBody(String tab) {
    if (tab == 'Decades') {
      final hubLower = _hubTitle.toLowerCase();
      final mediaTypeFilter = hubLower.contains('movie')
          ? 'movie'
          : (hubLower.contains('series') ? 'series' : null);
      final expanded = <String, List<AggregatedItem>>{
        ..._flatFolderCache(),
      };
      // Include loaded subfolder children so year/classics folders resolve.
      for (final entry in _childrenCache.entries) {
        final fid = entry.key.split(':').first;
        expanded.putIfAbsent(fid, () => entry.value);
      }
      final decadeGroups = gwynResolveDecadeGroups(
        _topFolders,
        expanded,
        mediaTypeFilter: mediaTypeFilter,
      );
      if (decadeGroups.isEmpty) {
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 32),
          child: Text(
            'No titles by decade found.',
            style: TextStyle(color: Colors.white70, fontSize: 15),
          ),
        );
      }
      return Wrap(
        spacing: 14,
        runSpacing: 14,
        children: [
          for (final g in decadeGroups)
            _GwynFocusableCard(
              onTap: () => _openTopicGroup(g),
              borderRadius: 12,
              builder: (focused) => Container(
                width: 240,
                height: 112,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: focused ? const Color(0xFF1C2D31) : _panel,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: focused ? _green : const Color(0x6634F5A5),
                    width: focused ? 3.0 : 1.0,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '${g.items.length} TITLES',
                      style: const TextStyle(
                        color: _green,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.0,
                      ),
                    ),
                    Text(
                      g.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: focused ? _green : Colors.white,
                        fontSize: 18,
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

    final targetFolder = _topFolders.where(
      (f) => f.name.toLowerCase() == tab.toLowerCase(),
    );
    if (targetFolder.isEmpty) {
      debugPrint('UNMAPPED_TAB:$_hubTitle:$tab');
      return const SizedBox.shrink();
    }

    final f = targetFolder.first;
    final children = _cachedChildren(f.id) ?? const [];
    if (children.isEmpty) {
      if (_preloading && !_preloadTimedOut) {
        _fetchChildren(f.id, limit: 200).then((_) {
          if (mounted) setState(() {});
        });
        return const Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: CircularProgressIndicator(color: _green)),
        );
      }
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Text(
          'No titles available in $tab.',
          style: const TextStyle(color: Colors.white70, fontSize: 15),
        ),
      );
    }

    final filtered = tab == 'Browse' ? filterBrowseMinItems(children) : children;
    if (tab == 'Genres' || tab == 'Browse') {
      return _buildTileGrid(filtered, subtitle: tab);
    }
    final seenRowKeys = <String>{};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final sub in filtered.take(12))
          _buildFolderPreviewRow(sub, seenRowKeys: seenRowKeys),
      ],
    );
  }

  Map<String, List<AggregatedItem>> _flatFolderCache() {
    final out = <String, List<AggregatedItem>>{};
    for (final f in _topFolders) {
      final kids = _childrenCache['${f.id}:SortName:Ascending:200'] ??
          _childrenCache['${f.id}:SortName:Ascending:40'] ??
          _childrenCache['${f.id}:SortName:Ascending:60'] ??
          _childrenCache['${f.id}:SortName:Ascending:80'];
      if (kids != null) out[f.id] = kids;
    }
    return out;
  }

  List<AggregatedItem> _flattenedDocsTopics() {
    final out = <AggregatedItem>[];
    final seenNames = <String>{};
    for (final f in _topFolders) {
      final kids = _childrenCache['${f.id}:SortName:Ascending:200'] ??
          _childrenCache['${f.id}:SortName:Ascending:40'] ??
          const <AggregatedItem>[];
      final folderKids = kids.where((k) {
        final t = (k.type ?? '').toLowerCase();
        return t == 'folder' || t == 'collectionfolder' || t == 'boxset';
      }).toList();
      if (folderKids.isNotEmpty) {
        for (final sub in folderKids) {
          final ln = sub.name.trim().toLowerCase();
          if (seenNames.add(ln)) out.add(sub);
        }
      } else {
        final ln = f.name.trim().toLowerCase();
        if (seenNames.add(ln)) out.add(f);
      }
    }
    return gwynFilterDocumentariesTopics(out);
  }

  (List<AggregatedItem>, Map<String, List<AggregatedItem>>) _britanniaFlattened() {
    final folders = <AggregatedItem>[];
    final cache = <String, List<AggregatedItem>>{};
    for (final top in _topFolders) {
      final topName = top.name.trim().toLowerCase();
      final collapsedIds = _collapsedChannelFolderIds[topName] ?? [top.id];
      var hadSubfolders = false;
      for (final cid in collapsedIds) {
        final topKids = _childrenCache['$cid:SortName:Ascending:200'] ??
            _childrenCache['$cid:SortName:Ascending:40'];
        if (topKids == null) continue;
        for (final sub in topKids) {
          final st = (sub.type ?? '').toLowerCase();
          if (st == 'folder' || st == 'collectionfolder' || st == 'boxset') {
            hadSubfolders = true;
            folders.add(sub);
            final subKids = _childrenCache['${sub.id}:SortName:Ascending:200'] ??
                _childrenCache['${sub.id}:SortName:Ascending:40'];
            if (subKids != null) cache[sub.id] = subKids;
          }
        }
      }
      if (!hadSubfolders) {
        folders.add(top);
        final kids = _childrenCache['${top.id}:SortName:Ascending:200'] ??
            _childrenCache['${top.id}:SortName:Ascending:40'];
        if (kids != null) cache[top.id] = kids;
      }
    }
    return (folders, cache);
  }

  Widget _buildBritanniaBody(String tab) {
    final (britFolders, loaded) = _britanniaFlattened();
    final serviceGroups = buildBritanniaServiceGroups(britFolders, loaded);

    if (tab == 'By Service') {
      for (final g in serviceGroups) {
        final sCnt = filterByMediaType(g.items, 'series').length;
        final mCnt = filterByMediaType(g.items, 'movie').length;
        debugPrint('V185_SERVICE_SUMMARY:${g.title}:tile=${g.items.length}:series=$sCnt:movies=$mCnt');
      }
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
                _GwynFocusableCard(
                  onTap: () => _openTopicGroup(g),
                  borderRadius: 12,
                  builder: (focused) => Container(
                    width: 210,
                    height: 112,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: focused ? const Color(0xFF1C2D31) : _panel,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: focused ? _green : const Color(0x6634F5A5),
                        width: focused ? 3.0 : 1.0,
                      ),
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

    final nonDocFolders = britFolders
        .where((f) => !f.name.toLowerCase().contains('documentar'))
        .toList();
    final seenRowKeys = <String>{};
    if (tab == 'Series' || tab == 'Movies') {
      final target = tab == 'Series' ? 'series' : 'movie';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final sec in nonDocFolders)
            _buildFolderPreviewRow(sec, typeFilter: target, strictGb: true, seenRowKeys: seenRowKeys),
        ],
      );
    }

    // Overview: By Service summary + strict-GB folder rows (no British Documentaries)
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final g in serviceGroups) _buildPosterRow(g.title, g.items),
        for (final sec in nonDocFolders) _buildFolderPreviewRow(sec, strictGb: true, seenRowKeys: seenRowKeys),
      ],
    );
  }

  List<AggregatedItem> _animeFoldersForScope(String? scopeLower) {
    final out = <AggregatedItem>[];
    final seenIds = <String>{};
    for (final f in _topFolders) {
      final fn = f.name.trim().toLowerCase();
      final matchesScope = scopeLower == null || fn == scopeLower;
      if (!matchesScope && scopeLower != null) continue;
      final collapsedIds = _collapsedChannelFolderIds[fn] ?? [f.id];
      final kids = <AggregatedItem>[
        for (final fid in collapsedIds)
          ...(_childrenCache['$fid:SortName:Ascending:200'] ?? const []),
      ];
      for (final k in kids) {
        final kt = (k.type ?? '').toLowerCase();
        if (kt == 'folder' || kt == 'collectionfolder' || kt == 'boxset') {
          if (seenIds.add(k.id)) out.add(k);
        }
      }
      if (kids.every((k) {
        final kt = (k.type ?? '').toLowerCase();
        return kt != 'folder' && kt != 'collectionfolder' && kt != 'boxset';
      })) {
        if (seenIds.add(f.id)) out.add(f);
      }
    }
    return out;
  }

  Widget _buildAnimeGenreTiles() {
    final loaded = _flatFolderCache();
    final genreFolders = _animeFoldersForScope('genres');
    final sourceFolders = genreFolders.isNotEmpty ? genreFolders : _topFolders;
    for (final f in sourceFolders) {
      final kids = _childrenCache['${f.id}:SortName:Ascending:200'] ??
          _childrenCache['${f.id}:SortName:Ascending:40'];
      if (kids != null) loaded[f.id] = kids;
    }
    final resolved = resolveAnimeGenreTiles(sourceFolders, loaded);
    debugPrint(
      'ANIME_RECONCILE: tiles(${resolved.visible.length}) folders_mapped(${resolved.foldersMapped}) '
      'unmapped(${resolved.serverFoldersWithoutTile.length})=[${resolved.serverFoldersWithoutTile.join(", ")}] '
      'hidden(${resolved.hidden.length})=[${resolved.hidden.join(", ")}] '
      'tiles_missing_folder(${resolved.tilesWithoutServerFolder.length})=[${resolved.tilesWithoutServerFolder.join(", ")}]',
    );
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
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final entry in resolved.visible)
              _GwynFocusableCard(
                onTap: () => _selectSubfolder(
                  entry.folder,
                  titleOverride: entry.canonicalName,
                  mergedFolderIds: entry.folders.map((f) => f.id).toList(),
                ),
                borderRadius: 20,
                scaleOnFocus: false,
                builder: (focused) => Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: focused ? _green.withValues(alpha: 0.25) : _panel,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: focused ? _green : const Color(0x5534F5A5),
                      width: focused ? 2.0 : 1.0,
                    ),
                  ),
                  child: Text(
                    entry.canonicalName,
                    style: TextStyle(
                      color: focused ? _green : Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildAnimeTabRows(String tab) {
    final loaded = _flatFolderCache();
    final scoped = _animeFoldersForScope(tab.toLowerCase());
    if (tab == 'Decades' && scoped.isEmpty) {
      final expanded = <String, List<AggregatedItem>>{...loaded};
      for (final entry in _childrenCache.entries) {
        final fid = entry.key.split(':').first;
        expanded.putIfAbsent(fid, () => entry.value);
      }
      final decadeGroups = gwynResolveDecadeGroups(_topFolders, expanded);
      if (decadeGroups.isNotEmpty) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final g in decadeGroups) _buildPosterRow(g.title, g.items, inAnime: true),
          ],
        );
      }
    }
    final filteredFolders = scoped.isNotEmpty ? scoped : _animeFoldersForScope(null);
    for (final f in filteredFolders) {
      final kids = _childrenCache['${f.id}:SortName:Ascending:200'] ??
          _childrenCache['${f.id}:SortName:Ascending:40'];
      if (kids != null) loaded[f.id] = kids;
    }
    if (filteredFolders.isEmpty) {
      debugPrint('UNMAPPED_TAB:Anime:$tab');
      if (_preloading && !_preloadTimedOut) {
        return const Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: CircularProgressIndicator(color: _green)),
        );
      }
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Text(
          'No titles available in $tab.',
          style: const TextStyle(color: Colors.white70, fontSize: 15),
        ),
      );
    }
    final rows = <Widget>[
      for (final sec in filteredFolders.take(16)) ...[
        if ((loaded[sec.id] ?? const []).any((i) => (i.type ?? '').toLowerCase() == 'series'))
          _buildPosterRow(
            '${sec.name} · Series',
            gwynSortByPopularityOrRating(filterByMediaType(loaded[sec.id]!, 'series')),
            inAnime: true,
          ),
        if ((loaded[sec.id] ?? const []).any((i) => (i.type ?? '').toLowerCase() == 'movie'))
          _buildPosterRow(
            '${sec.name} · Movies',
            gwynSortByPopularityOrRating(filterByMediaType(loaded[sec.id]!, 'movie')),
            inAnime: true,
          ),
      ],
    ];
    if (rows.isEmpty) {
      if (_preloading && !_preloadTimedOut) {
        return const Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: CircularProgressIndicator(color: _green)),
        );
      }
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Text(
          'No titles available in $tab.',
          style: const TextStyle(color: Colors.white70, fontSize: 15),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: rows,
    );
  }

  Widget _buildBritanniaServiceDetail(String hubTitle, GwynTopicRow group) {
    final series = filterByMediaType(group.items, 'series');
    final movies = filterByMediaType(group.items, 'movie');
    final byGenre = <String, List<AggregatedItem>>{};
    for (final item in group.items) {
      final genres = (item.rawData['Genres'] as List?)?.map((e) => e.toString()) ?? const [];
      for (final g in genres) {
        byGenre.putIfAbsent(g, () => []).add(item);
      }
    }
    final seenBritanniaKeys = <String>{};
    return ListView(
      padding: const EdgeInsets.fromLTRB(56, 8, 56, 36),
      children: [
        Focus(
          skipTraversal: true,
          onKeyEvent: (_, event) {
            if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.arrowUp) {
              NavigationLayout.focusNavbarNotifier.value?.call();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: Row(
            children: [
              OutlinedButton.icon(
                onPressed: _stepBackOneLevel,
                icon: const Icon(Icons.arrow_back, color: _green, size: 18),
                label: const Text('Back to Britannia', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                style: _gwynBackButtonStyle(),
              ),
              const SizedBox(width: 16),
              Text(
                group.title,
                style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (series.isNotEmpty) _buildPosterRow('Series', series, seenRowKeys: seenBritanniaKeys),
        if (movies.isNotEmpty) _buildPosterRow('Movies', movies, seenRowKeys: seenBritanniaKeys),
        for (final entry in byGenre.entries.take(6))
          if (entry.value.length >= gwynMinItemsFloor)
            _buildPosterRow(entry.key, entry.value, seenRowKeys: seenBritanniaKeys),
      ],
    );
  }

  Widget _buildSubfolderDetail(String hubTitle) {
    final sid = _selectedSubId!;
    final topicName = _selectedSubTitle ?? '';
    final folderIds = _collapsedChannelFolderIds[topicName.trim().toLowerCase()] ?? [sid];

    List<AggregatedItem> dedupe(Iterable<AggregatedItem> src) {
      final seen = <String>{};
      return [for (final i in src) if (seen.add(i.id)) i];
    }

    final alphaItems = dedupe([
      for (final fid in folderIds)
        ...(_childrenCache['$fid:SortName:Ascending:200'] ??
            _childrenCache['$fid:SortName:Ascending:80'] ??
            const []),
    ]);
    final ratingItems = <AggregatedItem>[
      for (final fid in folderIds)
        ...(_childrenCache['$fid:CommunityRating,PremiereDate:Descending:80'] ?? const []),
    ];
    final popularItems = <AggregatedItem>[
      for (final fid in folderIds)
        ...(_childrenCache['$fid:CriticRating,CommunityRating,PlayCount:Descending:40'] ??
            const []),
    ];
    final newItems = <AggregatedItem>[
      for (final fid in folderIds)
        ...(_childrenCache['$fid:DateCreated,PremiereDate:Descending:80'] ?? const []),
    ];

    final isChannel = hubTitle.toLowerCase().contains('channel') ||
        gwynStreamingChannelNames.contains(topicName);
    final channelMovieItems = dedupe([
      for (final fid in folderIds)
        ...(_childrenCache['$fid:CommunityRating,PremiereDate:Descending:10:Movie'] ?? const []),
    ]);
    final channelSeriesItems = dedupe([
      for (final fid in folderIds)
        ...(_childrenCache['$fid:CommunityRating,PremiereDate:Descending:10:Series'] ?? const []),
    ]);
    if (isChannel) {
      debugPrint(
        'CHANNEL_TOP10_SOURCE:$topicName:movieQuery=${channelMovieItems.length},'
        'seriesQuery=${channelSeriesItems.length},'
        'fallbackMovies=${channelMovieItems.isEmpty},'
        'fallbackSeries=${channelSeriesItems.isEmpty}',
      );
    }
    final channelRows = isChannel
        ? buildChannelTop10RowsFromQueries(
            movieItems: channelMovieItems,
            seriesItems: channelSeriesItems,
          )
        : const <GwynTopicRow>[];

    // C6: Documentaries sub-topic rows come strictly from server sub-topic folders.
    final serverSubFolders = alphaItems.where((i) {
      final t = (i.type ?? '').toLowerCase();
      return t == 'folder' || t == 'collectionfolder' || t == 'boxset';
    }).toList();
    final subChildrenMap = <String, List<AggregatedItem>>{
      for (final sf in serverSubFolders)
        sf.id: _childrenCache['${sf.id}:CommunityRating,PremiereDate:Descending:40'] ??
            _childrenCache['${sf.id}:SortName:Ascending:200'] ??
            const [],
    };
    final docRes = resolveDocumentariesServerSubTopics(
      topicName,
      serverSubFolders,
      subChildrenMap,
    );
    if (docRes.extraServerFolders.isNotEmpty) {
      debugPrint('DOC_EXTRA_SUBTOPIC:$topicName:${docRes.extraServerFolders.join(", ")}');
    }

    final isCollectionsHub = hubTitle.toLowerCase().contains('collection');
    final isAnimeHub = hubTitle.toLowerCase().contains('anime');
    final isYearOrDecade = topicName.toLowerCase().contains('by year') ||
        topicName.toLowerCase().contains('decade');
    final leafAlpha = gwynDedupeItemsCanonical(
      alphaItems.where((i) {
        final t = (i.type ?? '').toLowerCase();
        return t != 'folder' && t != 'collectionfolder' && t != 'boxset';
      }),
    );
    final animeSeries = isAnimeHub
        ? gwynSortByPopularityOrRating(filterByMediaType(leafAlpha, 'series'))
        : const <AggregatedItem>[];
    final animeMovies = isAnimeHub
        ? gwynSortByPopularityOrRating(filterByMediaType(leafAlpha, 'movie'))
        : const <AggregatedItem>[];
    final animeTypeRows = <GwynTopicRow>[
      if (animeSeries.isNotEmpty) GwynTopicRow(title: 'ANIME·SERIES', items: animeSeries),
      if (animeMovies.isNotEmpty) GwynTopicRow(title: 'ANIME·MOVIE', items: animeMovies),
    ];
    final collectionBlockRows = isCollectionsHub
        ? gwynPartitionCollectionBlocks(
            leafAlpha,
            includeKatieBlocks: _isKatieProfile,
          )
        : const <GwynTopicRow>[];
    final subTopicTypeRows = <GwynTopicRow>[
      if (!isCollectionsHub && !isChannel && !docRes.rows.isNotEmpty && serverSubFolders.isNotEmpty)
        for (final sf in serverSubFolders)
          if ((subChildrenMap[sf.id] ?? const []).isNotEmpty)
            GwynTopicRow(
              title: sf.name,
              items: gwynDedupeItemsCanonical(subChildrenMap[sf.id]!),
            ),
    ];
    final decadeRows = isYearOrDecade
        ? gwynResolveDecadeGroups(
            [AggregatedItem(id: sid, serverId: widget.serverId ?? '', rawData: {'Id': sid, 'Name': topicName, 'Type': 'Folder'})],
            {sid: alphaItems, ...subChildrenMap},
          )
        : const <GwynTopicRow>[];
    final extraRows = gwynDedupeRowsAcrossScreen([
      ...channelRows,
      ...animeTypeRows,
      ...docRes.rows,
      ...collectionBlockRows,
      ...decadeRows,
      ...subTopicTypeRows,
    ]);
    final leafRating = gwynDedupeItemsCanonical(
      ratingItems.where((i) {
        final t = (i.type ?? '').toLowerCase();
        return t != 'folder' && t != 'collectionfolder' && t != 'boxset';
      }),
    );
    final leafPopular = gwynDedupeItemsCanonical(
      popularItems.where((i) {
        final t = (i.type ?? '').toLowerCase();
        return t != 'folder' && t != 'collectionfolder' && t != 'boxset';
      }),
    );
    final leafNew = gwynDedupeItemsCanonical(
      newItems.where((i) {
        final t = (i.type ?? '').toLowerCase();
        return t != 'folder' && t != 'collectionfolder' && t != 'boxset';
      }),
    );
    final trending = gwynSortByPopularityOrRating(
      leafRating.isNotEmpty ? leafRating : leafAlpha,
    ).take(20).toList();
    final popular = (leafPopular.isNotEmpty ? leafPopular : gwynSortByPopularityOrRating(leafAlpha))
        .take(20)
        .toList();
    final newest = gwynSortByNew(
      leafNew.isNotEmpty ? leafNew : leafAlpha,
    ).take(20).toList();
    final azAll = [...leafAlpha]..sort((a, b) => a.name.compareTo(b.name));
    final suppressGenericRows = isCollectionsHub || isChannel || isYearOrDecade;
    final genericRows = suppressGenericRows
        ? const <GwynTopicRow>[]
        : gwynDedupeRowsAcrossScreen([
            if (trending.isNotEmpty) GwynTopicRow(title: 'Trending', items: trending),
            if (popular.isNotEmpty) GwynTopicRow(title: 'Popular', items: popular),
            if (newest.isNotEmpty) GwynTopicRow(title: 'New', items: newest),
            if (azAll.isNotEmpty) GwynTopicRow(title: 'A–Z', items: azAll),
          ]);

    final isKidsInterior = topicName.trim().toLowerCase() == 'kids';
    final seenSubKeys = <String>{};
    return ListView(
      key: PageStorageKey('gwyn_sub_${sid}'),
      padding: const EdgeInsets.fromLTRB(56, 8, 56, 36),
      children: [
        Focus(
          skipTraversal: true,
          onKeyEvent: (_, event) {
            if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.arrowUp) {
              NavigationLayout.focusNavbarNotifier.value?.call();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: Row(
            children: [
              OutlinedButton.icon(
                onPressed: _stepBackOneLevel,
                icon: const Icon(Icons.arrow_back, color: _green, size: 18),
                label: Text('Back to $hubTitle', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                style: _gwynBackButtonStyle(),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  gwynStripDisplayTitle(topicName),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(width: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: _panel,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.white24),
                ),
                child: const Text(
                  'Sort: Default',
                  style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (isChannel && serverSubFolders.isNotEmpty) ...[
          _buildTileGrid(serverSubFolders, subtitle: 'Network'),
          const SizedBox(height: 16),
        ],
        for (final row in extraRows)
          _buildPosterRow(row.title, row.items, inAnime: isAnimeHub, allowKids: isKidsInterior, seenRowKeys: seenSubKeys),
        for (final row in genericRows)
          _buildPosterRow(row.title, row.items, inAnime: isAnimeHub, allowKids: isKidsInterior, seenRowKeys: seenSubKeys),
      ],
    );
  }

  ButtonStyle _gwynBackButtonStyle() {
    return OutlinedButton.styleFrom(
      foregroundColor: _green,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ).copyWith(
      side: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.focused)) {
          return const BorderSide(color: Colors.white, width: 2.5);
        }
        return const BorderSide(color: _green, width: 1.2);
      }),
      backgroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.focused)) {
          return _green.withValues(alpha: 0.28);
        }
        return Colors.transparent;
      }),
    );
  }

  Widget _buildTileGrid(List<AggregatedItem> folders, {required String subtitle}) {
    final sorted = subtitle.toLowerCase() == 'genres'
        ? ([...folders]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())))
        : folders;
    return Wrap(
      spacing: 14,
      runSpacing: 14,
      children: [
        for (final f in sorted)
          _GwynFocusableCard(
            onTap: () => _selectSubfolder(f),
            borderRadius: 12,
            builder: (focused) => Container(
              width: 210,
              height: 112,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: focused ? const Color(0xFF1C2D31) : _panel,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: focused ? _green : const Color(0x6634F5A5),
                  width: focused ? 3.0 : 1.0,
                ),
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
                    style: TextStyle(
                      color: focused ? _green : Colors.white,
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
    Set<String>? seenRowKeys,
  }) {
    var items = _cachedChildren(folder.id);
    if (items == null) {
      _fetchChildren(folder.id, limit: 200).then((_) {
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
    items = gwynDedupeItemsCanonical(items);
    if (seenRowKeys != null) {
      items = [
        for (final item in items)
          if (seenRowKeys.add(gwynCanonicalItemKey(item))) item,
      ];
    }
    if (items.isEmpty) return const SizedBox.shrink();
    return _buildPosterRow(
      folder.name,
      gwynSortByPopularityOrRating(items),
      inAnime: inAnime,
    );
  }

  Widget _buildPosterRow(
    String title,
    List<AggregatedItem> items, {
    bool inAnime = false,
    bool allowKids = false,
    Set<String>? seenRowKeys,
    VoidCallback? onHeaderTap,
  }) {
    var visibleItems = items
        .where(
          (item) =>
              (allowKids || !gwynIsKidsItem(item)) &&
              (inAnime || !gwynIsAnimeItem(item)) &&
              !gwynIsSportsItem(item),
        )
        .toList();
    visibleItems = gwynDedupeItemsCanonical(visibleItems);
    if (seenRowKeys != null) {
      visibleItems = [
        for (final item in visibleItems)
          if (seenRowKeys.add(gwynCanonicalItemKey(item))) item,
      ];
    }
    if (visibleItems.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (onHeaderTap != null)
          _GwynFocusableCard(
            onTap: onHeaderTap,
            borderRadius: 8,
            scaleOnFocus: false,
            builder: (focused) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: focused ? _green.withValues(alpha: 0.18) : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
                border: focused ? Border.all(color: _green, width: 2.0) : null,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: focused ? _green : Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Icon(Icons.chevron_right, color: _green, size: 20),
                ],
              ),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              title,
              style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800),
            ),
          ),
        SizedBox(
          height: 326,
          child: ListView.separated(
            clipBehavior: Clip.none,
            padding: const EdgeInsets.only(left: 10, right: 10, top: 14, bottom: 12),
            scrollDirection: Axis.horizontal,
            itemCount: visibleItems.length,
            separatorBuilder: (_, __) => const SizedBox(width: 14),
            itemBuilder: (context, idx) {
              final item = visibleItems[idx];
              final url = _posterUrl(item);
              final badge = gwynTypeBadgeLabel(item, inAnimeHub: inAnime);
              final displayTitle = gwynStripDisplayTitle(item.name);
              return _GwynFocusableCard(
                onTap: () => _openItem(item),
                scaleOnFocus: true,
                borderRadius: 10,
                builder: (focused) => SizedBox(
                  width: 158,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 158,
                        height: 237,
                        child: Container(
                          decoration: BoxDecoration(
                            color: _panel,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              if (url != null)
                                CachedNetworkImage(
                                  imageUrl: url,
                                  memCacheWidth: GwynPerfConfig.posterDecodeWidth,
                                  fit: BoxFit.cover,
                                  fadeInDuration: Duration.zero,
                                  placeholder: (_, __) => _posterPlaceholder(displayTitle),
                                  errorWidget: (_, __, ___) => _posterPlaceholder(displayTitle),
                                )
                              else
                                _posterPlaceholder(displayTitle),
                              if (badge.isNotEmpty)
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
                      const SizedBox(height: 6),
                      if (focused)
                        ConstrainedBox(
                          constraints: const BoxConstraints(
                            minWidth: 158,
                            maxWidth: 158,
                            minHeight: 36,
                          ),
                          child: Text(
                            displayTitle,
                            softWrap: true,
                            overflow: TextOverflow.visible,
                            style: const TextStyle(
                              color: _green,
                              fontSize: 12,
                              height: 1.25,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        )
                      else
                        const SizedBox(height: 36),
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

class _GwynFocusableCard extends StatefulWidget {
  final VoidCallback onTap;
  final double borderRadius;
  final bool scaleOnFocus;
  final Widget Function(bool focused) builder;

  const _GwynFocusableCard({
    required this.onTap,
    required this.borderRadius,
    this.scaleOnFocus = true,
    required this.builder,
  });

  @override
  State<_GwynFocusableCard> createState() => _GwynFocusableCardState();
}

class _GwynFocusableCardState extends State<_GwynFocusableCard> {
  static const _green = Color(0xFF34F5A5);
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Focus(
      onFocusChange: (f) {
        if (!mounted) return;
        setState(() => _focused = f);
        if (f) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            if (Scrollable.maybeOf(context) != null) {
              Scrollable.ensureVisible(
                context,
                alignment: 0.08,
                alignmentPolicy: ScrollPositionAlignmentPolicy.explicit,
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
              );
            }
          });
        }
      },
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent && event.logicalKey.isSelectKey) {
          widget.onTap();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: (widget.scaleOnFocus && _focused) ? 1.05 : 1.0,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          child: Container(
            foregroundDecoration: _focused
                ? BoxDecoration(
                    borderRadius: BorderRadius.circular(widget.borderRadius),
                    border: Border.all(color: _green, width: 3.0),
                  )
                : null,
            child: widget.builder(_focused),
          ),
        ),
      ),
    );
  }
}

class _GwynHubTabPill extends StatefulWidget {
  final String label;
  final bool selected;
  final FocusNode? focusNode;
  final bool autofocus;
  final VoidCallback? onArrowUp;
  final VoidCallback onPressed;

  const _GwynHubTabPill({
    required this.label,
    required this.selected,
    this.focusNode,
    this.autofocus = false,
    this.onArrowUp,
    required this.onPressed,
  });

  @override
  State<_GwynHubTabPill> createState() => _GwynHubTabPillState();
}

class _GwynHubTabPillState extends State<_GwynHubTabPill> {
  static const _panel = Color(0xFF141D21);
  static const _green = Color(0xFF34F5A5);
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    // B3 (C1): All three pill states must be visually distinct:
    // - focused+selected: solid green fill + white 2.5px outer ring + glow
    // - selected-not-focused: solid green fill, no ring, no glow
    // - focused-not-selected: dark panel fill + green 2.5px ring + glow
    final bg = widget.selected ? _green : _panel;
    final fg = widget.selected
        ? const Color(0xFF0A1412)
        : (_focused ? _green : Colors.white);
    final border = _focused
        ? Border.all(color: widget.selected ? Colors.white : _green, width: 2.5)
        : Border.all(
            color: widget.selected ? _green : const Color(0x5534F5A5),
            width: 1.2,
          );

    return Focus(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.arrowUp) {
          widget.onArrowUp?.call();
          return KeyEventResult.handled;
        }
        if (event is KeyDownEvent && event.logicalKey.isSelectKey) {
          widget.onPressed();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onPressed,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(22),
            border: border,
            boxShadow: _focused
                ? [
                    BoxShadow(
                      color: _green.withValues(alpha: 0.45),
                      blurRadius: 12,
                      spreadRadius: 1,
                    ),
                  ]
                : null,
          ),
          child: Text(
            widget.label,
            style: TextStyle(
              color: fg,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}
