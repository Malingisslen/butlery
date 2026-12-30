import 'dart:io';

import 'package:path_provider/path_provider.dart';

class IngredientCache {
  final String _diskCacheFileName;

  IngredientCache(this._diskCacheFileName);

  Future<String?> read() async {
    final dir = await getApplicationSupportDirectory();
    final file = File('${dir.path}/$_diskCacheFileName');
    if (!await file.exists()) return null;
    return file.readAsString();
  }

  Future<void> write(String json) async {
    final dir = await getApplicationSupportDirectory();
    final target = File('${dir.path}/$_diskCacheFileName');
    final tmp = File('${dir.path}/$_diskCacheFileName.tmp');
    await tmp.writeAsString(json, flush: true);
    await tmp.rename(target.path);
  }

  Future<void> clear() async {
    final dir = await getApplicationSupportDirectory();
    final file = File('${dir.path}/$_diskCacheFileName');
    if (await file.exists()) await file.delete();
  }
}
