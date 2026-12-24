import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../core/clock.dart';
import 'zakat.dart';

/// Today's gold and silver prices from a free public source, to prefill the
/// Zakat calculator. The person can always change them.
///
/// Source: the "Free Currency Exchange Rates API" by fawazahmed0
/// (github.com/fawazahmed0/exchange-api), CC0 1.0 (public domain), no key and
/// no rate limit. It is updated daily and gives the price of one troy ounce of
/// gold (XAU) and silver (XAG) in each currency. Two mirrors, as its README
/// asks: jsDelivr first, then Cloudflare Pages.
const metalPriceSourceName = 'currency-api (CC0)';
const metalPriceSourceUrl = 'https://github.com/fawazahmed0/exchange-api';

/// Where the person can check today's price by hand (the LBMA publishes the
/// benchmark gold and silver prices).
const metalPriceCheckUrl = 'https://www.lbma.org.uk/prices-and-data/precious-metal-prices';

const _mirrors = [
  'https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@latest/v1/currencies',
  'https://latest.currency-api.pages.dev/v1/currencies',
];

class LiveMetalPrices {
  const LiveMetalPrices({required this.prices, required this.date, required this.fetchedAt});

  /// Per gram of pure metal, per currency (GBP, EUR, USD, CAD, PKR).
  final Map<String, MetalPrices> prices;

  /// The day the source's prices are for.
  final DateTime date;
  final DateTime fetchedAt;
}

/// Reads one URL and returns its body (tests replace it).
typedef JsonGet = Future<String> Function(Uri uri);

Future<String> _httpGet(Uri uri) async {
  final r = await http.get(uri).timeout(const Duration(seconds: 12));
  if (r.statusCode != 200) throw StateError('Price source answered ${r.statusCode}');
  return utf8.decode(r.bodyBytes);
}

final metalPriceGetProvider = Provider<JsonGet>((ref) => _httpGet);

/// Parses the source's `{"date": "2026-12-23", "xau": {"gbp": 2050.1, ...}}`
/// for gold and the same for silver ("xag"). Null when either is unusable.
LiveMetalPrices? parseLiveMetalPrices(String goldJson, String silverJson, DateTime fetchedAt) {
  try {
    final g = jsonDecode(goldJson) as Map<String, dynamic>;
    final s = jsonDecode(silverJson) as Map<String, dynamic>;
    final gold = (g['xau'] as Map).cast<String, Object?>();
    final silver = (s['xag'] as Map).cast<String, Object?>();
    final date = DateTime.parse('${g['date']}');
    final out = <String, MetalPrices>{};
    for (final c in zakatCurrencies) {
      final go = gold[c.toLowerCase()], si = silver[c.toLowerCase()];
      if (go is num && si is num && go > 0 && si > 0) {
        out[c] = MetalPrices(goldPerGram: go / gramsPerTroyOunce, silverPerGram: si / gramsPerTroyOunce);
      }
    }
    return out.isEmpty ? null : LiveMetalPrices(prices: out, date: date, fetchedAt: fetchedAt);
  } catch (_) {
    return null;
  }
}

/// Tries each mirror; null when none answers (offline, blocked).
Future<LiveMetalPrices?> fetchLiveMetalPrices(JsonGet get) async {
  for (final base in _mirrors) {
    try {
      final gold = await get(Uri.parse('$base/xau.min.json'));
      final silver = await get(Uri.parse('$base/xag.min.json'));
      final p = parseLiveMetalPrices(gold, silver, clock.now());
      if (p != null) return p;
    } catch (_) {
      continue;
    }
  }
  return null;
}

/// Fetched once per app run; Refresh invalidates it.
final liveMetalPricesProvider = FutureProvider<LiveMetalPrices?>((ref) => fetchLiveMetalPrices(ref.watch(metalPriceGetProvider)));
