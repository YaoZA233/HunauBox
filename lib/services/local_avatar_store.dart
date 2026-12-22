import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Stores a display-only avatar inside this app; it is never sent to campus APIs.
class LocalAvatarStore extends ChangeNotifier {
  LocalAvatarStore._();

  static final LocalAvatarStore instance = LocalAvatarStore._();
  factory LocalAvatarStore() => instance;

  String? _path;
  String? get path => _path;

  static const _pathKey = 'profile.local_avatar_path';

  Future<String?> loadPath() async {
    final preferences = await SharedPreferences.getInstance();
    final path = preferences.getString(_pathKey);
    final validPath = path != null && await File(path).exists() ? path : null;
    if (_path != validPath) {
      _path = validPath;
      notifyListeners();
    }
    return validPath;
  }

  Future<String> saveBytes(List<int> bytes) async {
    final directory = await getApplicationDocumentsDirectory();
    final avatarDirectory = Directory('${directory.path}/profile');
    await avatarDirectory.create(recursive: true);
    final file = File(
      '${avatarDirectory.path}/local_profile_avatar_${DateTime.now().microsecondsSinceEpoch}.jpg',
    );
    await file.writeAsBytes(bytes, flush: true);
    final preferences = await SharedPreferences.getInstance();
    final previousPath = preferences.getString(_pathKey);
    await preferences.setString(_pathKey, file.path);
    _path = file.path;
    notifyListeners();
    if (previousPath != null && previousPath != file.path) {
      final previousFile = File(previousPath);
      if (await previousFile.exists()) await previousFile.delete();
    }
    return file.path;
  }

  Future<void> clear() async {
    final preferences = await SharedPreferences.getInstance();
    final path = preferences.getString(_pathKey);
    await preferences.remove(_pathKey);
    _path = null;
    notifyListeners();
    if (path != null) {
      final file = File(path);
      if (await file.exists()) await file.delete();
    }
  }
}
