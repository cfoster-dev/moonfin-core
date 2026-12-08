import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';
import 'package:moonfin/data/repositories/user_views_repository.dart';
import 'package:moonfin/gwyn/gwyn_settings_screen.dart';
import 'package:moonfin/main.dart' as app;
import 'package:moonfin/ui/navigation/destinations.dart';
import 'package:moonfin/ui/widgets/settings/settings_panel.dart';
import 'package:server_core/server_core.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Gwyn Final Pack Tour (Chris + Katie) on 3.1.1+30000174', (tester) async {


    final origOnError = FlutterError.onError;
    final origPlatError = PlatformDispatcher.instance.onError;
    try {
    const udid = '585F1099-388E-4068-97AF-E03CA6025D7D';
    await Directory('/tmp/gwyn_shots').create(recursive: true);

    Future<void> snap(String name) async {
      debugPrint('SNAP_NOW:$name');
      await tester.pump(const Duration(seconds: 2));
    }

    Future<void> settle([int sec = 2]) async {
      for (int i = 0; i < sec * 4; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
    }

    Future<bool> tapAny(List<String> labels) async {
      for (final label in labels) {
        final f = find.text(label);
        if (f.evaluate().isNotEmpty) {
          await tester.tap(f.first, warnIfMissed: false);
          await settle(2);
          return true;
        }
      }
      return false;
    }

    String? findSixDigitCode() {
      for (final w in tester.allWidgets) {
        if (w is Text && w.data != null) {
          final m = RegExp(r'\b(\d{3}\s*\d{3}|\d{6})\b').firstMatch(w.data!);
          if (m != null) return m.group(1);
        }
      }
      return null;
    }

    // Boot app
    app.main();
    await settle(6);

    // Wait for either Katie or Chris Home (or login)
    bool initialReady = false;
    bool initialIsKatie = false;
    for (int i = 0; i < 60; i++) {
      await tester.pump(const Duration(seconds: 1));
      if (find.text('Skip setup').evaluate().isNotEmpty) {
        await tester.tap(find.text('Skip setup').first, warnIfMissed: false);
        await settle(2);
      }
      if (GetIt.instance.isRegistered<UserViewsRepository>() &&
          GetIt.instance.isRegistered<MediaServerClient>() &&
          find.text('Home').evaluate().isNotEmpty &&
          find.text('Trending Movies').evaluate().isNotEmpty) {
        initialReady = true;
        initialIsKatie = find.text('Britannia').evaluate().isNotEmpty;
        debugPrint('SESSION_PERSISTED:isKatie=$initialIsKatie');
        break;
      }
      if (find.text("Who's watching?").evaluate().isNotEmpty) {
        break;
      }
    }

    Future<void> signInProfile({required bool wantKatie, required String tag}) async {
      final ctxLogin = tester.element(find.byType(Navigator).first);
      GoRouter.of(ctxLogin).go(Destinations.login);
      await settle(3);
      bool qcPrinted = false;
      bool ready = false;
      final avatarChar = wantKatie ? 'K' : 'C';
      for (int i = 0; i < 240; i++) {
        await tester.pump(const Duration(seconds: 2));
        if (i % 15 == 14) {
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        }
        if (find.text('Skip setup').evaluate().isNotEmpty) {
          await tester.tap(find.text('Skip setup').first, warnIfMissed: false);
          await settle(2);
        }
        if (find.text('Saved Servers').evaluate().isNotEmpty &&
            find.text('AIOMetadata').evaluate().isNotEmpty &&
            find.text("Who's watching?").evaluate().isEmpty) {
          await tester.tap(find.text('AIOMetadata').first, warnIfMissed: false);
          await settle(2);
        }
        if (find.text("Who's watching?").evaluate().isNotEmpty &&
            find.text(avatarChar).evaluate().isNotEmpty &&
            !qcPrinted) {
          if (wantKatie) {
            await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
            await settle(1);
          }
          await tester.sendKeyEvent(LogicalKeyboardKey.select);
          await settle(1);
          if (find.text("Who's watching?").evaluate().isNotEmpty) {
            await tester.tap(find.text(avatarChar).first, warnIfMissed: false);
          }
          await settle(2);
        }
        if (find.textContaining('Continue').evaluate().isNotEmpty &&
            find.text('Home').evaluate().isEmpty) {
          await tester.tap(find.textContaining('Continue').first, warnIfMissed: false);
          await settle(2);
        }
        if (find.text('Use Quick Connect').evaluate().isNotEmpty) {
          await tester.tap(find.text('Use Quick Connect').first, warnIfMissed: false);
          await settle(2);
        } else if (find.text('Quick Connect').evaluate().isNotEmpty && !qcPrinted) {
          await tester.tap(find.text('Quick Connect').first, warnIfMissed: false);
          await settle(2);
        }
        if (!qcPrinted) {
          final code = findSixDigitCode();
          if (code != null) {
            debugPrint('QC_${tag}_CODE:$code');
            qcPrinted = true;
          }
        }
        if (GetIt.instance.isRegistered<UserViewsRepository>() &&
            GetIt.instance.isRegistered<MediaServerClient>() &&
            find.text('Home').evaluate().isNotEmpty &&
            find.text('Trending Movies').evaluate().isNotEmpty) {
          final hasBrit = find.text('Britannia').evaluate().isNotEmpty;
          if (hasBrit == wantKatie) {
            ready = true;
            debugPrint('${tag}_HOME_READY');
            break;
          }
        }
      }
      if (!ready) {
        await snap('debug_${tag.toLowerCase()}_timeout');
        throw StateError('$tag Home did not reach ready state');
      }
    }

    Future<void> runProfileTour(String prefix, {required bool isKatie}) async {
      final viewsRepo = GetIt.instance<UserViewsRepository>();
      final views = await viewsRepo.getAllViewsIncludingHidden();
      for (final v in views) {
        debugPrint('${prefix.toUpperCase()}_VIEW:${v.id}|${v.name}|${v.collectionType}');
      }

      await settle(4);
      await snap('${prefix}_home');
      await snap('${prefix}_topbar');
      final scrollers = find.byType(Scrollable);
      if (scrollers.evaluate().isNotEmpty) {
        await tester.drag(scrollers.first, const Offset(0, -480), warnIfMissed: false);
        await settle(2);
        await snap('${prefix}_home_rows');
        if (isKatie) {
          await tester.drag(scrollers.first, const Offset(0, -720), warnIfMissed: false);
          await settle(2);
          await snap('${prefix}_home_rows_2');
        }
      }

      void goLib(String roleMatch) {
        final ctx = tester.element(find.byType(Navigator).first);
        final q = roleMatch.toLowerCase();
        var hit = views.where((v) => v.name.toLowerCase() == q).toList();
        if (hit.isEmpty) {
          hit = views.where((v) => v.name.toLowerCase().contains(q)).toList();
        }
        if (hit.isNotEmpty) {
          final idsParam = hit.map((v) => Uri.encodeComponent(v.id)).join(',');
          final first = hit.first;
          final route =
              '${Destinations.libraryBrowse.replaceAll(':libraryId', first.id)}?name=${Uri.encodeComponent(roleMatch)}&ids=$idsParam';
          GoRouter.of(ctx).go(route);
        }
      }

      // Channels + Netflix Detail + B7 full Top 10 log
      goLib('Channels');
      await settle(4);
      await snap('${prefix}_channels');
      for (final ch in ['Netflix', 'Apple TV+', 'HBO Max', 'Prime Video']) {
        if (await tapAny([ch])) {
          await settle(3);
          await snap('${prefix}_channel_detail');
          break;
        }
      }

      if (!isKatie) {
        try {
          final client = GetIt.instance<MediaServerClient>();
          final chViews = views.where((v) => v.name.toLowerCase().contains('channel')).toList();
          for (final cv in chViews) {
            final folders = await client.itemsApi.getItems(parentId: cv.id, limit: 30);
            final nf = ((folders['Items'] as List?) ?? const [])
                .whereType<Map>()
                .where((m) => (m['Name'] ?? '').toString().toLowerCase() == 'netflix')
                .toList();
            if (nf.isNotEmpty) {
              final nid = nf.first['Id'].toString();
              final mRes = await client.itemsApi.getItems(
                parentId: nid,
                includeItemTypes: ['Movie'],
                sortBy: 'CommunityRating,PremiereDate',
                sortOrder: 'Descending',
                limit: 10,
              );
              final sRes = await client.itemsApi.getItems(
                parentId: nid,
                includeItemTypes: ['Series'],
                sortBy: 'CommunityRating,PremiereDate',
                sortOrder: 'Descending',
                limit: 10,
              );
              final ms = ((mRes['Items'] as List?) ?? const []).whereType<Map>().map((i) => '${i['Name']}(${i['CommunityRating']})').toList();
              final ss = ((sRes['Items'] as List?) ?? const []).whereType<Map>().map((i) => '${i['Name']}(${i['CommunityRating']})').toList();
              debugPrint('B7_NETFLIX_${cv.name}:movies(${ms.length})=${ms.join("; ")}|series(${ss.length})=${ss.join("; ")}');
            }
          }
        } catch (e) {
          debugPrint('B7_ERR:$e');
        }
      }

      // Movies + one genre interior
      goLib('Movies');
      await settle(4);
      await snap('${prefix}_movies');
      if (!isKatie && await tapAny(['Genres'])) {
        await settle(3);
        if (await tapAny(['Action', 'Drama', 'Comedy', 'Sci-Fi'])) {
          await settle(3);
          await snap('${prefix}_movies_genre');
        }
      }

      // Series
      if (!isKatie) {
        goLib('Series');
        await settle(4);
        await snap('${prefix}_series');
      }

      // Anime + one genre interior
      goLib('Anime');
      await settle(5);
      await snap('${prefix}_anime');
      if (!isKatie && await tapAny(['Action & Adventure', 'Science Fiction'])) {
        await settle(3);
        await snap('${prefix}_anime_genre');
      }

      // Katie-specific hubs
      if (isKatie) {
        goLib('Documentaries');
        await settle(4);
        await snap('katie_documentaries');
        for (final topic in ['True Crime', 'Paranormal', 'Ancient Civilizations', 'Hidden History', 'UFOs & Aliens']) {
          if (await tapAny([topic])) {
            await settle(4);
            await snap('katie_doc_topic');
            break;
          }
        }

        goLib('Awen');
        await settle(4);
        await snap('katie_awen');

        goLib('Britannia');
        await settle(5);
        await snap('katie_britannia');
        if (await tapAny(['By Service'])) {
          await settle(4);
          await snap('katie_britannia_service');
          for (final svc in ['BBC iPlayer', 'ITVX', 'Channel 4', 'BritBox']) {
            if (await tapAny([svc])) {
              await settle(3);
              await snap('katie_britannia_service_detail');
              break;
            }
          }
        }
      }

      // Collections + one collection interior (A6 type-block order)
      goLib('Collections');
      await settle(4);
      await snap('${prefix}_collections');
      for (final colName in ['Trending Movies', 'Top Rated Movies', '80s Classics', 'Action']) {
        if (await tapAny([colName])) {
          await settle(4);
          await snap('${prefix}_collection_detail');
          break;
        }
      }

      // Search Baraka + Back-restore + Baraka Detail + Playback paused + Series Detail (Chris)
      if (!isKatie) {
        final ctxS = tester.element(find.byType(Navigator).first);
        GoRouter.of(ctxS).go('${Destinations.search}?query=Baraka');
        await settle(5);
        
        await settle(2);
        await snap('chris_search_baraka');
        await snap('chris_back_before');

        try {
          final client = GetIt.instance<MediaServerClient>();
          final bRes = await client.itemsApi.getItems(searchTerm: 'Baraka', includeItemTypes: ['Movie'], limit: 5);
          final bItems = ((bRes['Items'] as List?) ?? const []).whereType<Map>().toList();
          if (bItems.isNotEmpty) {
            final bid = bItems.first['Id'].toString();
            final full = await client.itemsApi.getItem(bid);
            final sources = (full['MediaSources'] as List?) ?? const [];
            final streams = sources.isNotEmpty && sources.first is Map
                ? ((sources.first['MediaStreams'] as List?) ?? const [])
                : const [];
            final enSubs = streams.where((s) =>
                s is Map &&
                (s['Type']?.toString().toLowerCase() == 'subtitle') &&
                (s['Language']?.toString().toLowerCase().startsWith('en') ?? false)).length;
            debugPrint('NEW_CFG_BARAKA:id=$bid|sources=${sources.length}|streams=${streams.length}|en_subs=$enSubs|rating=${full['CommunityRating']}|overview=${(full['Overview'] ?? '').toString().replaceAll('\n', ' ')}');

            final ctxDet = tester.element(find.byType(Navigator).first);
            GoRouter.of(ctxDet).push(Destinations.itemDetail.replaceAll(':itemId', bid));
            await settle(5);
            await snap('chris_detail_baraka');

            // Back-restore check
            final ctxPop = tester.element(find.byType(Navigator).first);
            Navigator.of(ctxPop).maybePop();
            await settle(3);
            await snap('chris_back_after');

            // Re-open Baraka Detail and test Play -> pause frame
            GoRouter.of(tester.element(find.byType(Navigator).first)).push(Destinations.itemDetail.replaceAll(':itemId', bid));
            await settle(4);
            final resumeFinder = find.textContaining('Resume');
            final playFinder = find.text('Play');
            if (resumeFinder.evaluate().isNotEmpty) {
              await tester.tap(resumeFinder.first, warnIfMissed: false);
              await settle(6);
              await tester.sendKeyEvent(LogicalKeyboardKey.space);
              await settle(2);
              await snap('chris_playback_baraka');
              Navigator.of(tester.element(find.byType(Navigator).first)).maybePop();
              await settle(3);
            } else if (playFinder.evaluate().isNotEmpty) {
              await tester.tap(playFinder.first, warnIfMissed: false);
              await settle(6);
              await tester.sendKeyEvent(LogicalKeyboardKey.space);
              await settle(2);
              await snap('chris_playback_baraka');
              Navigator.of(tester.element(find.byType(Navigator).first)).maybePop();
              await settle(3);
            }
          }

          // Series Detail (Breaking Bad)
          final sRes = await client.itemsApi.getItems(searchTerm: 'Breaking Bad', includeItemTypes: ['Series'], limit: 3);
          final sItems = ((sRes['Items'] as List?) ?? const []).whereType<Map>().toList();
          if (sItems.isNotEmpty) {
            final sid = sItems.first['Id'].toString();
            GoRouter.of(tester.element(find.byType(Navigator).first)).push(Destinations.itemDetail.replaceAll(':itemId', sid));
            await settle(5);
            await snap('chris_detail_series');
          }
        } catch (e) {
          debugPrint('DETAIL_CAPTURE_ERR:$e');
        }
      }

      // Gwyn Settings (every top-level section on Chris; main on Katie)
      final ctxSet = tester.element(find.byType(Navigator).first);
      SettingsPanel.open(ctxSet, const GwynSettingsScreen());
      await settle(3);
      await snap('${prefix}_settings_playback');
      for (final tab in ['Home Rows', 'Appearance', 'Server', 'About']) {
        final f = find.text(tab);
        if (f.evaluate().isNotEmpty) {
          await tester.tap(f.first, warnIfMissed: false);
          await settle(2);
          await snap('${prefix}_settings_${tab.toLowerCase().replaceAll(" ", "_")}');
        }
      }
      Navigator.of(tester.element(find.byType(Navigator).first)).maybePop();
      await settle(2);
    }

    if (initialReady && initialIsKatie) {
      if (!File('/tmp/gwyn_shots/katie_settings_playback.png').existsSync()) {
        await runProfileTour('katie', isKatie: true);
        debugPrint('KATIE_TOUR_COMPLETE');
      }
      await signInProfile(wantKatie: false, tag: 'CHRIS');
      await runProfileTour('chris', isKatie: false);
      debugPrint('CHRIS_TOUR_COMPLETE');
    } else if (initialReady && !initialIsKatie) {
      await runProfileTour('chris', isKatie: false);
      debugPrint('CHRIS_TOUR_COMPLETE');
      await signInProfile(wantKatie: true, tag: 'KATIE');
      await runProfileTour('katie', isKatie: true);
      debugPrint('KATIE_TOUR_COMPLETE');
    } else {
      await signInProfile(wantKatie: false, tag: 'CHRIS');
      await runProfileTour('chris', isKatie: false);
      debugPrint('CHRIS_TOUR_COMPLETE');
      await signInProfile(wantKatie: true, tag: 'KATIE');
      await runProfileTour('katie', isKatie: true);
      debugPrint('KATIE_TOUR_COMPLETE');
    }


    debugPrint('FULL_SINGLE_SESSION_TOUR_COMPLETE');
    } finally {
      FlutterError.onError = origOnError;
      PlatformDispatcher.instance.onError = origPlatError;
    }
  });
}
