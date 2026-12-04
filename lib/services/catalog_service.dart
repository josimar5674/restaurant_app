import 'dart:convert';
import 'package:http/http.dart' as http;
import 'auth_session.dart';

class CatalogService {
  static const String baseUrl = 'http://10.0.2.2:8000/api';

  Future<Map<String, dynamic>> getCatalog() async {
    final token = await AuthSession.getToken();
    final response = await http.get(
      Uri.parse('$baseUrl/catalog'),
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      },
    );

    final data = jsonDecode(response.body);

    if (response.statusCode == 200) {
      return data;
    }

    throw Exception(data['message'] ?? 'No fue posible cargar el catálogo.');
  }
}
