import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

/// Keeps receipt photos under `<docs>/receipts/`. Paths handed in and out are
/// relative (`receipts/<uuid>.jpg`) so they survive app-container moves.
class ReceiptPhotoStore {
  static const _dir = 'receipts';

  final Future<Directory> Function() docsDir;

  const ReceiptPhotoStore({required this.docsDir});

  Future<String> save(Uint8List jpeg) async {
    final root = await docsDir();
    final dir = Directory(p.join(root.path, _dir));
    await dir.create(recursive: true);
    final rel = '$_dir/${const Uuid().v4()}.jpg';
    await File(p.join(root.path, rel)).writeAsBytes(jpeg, flush: true);
    return rel;
  }

  Future<File?> resolve(String relPath) async {
    final file = await _fileFor(relPath);
    if (file == null || !await file.exists()) return null;
    return file;
  }

  Future<void> delete(String? relPath) async {
    if (relPath == null) return;
    final file = await _fileFor(relPath);
    if (file == null) return;
    try {
      await file.delete();
    } on PathNotFoundException {
      // already gone
    }
  }

  /// Removes the whole receipts directory (used by "Clear all data").
  Future<void> deleteAll() async {
    final root = await docsDir();
    final dir = Directory(p.join(root.path, _dir));
    try {
      await dir.delete(recursive: true);
    } on PathNotFoundException {
      // nothing saved yet
    }
  }

  /// Null unless [relPath] stays inside the receipts directory.
  Future<File?> _fileFor(String relPath) async {
    final root = await docsDir();
    final base = p.normalize(p.join(root.path, _dir));
    final full = p.normalize(p.join(root.path, relPath));
    if (!p.isWithin(base, full)) return null;
    return File(full);
  }
}
