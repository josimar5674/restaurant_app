import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class AuthSession {
  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const String _tokenKey = 'api_token';
  static const String _permissionsKey = 'user_permissions';
  static const String _userNameKey = 'user_name';
  static const String _userIdKey = 'user_id';

  static String? token;
  static String? userName;
  static int? userId;
  static Set<String> permissions = {};

  static Future<void> save({
    required String accessToken,
    required List<dynamic> grantedPermissions,
    String? userName,
    int? userId,
  }) async {
    token = accessToken;
    AuthSession.userName = userName?.trim();
    AuthSession.userId = userId;
    permissions = grantedPermissions.map((value) => value.toString()).toSet();
    await _storage.write(key: _tokenKey, value: accessToken);
    if (AuthSession.userName?.isNotEmpty == true) {
      await _storage.write(key: _userNameKey, value: AuthSession.userName);
    } else {
      await _storage.delete(key: _userNameKey);
    }
    if (userId != null) {
      await _storage.write(key: _userIdKey, value: userId.toString());
    } else {
      await _storage.delete(key: _userIdKey);
    }
    await _storage.write(
      key: _permissionsKey,
      value: jsonEncode(permissions.toList()),
    );
  }

  static Future<void> clear() async {
    token = null;
    userName = null;
    userId = null;
    permissions = {};
    await _storage.delete(key: _tokenKey);
    await _storage.delete(key: _userNameKey);
    await _storage.delete(key: _userIdKey);
    await _storage.delete(key: _permissionsKey);
  }

  static Future<String?> getToken() async {
    token ??= await _storage.read(key: _tokenKey);
    return token;
  }

  static Future<String?> getUserName() async {
    userName ??= await _storage.read(key: _userNameKey);
    return userName;
  }

  static Future<int?> getUserId() async {
    userId ??= int.tryParse(await _storage.read(key: _userIdKey) ?? '');
    return userId;
  }

  static bool hasPermission(String permission) =>
      permissions.contains(permission);
}
