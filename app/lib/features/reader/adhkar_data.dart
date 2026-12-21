import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Adhkar ship inside the app, from openly licensed datasets used exactly as
/// downloaded (see assets/adhkar/SOURCE.md). `categories.json` lists the
/// categories; one with no dataset shows "Content pending review".
const adhkarIndexAsset = 'assets/adhkar/categories.json';
const adhkarFolder = 'assets/adhkar/';

/// Reads a bundled text file. (AssetBundle.loadString hands big files to
/// another isolate, which widget tests never finish.)
Future<String> _text(AssetBundle bundle, String key) async =>
    utf8.decode((await bundle.load(key)).buffer.asUint8List());

class Dhikr {
  const Dhikr({
    required this.order,
    required this.arabic,
    required this.transliteration,
    required this.translation,
    required this.count,
    required this.countLabel,
    required this.source,
    required this.virtue,
    required this.type,
  });

  final int order;
  final String arabic;
  final String transliteration;
  final String translation;

  /// How many times to say it (at least 1).
  final int count;
  final String countLabel;

  /// The hadith (or ayah) it comes from.
  final String source;
  final String virtue;

  /// 0 morning and evening, 1 morning only, 2 evening only.
  final int type;

  factory Dhikr.fromJson(Map<String, dynamic> j) => Dhikr(
        order: (j['order'] as num?)?.toInt() ?? 0,
        arabic: j['content'] as String? ?? '',
        transliteration: j['transliteration'] as String? ?? '',
        translation: j['translation'] as String? ?? '',
        count: ((j['count'] as num?)?.toInt() ?? 1).clamp(1, 1000),
        countLabel: j['count_description'] as String? ?? '',
        source: j['source'] as String? ?? '',
        virtue: j['fadl'] as String? ?? '',
        type: (j['type'] as num?)?.toInt() ?? 0,
      );
}

class AdhkarCategory {
  const AdhkarCategory({required this.id, required this.title, required this.subtitle, required this.items});
  final String id;
  final String title;
  final String subtitle;
  final List<Dhikr> items;

  /// No reviewed, licensed dataset yet.
  bool get pending => items.isEmpty;
}

class Adhkar {
  const Adhkar(this.categories);
  final List<AdhkarCategory> categories;

  AdhkarCategory byId(String id) => categories.firstWhere((c) => c.id == id);

  static Future<Adhkar> load(AssetBundle bundle) async {
    final index = jsonDecode(await _text(bundle, adhkarIndexAsset)) as Map<String, dynamic>;
    final datasets = <String, List<Dhikr>>{};
    final out = <AdhkarCategory>[];
    for (final c in (index['categories'] as List).cast<Map<String, dynamic>>()) {
      final file = c['dataset'] as String?;
      final types = {for (final t in (c['types'] as List? ?? const [])) (t as num).toInt()};
      var items = const <Dhikr>[];
      if (file != null) {
        final all = datasets[file] ??= [
          for (final d in (jsonDecode(await _text(bundle, '$adhkarFolder$file')) as List).cast<Map<String, dynamic>>())
            Dhikr.fromJson(d),
        ];
        items = [for (final d in all) if (types.isEmpty || types.contains(d.type)) d];
      }
      out.add(AdhkarCategory(
        id: c['id'] as String,
        title: c['title'] as String,
        subtitle: c['subtitle'] as String? ?? '',
        items: items,
      ));
    }
    return Adhkar(out);
  }
}

final adhkarProvider = FutureProvider<Adhkar>((ref) => Adhkar.load(rootBundle));
