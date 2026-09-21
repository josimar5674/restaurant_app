import 'dart:convert';
import 'package:http/http.dart' as http;

class ApiService {
  static const String baseUrl = 'http://10.0.2.2:8000/api';

  Future<bool> checkDevice(String deviceId) async {
    final response = await http.post(
      Uri.parse('$baseUrl/device/check'),
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'device_id': deviceId,
      }),
    );

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      return data['trusted'] == true;
    }

    return false;
  }

  Future<bool> registerDevice({
    required String deviceId,
    required String email,
    required String password,
    String? name,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/device/register'),
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'device_id': deviceId,
        'email': email,
        'password': password,
        'name': name,
      }),
    );

    if (response.statusCode == 200) {
      return true;
    }

    return false;
  }

  Future<Map<String, dynamic>> loginWithPin({
    required String deviceId,
    required String pin,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/login/pin'),
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'device_id': deviceId,
        'pin': pin,
      }),
    );

    final data = jsonDecode(response.body);

    if (response.statusCode == 200) {
      return data;
    }

    return {
      'success': false,
      'message': data['message'] ?? 'No fue posible iniciar sesión.',
    };
  }
}