import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:path_provider/path_provider.dart';

import '../../gwyn/gwyn_catalog_rules.dart';
import '../../util/platform_detection.dart';
import '../models/aggregated_item.dart';
import '../models/home_row.dart';

/// Persists home rows per cache key (server + userId + section config) so a
/// cold start can paint last-good content immediately and offline/profile
/// switches never overwrite another profile's cached home rows.
class HomeRowCacheStore {
  final Future<Directory> Function()? _directoryProvider;

  HomeRowCacheStore({
    Future<Directory> Function()? directoryProvider,
  }) : _directoryProvider = directoryProvider;

  /// Rows whose items are only true for the minutes they describe.
  static bool isTimeBound(HomeRowType rowType) =>
      rowType == HomeRowType.liveTvOnNow;

  Future<File> _fileForKey(String cacheKey) async {
    final override = _directoryProvider;
    final dir = override != null
        ? await override()
        : (PlatformDetection.isAppleTV
              ? await getApplicationCacheDirectory()
              : await getApplicationSupportDirectory());
    final hash = gwynStableHashHex(cacheKey);
    return File('${dir.path}/home_rows_cache_$hash.json');
  }

  /// Returns the cached rows for [cacheKey], or null on any miss (no file,
  /// signature mismatch, corrupt, or empty). Never expires by age (R4).
  Future<List<HomeRow>?> read(String cacheKey) async {
    try {
      final file = await _fileForKey(cacheKey);
      if (!file.existsSync()) return null;
      final raw = await file.readAsString();
      final decoded = await Isolate.run(() => jsonDecode(raw));
      if (decoded is! Map<String, dynamic>) return null;
      if (decoded['key'] != cacheKey) return null;
      final rawRows = decoded['rows'];
      if (rawRows is! List) return null;
      final rows = <HomeRow>[];
      for (final raw in rawRows) {
        if (raw is! Map) continue;
        final row = _rowFromJson(raw.cast<String, dynamic>());
        if (row != null && !isTimeBound(row.rowType)) rows.add(row);
      }
      return rows.isEmpty ? null : rows;
    } catch (_) {
      return null;
    }
  }

  Future<void> _lastWrite = Future.value();

  /// Persists the populated, non-placeholder rows under [cacheKey].
  /// R4: an empty list never clears an existing last-good cache.
  Future<void> write(String cacheKey, List<HomeRow> rows) {
    final freshById = <String, HomeRow>{
      for (final r in rows)
        if (!r.isLoading && r.items.isNotEmpty && !isTimeBound(r.rowType)) r.id: r,
    };
    if (freshById.isEmpty) {
      return Future.value();
    }
    return _lastWrite = _lastWrite.then((_) async {
      final existing = await read(cacheKey);
      final merged = <HomeRow>[];
      final seenIds = <String>{};
      if (existing != null) {
        for (final prevRow in existing) {
          if (prevRow.items.isEmpty) continue;
          seenIds.add(prevRow.id);
          final freshRow = freshById[prevRow.id];
          if (freshRow == null ||
              !gwynPassesRowCountGuard(
                lastGoodCount: prevRow.items.length,
                freshCount: freshRow.items.length,
              )) {
            merged.add(prevRow);
          } else {
            merged.add(freshRow);
          }
        }
      }
      for (final freshRow in rows) {
        if (!freshRow.isLoading &&
            freshRow.items.isNotEmpty &&
            !isTimeBound(freshRow.rowType) &&
            seenIds.add(freshRow.id)) {
          merged.add(freshRow);
        }
      }
      if (merged.isEmpty) return;
      final envelope = {
        'key': cacheKey,
        'savedAt': DateTime.now().millisecondsSinceEpoch,
        'rows': merged.map(_rowToJson).toList(growable: false),
      };
      await _writeEnvelope(cacheKey, envelope);
    });
  }

  Future<void> _writeEnvelope(
    String cacheKey,
    Map<String, Object> envelope,
  ) async {
    try {
      final payload = await Isolate.run(() => jsonEncode(envelope));
      final file = await _fileForKey(cacheKey);
      await file.writeAsString(payload, flush: true);
    } catch (_) {}
  }

  Map<String, dynamic> _rowToJson(HomeRow row) => {
    'id': row.id,
    'title': row.title,
    'rowType': row.rowType.name,
    'totalCount': row.totalCount,
    'items': row.items
        .map((i) => {'id': i.id, 'serverId': i.serverId, 'rawData': i.rawData})
        .toList(growable: false),
  };

  HomeRow? _rowFromJson(Map<String, dynamic> json) {
    final id = json['id']?.toString();
    final title = json['title'] as String?;
    final rowTypeName = json['rowType'] as String?;
    if (id == null || title == null || rowTypeName == null) return null;

    HomeRowType? rowType;
    for (final t in HomeRowType.values) {
      if (t.name == rowTypeName) {
        rowType = t;
        break;
      }
    }
    if (rowType == null) return null;

    final items = <AggregatedItem>[];
    final rawItems = json['items'];
    if (rawItems is List) {
      for (final raw in rawItems) {
        if (raw is! Map) continue;
        final m = raw.cast<String, dynamic>();
        final itemId = m['id']?.toString();
        final serverId = m['serverId']?.toString();
        final rawData = m['rawData'];
        if (itemId == null || serverId == null || rawData is! Map) continue;
        items.add(
          AggregatedItem(
            id: itemId,
            serverId: serverId,
            rawData: rawData.cast<String, dynamic>(),
          ),
        );
      }
    }

    return HomeRow(
      id: id,
      title: title,
      items: items,
      rowType: rowType,
      totalCount: (json['totalCount'] as num?)?.toInt() ?? items.length,
      isLoading: false,
    );
  }
}
