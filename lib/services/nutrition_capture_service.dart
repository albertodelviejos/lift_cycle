import 'dart:convert';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';
import 'package:lift_cycle/models/nutrition.dart';
import 'package:lift_cycle/supabase/supabase_config.dart';

class NutritionCaptureService {
  Future<Map<String, dynamic>> _call(Map<String, dynamic> body) async {
    try {
      final result = await SupabaseConfig.client.functions
          .invoke('nutrition-assistant', body: body);
      final data = Map<String, dynamic>.from(result.data as Map);
      if (data['error'] != null) throw StateError(data['error'] as String);
      return data;
    } catch (e) {
      if (e is StateError) rethrow;
      throw StateError(
          'El servicio no está disponible. Comprueba la conexión o la configuración del servidor.');
    }
  }

  Future<List<NutritionFood>> search(String query,
      {bool barcode = false}) async {
    final result =
        await _call({'mode': barcode ? 'barcode' : 'search', 'query': query});
    final foods = <NutritionFood>[];
    for (final product in result['products'] as List) {
      final parsed = catalogFood(Map<String, dynamic>.from(product));
      if (parsed != null) foods.add(parsed);
    }
    return foods;
  }

  static NutritionFood? catalogFood(Map<String, dynamic> product) {
    final raw = product['nutriments'];
    if (raw is! Map ||
        product['product_name'] is! String ||
        (product['product_name'] as String).trim().isEmpty) {
      return null;
    }
    final energy = raw['energy-kcal_100g'];
    final protein = raw['proteins_100g'];
    final carbs = raw['carbohydrates_100g'];
    final fat = raw['fat_100g'];
    if ([energy, protein, carbs, fat].any((n) => n is! num)) return null;
    final nutrients = Nutrients(
        calories: (energy as num).toDouble(),
        protein: (protein as num).toDouble(),
        carbs: (carbs as num).toDouble(),
        fat: (fat as num).toDouble());
    if (!nutrients.isValid) return null;
    // OFF's _100g fields can describe 100 ml; ambiguous units require review.
    final per = (product['nutrition_data_per'] as String? ?? '').toLowerCase();
    return NutritionFood(
        id: const Uuid().v4(),
        name: (product['product_name'] as String).trim(),
        unit: per.contains('ml') ? 'ml' : 'g',
        baseQuantity: 100,
        nutrients: nutrients);
  }

  Future<Map<String, dynamic>> analyze(XFile photo,
      {required bool label}) async {
    final bytes = await photo.readAsBytes();
    if (bytes.length > 5000000) {
      throw StateError('La imagen supera 5 MB. Elige una foto más pequeña.');
    }
    String? type;
    if (bytes.length > 3 && bytes[0] == 0xff && bytes[1] == 0xd8) type = 'jpeg';
    if (bytes.length > 8 &&
        bytes[0] == 137 &&
        bytes[1] == 80 &&
        bytes[2] == 78 &&
        bytes[3] == 71) {
      type = 'png';
    }
    if (bytes.length > 12 &&
        ascii.decode(bytes.sublist(0, 4), allowInvalid: true) == 'RIFF' &&
        ascii.decode(bytes.sublist(8, 12), allowInvalid: true) == 'WEBP') {
      type = 'webp';
    }
    if (type == null) throw StateError('Usa una imagen JPEG, PNG o WebP.');
    return _call({
      'mode': label ? 'label' : 'plate',
      'image': 'data:image/$type;base64,${base64Encode(bytes)}'
    });
  }

  /// Sends the whole short conversation; the reply always carries the
  /// complete current list of foods, ready for the review screen.
  Future<Map<String, dynamic>> chat(List<Map<String, String>> messages) =>
      _call({'mode': 'meal_chat', 'messages': messages});
}
