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
      body: jsonEncode({'device_id': deviceId}),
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
      body: jsonEncode({'device_id': deviceId, 'pin': pin}),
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

  Future<Map<String, dynamic>> createOrder({required int tableId}) async {
    final response = await http.post(
      Uri.parse('$baseUrl/orders'),
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({'table_id': tableId}),
    );

    final data = jsonDecode(response.body);

    if (response.statusCode == 201) {
      return data;
    }

    return {
      'success': false,
      'message': data['message'] ?? 'No fue posible crear la orden.',
    };
  }

  Future<Map<String, dynamic>> getOpenOrderForTable({
    required int tableId,
  }) async {
    final response = await http.get(
      Uri.parse('$baseUrl/orders/table/$tableId'),
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
    );

    final data = jsonDecode(response.body);

    if (response.statusCode == 200) {
      return data;
    }

    return {
      'order': null,
      'success': false,
      'message': data['message'] ?? 'No fue posible consultar la orden.',
    };
  }

  Future<Map<String, dynamic>> getOrder({required int orderId}) async {
    final response = await http.get(
      Uri.parse('$baseUrl/orders/$orderId'),
      headers: {'Accept': 'application/json'},
    );

    final data = jsonDecode(response.body);

    if (response.statusCode == 200) {
      return data;
    }

    throw Exception(data['message'] ?? 'No fue posible cargar la orden.');
  }

  Future<Map<String, dynamic>> getActiveOrdersForTable({
    required int tableId,
  }) async {
    final response = await http.get(
      Uri.parse('$baseUrl/orders/table/$tableId/active'),
      headers: {'Accept': 'application/json'},
    );

    final data = jsonDecode(response.body);

    if (response.statusCode == 200) {
      return data;
    }

    throw Exception(data['message'] ?? 'No fue posible cargar las órdenes.');
  }

  Future<Map<String, dynamic>> addOrderItem({
    required int orderId,
    required int variantId,
    required double quantity,
    required List<int> modifiers,
    String? notes,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/orders/$orderId/items'),
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'variant_id': variantId,
        'quantity': quantity,
        'modifiers': modifiers,
        'notes': notes,
      }),
    );

    final data = jsonDecode(response.body);

    if (response.statusCode == 201) {
      return data;
    }

    throw Exception(data['message'] ?? 'No fue posible agregar el producto.');
  }

  Future<Map<String, dynamic>> updateOrderItem({
    required int orderId,
    required int itemId,
    required int variantId,
    required double quantity,
    required List<int> modifiers,
    String? notes,
  }) async {
    final response = await http.put(
      Uri.parse('$baseUrl/orders/$orderId/items/$itemId'),
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'variant_id': variantId,
        'quantity': quantity,
        'modifiers': modifiers,
        'notes': notes,
      }),
    );

    final data = jsonDecode(response.body);

    if (response.statusCode == 200) {
      return data;
    }

    throw Exception(
      data['message'] ?? 'No fue posible actualizar el producto.',
    );
  }

  Future<void> deleteOrderItem({
    required int orderId,
    required int itemId,
  }) async {
    final response = await http.delete(
      Uri.parse('$baseUrl/orders/$orderId/items/$itemId'),
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
    );

    if (response.statusCode == 200) {
      return;
    }

    final data = jsonDecode(response.body);

    throw Exception(data['message'] ?? 'No fue posible eliminar el producto.');
  }

  Future<Map<String, dynamic>> getProduct(int productId) async {
    final response = await http.get(
      Uri.parse('$baseUrl/catalog/products/$productId'),
      headers: {'Accept': 'application/json'},
    );

    final data = jsonDecode(response.body);

    if (response.statusCode == 200) {
      return data['data'];
    }

    throw Exception(data['message'] ?? 'No fue posible cargar el producto.');
  }

  Future<Map<String, dynamic>> sendOrderToKitchen({
    required int orderId,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/orders/$orderId/send-to-kitchen'),
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
    );

    final data = jsonDecode(response.body);

    if (response.statusCode == 200) {
      return data;
    }

    throw Exception(
      data['message'] ?? 'No fue posible enviar la orden a cocina.',
    );
  }
}
