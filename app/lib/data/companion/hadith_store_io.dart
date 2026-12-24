import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'hadith_store.dart';

HadithStore create() => FileHadithStore();

/// One file per edition in `<app support>/hadith/`.
class FileHadithStore implements HadithStore {
  Directory? _dir;

  Future<Directory> _folder() async {
    final d = _dir ??= Directory('${(await getApplicationSupportDirectory()).path}/hadith');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  Future<File> _file(String name) async => File('${(await _folder()).path}/$name');

  @override
  bool get persistent => true;

  @override
  Future<Uint8List?> read(String file) async {
    final f = await _file(file);
    return await f.exists() ? f.readAsBytes() : null;
  }

  @override
  Future<void> write(String file, Uint8List bytes) async {
    final f = await _file(file);
    final part = File('${f.path}.part');
    await part.writeAsBytes(bytes, flush: true);
    await part.rename(f.path);
  }

  @override
  Future<void> delete(String file) async {
    final f = await _file(file);
    if (await f.exists()) await f.delete();
  }

  @override
  Future<bool> has(String file) async => (await _file(file)).exists();
}
