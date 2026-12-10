import 'dart:collection';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// E1 documented performance & caching parameters for Gwyn tvOS.
class GwynPerfConfig {
  /// Bounded concurrent folder fetches in GwynHubScreen (4 parallel requests).
  /// Avoids sequential waterfalls without saturating mobile/TV sockets or server rate limits.
  static const int maxConcurrentFolderFetches = 4;

  /// Decode width for 158px-wide TV portrait posters at 2x scale (316px).
  /// Prevents decoding 2000px+ source posters into RAM while preserving 4K TV crispness.
  static const int posterDecodeWidth = 316;

  /// Flutter ImageCache memory limit (150 MiB) & entry cap (400 decoded posters).
  /// Holds deep-scroll rows in memory with zero pop-in while staying safe on Apple TV RAM.
  static const int imageCacheMaxBytes = 150 * 1024 * 1024;
  static const int imageCacheMaxCount = 400;

  /// Focus-dwell delay before prefetching detail + adjacent posters (220ms).
  /// Ignores rapid D-pad sweeps so fast scrolling stays 60fps; warms detail before Play.
  static const Duration focusDwellPrefetchDelay = Duration(milliseconds: 220);

  /// Client-side disk cache cap (32 MiB in tvOS Caches) & TTL (6h matching server warm).
  static const int hubDiskCacheMaxBytes = 32 * 1024 * 1024;
  static const Duration hubDiskCacheTtl = Duration(hours: 6);

  /// Client-side detail memory cache TTL (30m) & max entries (120).
  static const Duration detailMemoryCacheTtl = Duration(minutes: 30);
  static const int detailMemoryCacheMaxEntries = 120;

  /// L1/L4: Cached-first ranking bonus & moderate-bitrate startup preference (25 Mbps).
  /// Prefers TorBox-cached 1080p/moderate-bitrate streams for <=2s start; 4K/remux when cached.
  static const int cachedStreamRankBonus = 1000;
  static const int startupMaxPreferredBitrateMbps = 25;

  /// L4(b): Initial playback buffer target (4s) for fast start while preserving <=2s seek resume.
  static const int initialPlaybackBufferSeconds = 4;

  static bool _imageCacheApplied = false;

  static void applyImageCacheLimits() {
    if (_imageCacheApplied) return;
    _imageCacheApplied = true;
    final cache = PaintingBinding.instance.imageCache;
    cache.maximumSizeBytes = imageCacheMaxBytes;
    cache.maximumSize = imageCacheMaxCount;
  }
}

class GwynPerfEvent {
  final String event;
  final String surface;
  final int elapsedMs;
  final String detail;
  final DateTime timestamp;

  const GwynPerfEvent({
    required this.event,
    required this.surface,
    required this.elapsedMs,
    this.detail = '',
    required this.timestamp,
  });

  @override
  String toString() =>
      'GWYN_PERF|$event|$surface|ms=$elapsedMs${detail.isEmpty ? '' : '|$detail'}';
}

/// Lightweight ring-buffered performance instrumentation for E0/E2 budgets.
class GwynPerfLog {
  static const int maxEvents = 200;
  static final ListQueue<GwynPerfEvent> _events = ListQueue<GwynPerfEvent>(maxEvents);

  static List<GwynPerfEvent> get events => List.unmodifiable(_events);

  static void clear() => _events.clear();

  static void record(String event, String surface, int elapsedMs, {String detail = ''}) {
    final entry = GwynPerfEvent(
      event: event,
      surface: surface,
      elapsedMs: elapsedMs,
      detail: detail,
      timestamp: DateTime.now(),
    );
    if (_events.length >= maxEvents) {
      _events.removeFirst();
    }
    _events.addLast(entry);
    debugPrint(entry.toString());
  }
}
