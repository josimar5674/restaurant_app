import 'dart:convert';
import 'package:http/http.dart' as http;

class FloorPlanService {
  static const String baseUrl = 'http://10.0.2.2:8000/api';

  Future<Map<String, dynamic>> getFloorPlan() async {
    final response = await http.get(
      Uri.parse('$baseUrl/floor-plan'),
      headers: {
        'Accept': 'application/json',
      },
    );

    if (response.statusCode != 200) {
      throw Exception(
        'No fue posible cargar el plano: ${response.statusCode}',
      );
    }

    return jsonDecode(response.body);
  }
}