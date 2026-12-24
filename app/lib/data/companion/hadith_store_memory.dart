import 'dart:typed_data';

import 'hadith_store.dart';

HadithStore create() => MemoryHadithStore();

/// Keeps books for this run only (the web, and tests).
class MemoryHadithStore implements HadithStore {
  final _files = <String, Uint8List>{};

  @override
  bool get persistent => false;
  @override
  Future<Uint8List?> read(String file) async => _files[file];
  @override
  Future<void> write(String file, Uint8List bytes) async => _files[file] = bytes;
  @override
  Future<void> delete(String file) async => _files.remove(file);
  @override
  Future<bool> has(String file) async => _files.containsKey(file);
}
