import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:get_it/get_it.dart';
import 'package:server_core/server_core.dart';

import '../../preference/user_preferences.dart';
import '../models/aggregated_library.dart';

/// The user's own views. Anything hidden from My Media is left out unless
/// [includeHidden] is set, which callers that apply their own exclude
/// filtering pass so the list isn't filtered twice.
Future<List<AggregatedLibrary>> loadUserViews(
  MediaServerClient client, {
  bool includeHidden = false,
}) async => _parseUserViews(
  await client.userViewsApi.getUserViews(includeHidden: includeHidden),
);

List<AggregatedLibrary> _parseUserViews(Map<String, dynamic> response) {
  final items = response['Items'] as List? ?? [];

  return items.whereType<Map>().map((item) {
    final data = item.cast<String, dynamic>();
    return AggregatedLibrary(
      id: data['Id']?.toString() ?? '',
      name: data['Name']?.toString() ?? '',
      collectionType: data['CollectionType'] as String? ?? '',
      serverId: data['ServerId']?.toString() ?? '',
      primaryImageAspectRatio: (data['PrimaryImageAspectRatio'] as num?)
          ?.toDouble(),
      imageTags: data['ImageTags'] != null
          ? Map<String, dynamic>.from(data['ImageTags'] as Map)
          : null,
      backdropImageTags: (data['BackdropImageTags'] as List?)
          ?.map((e) => e.toString())
          .toList(),
    );
  }).toList();
}

/// The My Media exclude list, or null when it can't be read.
Future<Set<String>?> _excludesFrom(Future<UserConfiguration> config) async {
  try {
    return (await config).myMediaExcludes.toSet();
  } catch (_) {
    return null;
  }
}

/// The views response with anything hidden from My Media removed. The server
/// filters by the exclude list itself, so ask for the full list and apply it
/// here instead. If the list can't be read, let the server filter so hidden
/// libraries don't leak through.
Future<Map<String, dynamic>> loadVisibleUserViews(
  MediaServerClient client,
) async {
  final (response, excludes) = await (
    client.userViewsApi.getUserViews(includeHidden: true),
    _excludesFrom(client.usersApi.getUserConfiguration()),
  ).wait;

  if (excludes == null) return client.userViewsApi.getUserViews();
  return _filterExcludedViews(response, excludes);
}

Map<String, dynamic> _filterExcludedViews(
  Map<String, dynamic> response,
  Set<String> excludes,
) {
  if (excludes.isEmpty) return response;
  final items = (response['Items'] as List? ?? [])
      .where(
        (item) => !excludes.contains(
          (item as Map<String, dynamic>)['Id']?.toString() ?? '',
        ),
      )
      .toList();
  return {...response, 'Items': items};
}

class UserViewsRepository extends ChangeNotifier {
  final MediaServerClient _client;
  UserConfiguration? _cachedConfig;

  // Concurrent callers share one in-flight request, so home mounting with
  // several rows and the nav chrome all asking at once costs one round trip
  // instead of a socket each.
  Future<List<AggregatedLibrary>>? _inFlightViews;
  Future<Map<String, dynamic>>? _inFlightHiddenResponse;
  Future<UserConfiguration>? _inFlightConfig;

  UserViewsRepository(this._client);

  String get _viewsCacheKey => 'gwyn_user_views_cache_${_client.userId ?? 'anon'}';
  String get _visibleCacheKey => 'gwyn_user_views_visible_${_client.userId ?? 'anon'}';

  Future<File?> _cacheFile(String key) async {
    try {
      final dir = await getApplicationSupportDirectory();
      final safe = key.replaceAll(RegExp(r'[^a-zA-Z0-9_.-]'), '_');
      return File('${dir.path}/$safe.json');
    } catch (_) {
      return null;
    }
  }

