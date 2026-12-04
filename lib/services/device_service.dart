import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

class DeviceService {
  static const _deviceIdKey = 'device_id';

  final FlutterSecureStorage _storage = const FlutterSecureStorage();
  final Uuid _uuid = const Uuid();
  final DeviceInfoPlugin _deviceInfo = DeviceInfoPlugin();

  Future<String> getDeviceId() async {
    String? deviceId = await _storage.read(key: _deviceIdKey);

    if (deviceId == null) {
      deviceId = _uuid.v4();

      await _storage.write(
        key: _deviceIdKey,
        value: deviceId,
      );
    }

    return deviceId;
  }

  Future<String?> getDeviceName() async {
    try {
      if (Platform.isAndroid) {
        final info = await _deviceInfo.androidInfo;
        final manufacturer = info.manufacturer.trim();
        final model = info.model.trim();

        if (model.isEmpty) return null;
        if (manufacturer.isEmpty ||
            model.toLowerCase().startsWith(manufacturer.toLowerCase())) {
          return model;
        }

        return '$manufacturer $model';
      }

      if (Platform.isIOS) {
        final info = await _deviceInfo.iosInfo;
        return '${info.name} (${info.utsname.machine})';
      }

      return null;
    } catch (_) {
      // A missing native plugin must not prevent device authorization.
      return null;
    }
  }

}
