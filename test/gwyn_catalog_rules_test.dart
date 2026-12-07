import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/data/models/aggregated_item.dart';
import 'package:moonfin/gwyn/gwyn_catalog_rules.dart';

AggregatedItem _item(
  String id,
  String name, {
  String type = 'Movie',
  String overview = '',
  Map<String, dynamic> raw = const {},
}) {
  return AggregatedItem(
    id: id,
    serverId: 'test',
    rawData: {
      'Name': name,
      'Type': type,
      'Overview': overview,
      ...raw,
    },
  );
}

void main() {
  test('Documentaries sub-topic rows keep >=5 and hide <5', () {
    final items = [
      for (int i = 0; i < 6; i++)
        _item('sk$i', 'Serial Killer Case $i', overview: 'A serial killer investigation'),
      for (int i = 0; i < 3; i++)
        _item('fraud$i', 'Scam Story $i', overview: 'Ponzi fraud scheme'),
    ];
    final rows = buildDocumentariesSubTopicRows('True Crime', items);
    expect(rows.map((r) => r.title), ['Serial Killers']);
    expect(rows.first.items.length, 6);
  });

  test('Channel detail orders ROW 1 Top 10 Movies and ROW 2 Top 10 Series', () {
    final items = [
      for (int i = 0; i < 12; i++) _item('m$i', 'Movie $i', type: 'Movie'),
      for (int i = 0; i < 12; i++) _item('s$i', 'Series $i', type: 'Series'),
    ];
    final rows = buildChannelTop10Rows(items);
    expect(rows.length, 2);
    expect(rows[0].title, 'Top 10 Movies');
    expect(rows[0].items.length, 10);
    expect(rows[1].title, 'Top 10 Series');
    expect(rows[1].items.length, 10);
  });

  test('Browse minItems hides folders with ChildCount < 5', () {
    final items = [
      _item('f1', 'Cosmic Horror', type: 'Folder', raw: {'ChildCount': 4}),
      _item('f2', 'Folk Horror', type: 'Folder', raw: {'ChildCount': 7}),
      _item('m1', 'Baraka', type: 'Movie'),
    ];
    final kept = filterBrowseMinItems(items);
    expect(kept.map((e) => e.name), ['Folk Horror', 'Baraka']);
  });

  test('Anime badge labels separate ANIME·MOVIE and ANIME·SERIES', () {
    expect(gwynTypeBadgeLabel(_item('1', 'Akira', type: 'Movie'), inAnimeHub: true), 'ANIME·MOVIE');
    expect(gwynTypeBadgeLabel(_item('2', 'Frieren', type: 'Series'), inAnimeHub: true), 'ANIME·SERIES');
  });
}
