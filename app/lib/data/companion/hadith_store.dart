import 'dart:typed_data';

import 'hadith_store_memory.dart' if (dart.library.io) 'hadith_store_io.dart' as impl;

/// Where downloaded hadith books are kept: files in the app's support folder
/// on phones; in memory on the web (each visit downloads again).
abstract class HadithStore {
  /// Kept after the app closes.
  bool get persistent;
  Future<Uint8List?> read(String file);
  Future<void> write(String file, Uint8List bytes);
  Future<void> delete(String file);
  Future<bool> has(String file);
}

HadithStore createHadithStore() => impl.create();