  Future<void> _persistViewsResponse(Map<String, dynamic> response, {String? key}) async {
    final items = response['Items'];
    if (items is! List || items.isEmpty) return;
    final k = key ?? _viewsCacheKey;
    final encoded = jsonEncode(response);
    try {
      final file = await _cacheFile(k);
      if (file != null) await file.writeAsString(encoded, flush: true);
    } catch (_) {}
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(k, encoded);
    } catch (_) {}
  }

  Future<Map<String, dynamic>?> _readPersistedViewsResponse({String? key}) async {
    final k = key ?? _viewsCacheKey;
    try {
      final file = await _cacheFile(k);
      if (file != null && await file.exists()) {
        final raw = await file.readAsString();
        if (raw.isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is Map<String, dynamic>) return decoded;
          if (decoded is Map) return decoded.cast<String, dynamic>();
        }
      }
    } catch (_) {}
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(k);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return decoded.cast<String, dynamic>();
    } catch (_) {}
    return null;
  }

  Future<List<AggregatedLibrary>> getAllViews() =>
      _inFlightViews ??= _loadAllViewsWithFallback()
          .whenComplete(() => _inFlightViews = null);

  Future<List<AggregatedLibrary>> _loadAllViewsWithFallback() async {
    try {
      final res = await _client.userViewsApi.getUserViews(includeHidden: false);
      final parsed = _parseUserViews(res);
      if (parsed.isEmpty) {
        final cached = _hiddenResponseCache ?? await _readPersistedViewsResponse(key: _visibleCacheKey) ?? await _readPersistedViewsResponse();
        if (cached != null) return _parseUserViews(cached);
      }
      unawaited(_persistViewsResponse(res));
      return parsed;
    } catch (_) {
      final cached = _hiddenResponseCache ?? await _readPersistedViewsResponse();
      if (cached != null) return _parseUserViews(cached);
      rethrow;
    }
  }

  // Kept for the session, since every screen's nav chrome asks for the views
  // when it mounts. [invalidateViews] and a configuration change drop it.
  Map<String, dynamic>? _hiddenResponseCache;

  Future<Map<String, dynamic>> _hiddenResponse() {
    final cached = _hiddenResponseCache;
    if (cached != null) return Future.value(cached);
    return _inFlightHiddenResponse ??= _client.userViewsApi
        .getUserViews(includeHidden: true)
        .then((response) {
          _hiddenResponseCache = response;
          unawaited(_persistViewsResponse(response));
          return response;
        })
        .catchError((Object e) async {
          final persisted = await _readPersistedViewsResponse();
          if (persisted != null) {
            _hiddenResponseCache = persisted;
            return persisted;
          }
          throw e;
        })
        .whenComplete(() => _inFlightHiddenResponse = null);
  }

  /// Has the next read ask the server again, and tells the nav chrome to
  /// reload its libraries.
  void invalidateViews() {
    _hiddenResponseCache = null;
    notifyListeners();
  }

  Future<List<AggregatedLibrary>> getAllViewsIncludingHidden() async =>
      _parseUserViews(await _hiddenResponse());

  /// The raw views response with anything hidden from My Media removed, for
  /// callers that build rows straight from the server shape.
  Future<Map<String, dynamic>> getVisibleViewsResponse() async {
    final (response, excludes) = await (
      _hiddenResponse(),
      _excludesFrom(cachedUserConfiguration()),
    ).wait;
    if (excludes == null) return _client.userViewsApi.getUserViews();
    return _filterExcludedViews(response, excludes);
  }

  Future<List<AggregatedLibrary>?> getCachedUserViews() async {
    final persistedVisible = await _readPersistedViewsResponse(key: _visibleCacheKey);
    if (persistedVisible != null) return _parseUserViews(persistedVisible);
    final persistedHidden = await _readPersistedViewsResponse(key: _viewsCacheKey);
    if (persistedHidden != null) return _parseUserViews(persistedHidden);
    return null;
  }

  Future<List<AggregatedLibrary>> getUserViews() async {
    try {
      final excludes = await _excludesFrom(cachedUserConfiguration());
      if (excludes == null) return getAllViews();
      final rawHidden = await _hiddenResponse();
      final filtered = excludes.isEmpty ? rawHidden : _filterExcludedViews(rawHidden, excludes);
      final parsed = _parseUserViews(filtered);
      if (parsed.isEmpty) {
        final fallback = await getCachedUserViews();
        if (fallback != null && fallback.isNotEmpty) return fallback;
      }
      await _persistViewsResponse(filtered, key: _visibleCacheKey);
      return parsed;
    } catch (_) {
      final persistedVisible = await _readPersistedViewsResponse(key: _visibleCacheKey);
      if (persistedVisible != null) return _parseUserViews(persistedVisible);
      final persistedHidden = await _readPersistedViewsResponse(key: _viewsCacheKey);
      if (persistedHidden != null) return _parseUserViews(persistedHidden);
      rethrow;
    }
  }

  /// The configuration as last read, fetching it once when nothing is cached.
  Future<UserConfiguration> cachedUserConfiguration() => _cachedConfig != null
      ? Future.value(_cachedConfig)
      : getUserConfiguration();

  /// What the user hid from My Media, read from the cached configuration so a
  /// caller can ask on every row without a round trip each time. Empty when
  /// nothing is hidden or the list cant be read.
  Future<Set<String>> getMyMediaExcludes() async =>
      await _excludesFrom(cachedUserConfiguration()) ?? const {};

  Future<UserConfiguration> getUserConfiguration() {
    final initiatingProfileScope =
        GetIt.instance.isRegistered<UserPreferences>()
            ? GetIt.instance<UserPreferences>().activeProfileScopeSuffix()
            : null;
    return _inFlightConfig ??= _client.usersApi
        .getUserConfiguration()
        .then((config) {
          _cachedConfig = config;
          if (GetIt.instance.isRegistered<UserPreferences>()) {
            final prefs = GetIt.instance<UserPreferences>();
            if (!prefs.containsPreference(
                  UserPreferences.hideWatchedInRecentRows,
                  scopedOnly: true,
                ) &&
                config.hidePlayedInLatest) {
              prefs.seedHideWatchedFromServer(
                config,
                expectedProfileScope: initiatingProfileScope,
              );
            }
          }
          return config;
        })
        .whenComplete(() => _inFlightConfig = null);
  }

  Future<void> updateUserConfiguration(UserConfiguration config) async {
    await _client.usersApi.updateUserConfiguration(config);
    _cachedConfig = config;
    // The server orders the views by this configuration.
    invalidateViews();
  }

  void invalidateConfigCache() => _cachedConfig = null;
}
