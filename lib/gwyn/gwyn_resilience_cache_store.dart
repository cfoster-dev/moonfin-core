import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../data/models/aggregated_item.dart';
import '../util/platform_detection.dart';
import 'gwyn_catalog_rules.dart';

/// Persisted snapshot for a single Gwyn Hub (`GwynHubScreen`), scoped per
/// `(serverId, userId, libraryId)`.
class GwynHubCacheSnapshot {
  final String title;
  final List<AggregatedItem> topFolders;
  final Map<String, List<AggregatedItem>> childrenByKey;

  const GwynHubCacheSnapshot({
    required this.title,
    required this.topFolders,
    required this.childrenByKey,
  });

  bool get isEmpty => topFolders.isEmpty;
}

/// R4 persistent last-good store for Gwyn Hubs and Item Detail screens.
///
/// Cache files are strictly partitioned by `(serverId, userId)` so switching
/// profiles (Chris <-> Katie) never overwrites or leaks cached payloads across
/// profiles. Entries never expire on age and are never deleted on empty/failed
/// refreshes.
class GwynResilienceCacheStore {
  final Future<Directory> Function()? _directoryProvider;

  GwynResilienceCacheStore({
    Future<Directory> Function()? directoryProvider,
  }) : _directoryProvider = directoryProvider;

  Future<Directory> _baseDir() async {
    final override = _directoryProvider;
    if (override != null) return override();
    return PlatformDetection.isAppleTV
        ? getApplicationCacheDirectory()
        : getApplicationSupportDirectory();
  }

  Directory _profileDirSync(String serverId, String userId, Directory base) {
    final scope = gwynStableHashHex('${serverId.trim()}|${userId.trim()}');
    final dir = Directory('${base.path}/gwyn_r4_cache/$scope');
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return dir;
  }

  Future<Directory> _profileDir(String serverId, String userId) async {
    final base = await _baseDir();
    return _profileDirSync(serverId, userId, base);
  }

  Future<File> _hubFile(String serverId, String userId, String libraryId) async {
    final dir = await _profileDir(serverId, userId);
    final key = gwynStableHashHex('hub:$libraryId');
    return File('${dir.path}/hub_$key.json');
  }

  Future<File> _itemFile(String serverId, String userId, String itemId) async {
    final dir = await _profileDir(serverId, userId);
    final key = gwynStableHashHex('item:$itemId');
    return File('${dir.path}/item_$key.json');
  }

  /// Reads the last-good hub snapshot for `(serverId, userId, libraryId)`.
  /// Returns null on miss or corrupt payload; never expires by age.
  Future<GwynHubCacheSnapshot?> readHub({
    required String serverId,
    required String userId,
    required String libraryId,
  }) async {
    try {
      final file = await _hubFile(serverId, userId, libraryId);
      if (!file.existsSync()) return null;
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is! Map<String, dynamic>) return null;
      if (decoded['serverId'] != serverId ||
          decoded['userId'] != userId ||
          decoded['libraryId'] != libraryId) {
        return null;
      }
      final title = (decoded['title'] ?? '').toString();
      final topFolders = _decodeItems(decoded['topFolders']);
      if (topFolders.isEmpty) return null;

      final children = <String, List<AggregatedItem>>{};
      final rawChildren = decoded['childrenByKey'];
      if (rawChildren is Map) {
        for (final entry in rawChildren.entries) {
          final k = entry.key.toString();
          final items = _decodeItems(entry.value);
          if (items.isNotEmpty) {
            children[k] = items;
          }
        }
      }
      return GwynHubCacheSnapshot(
        title: title,
        topFolders: topFolders,
        childrenByKey: children,
      );
    } catch (_) {
      return null;
    }
  }

  /// Persists [snapshot] only when `topFolders` is non-empty. Empty snapshots
  /// never erase an existing last-good cache.
  Future<void> writeHub({
    required String serverId,
    required String userId,
    required String libraryId,
    required GwynHubCacheSnapshot snapshot,
  }) async {
    if (snapshot.topFolders.isEmpty) return;
    try {
      final file = await _hubFile(serverId, userId, libraryId);
      final encodedChildren = <String, Object>{};
      for (final entry in snapshot.childrenByKey.entries) {
        if (entry.value.isNotEmpty) {
          encodedChildren[entry.key] = _encodeItems(entry.value);
        }
      }
      final payload = jsonEncode({
        'serverId': serverId,
        'userId': userId,
        'libraryId': libraryId,
        'savedAt': DateTime.now().millisecondsSinceEpoch,
        'title': snapshot.title,
        'topFolders': _encodeItems(snapshot.topFolders),
        'childrenByKey': encodedChildren,
      });
      file.writeAsStringSync(payload, flush: true);
    } catch (_) {}
  }

  /// Reads the last-good detail payload for `(serverId, userId, itemId)`.
  Future<AggregatedItem?> readItem({
    required String serverId,
    required String userId,
    required String itemId,
  }) async {
    try {
      final file = await _itemFile(serverId, userId, itemId);
      if (!file.existsSync()) return null;
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is! Map<String, dynamic>) return null;
      if (decoded['serverId'] != serverId ||
          decoded['userId'] != userId ||
          decoded['itemId'] != itemId) {
        return null;
      }
      final itemJson = decoded['item'];
      if (itemJson is! Map) return null;
      return _decodeItem(itemJson.cast<String, dynamic>());
    } catch (_) {
      return null;
    }
  }

  /// Persists a resolved detail [item] for `(serverId, userId, itemId)`.
  Future<void> writeItem({
    required String serverId,
    required String userId,
    required String itemId,
    required AggregatedItem item,
  }) async {
    if (item.id.isEmpty) return;
    try {
      final file = await _itemFile(serverId, userId, itemId);
      final payload = jsonEncode({
        'serverId': serverId,
        'userId': userId,
        'itemId': itemId,
        'savedAt': DateTime.now().millisecondsSinceEpoch,
        'item': {
          'id': item.id,
          'serverId': item.serverId,
          'rawData': item.rawData,
        },
      });
      file.writeAsStringSync(payload, flush: true);
    } catch (_) {}
  }

  static List<Map<String, dynamic>> _encodeItems(List<AggregatedItem> items) =>
      items
          .map((i) => {'id': i.id, 'serverId': i.serverId, 'rawData': i.rawData})
          .toList(growable: false);

  static List<AggregatedItem> _decodeItems(Object? rawList) {
    if (rawList is! List) return const [];
    final out = <AggregatedItem>[];
    for (final entry in rawList) {
      if (entry is! Map) continue;
      final item = _decodeItem(entry.cast<String, dynamic>());
      if (item != null) out.add(item);
    }
    return out;
  }

  static AggregatedItem? _decodeItem(Map<String, dynamic> m) {
    final id = m['id']?.toString();
    final serverId = m['serverId']?.toString() ?? '';
    final rawData = m['rawData'];
    if (id == null || id.isEmpty || rawData is! Map) return null;
    return AggregatedItem(
      id: id,
      serverId: serverId,
      rawData: rawData.cast<String, dynamic>(),
    );
  }
}
