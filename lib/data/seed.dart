import 'models.dart';

/// Starter wardrobe seeded on first launch so recommendations work from day
/// one. Every item is flagged `isSample: true` and fully editable/deletable.
List<ClothingItem> buildStarterWardrobe() {
  var n = 0;
  String id() => 'sample-${n++}';

  ClothingItem item(
    String name,
    Category cat,
    int warmth, {
    bool waterproof = false,
    int? color,
    List<String>? occ,
  }) =>
      ClothingItem(
        id: id(),
        name: name,
        category: cat,
        warmth: warmth,
        waterproof: waterproof,
        colorValue: color,
        occasions: occ ?? ['casual'],
        isSample: true,
      );

  return [
    // Tops
    item('White t-shirt', Category.top, 1, color: 0xFFF5F5F5),
    item('Black t-shirt', Category.top, 1, color: 0xFF212121, occ: ['casual', 'going-out']),
    item('Long-sleeve shirt', Category.top, 2, color: 0xFF90CAF9, occ: ['casual', 'work']),
    item('Button-up shirt', Category.top, 2, color: 0xFFB0BEC5, occ: ['work', 'formal']),
    item('Sweater', Category.top, 3, color: 0xFF8D6E63, occ: ['casual', 'work']),
    item('Hoodie', Category.top, 3, color: 0xFF616161),
    item('Gym top', Category.top, 1, color: 0xFF26A69A, occ: ['gym']),
    // Bottoms
    item('Jeans', Category.bottom, 2, color: 0xFF3F51B5),
    item('Black trousers', Category.bottom, 2, color: 0xFF263238, occ: ['work', 'formal']),
    item('Shorts', Category.bottom, 1, color: 0xFFBCAAA4),
    item('Leggings', Category.bottom, 2, color: 0xFF37474F, occ: ['casual', 'gym']),
    item('Warm wool trousers', Category.bottom, 4, color: 0xFF4E342E, occ: ['casual', 'work']),
    // Dresses
    item('Summer dress', Category.dress, 1, color: 0xFFFFCC80, occ: ['casual', 'going-out']),
    item('Knit dress', Category.dress, 3, color: 0xFF7B1FA2, occ: ['work', 'going-out']),
    // Outerwear
    item('Light jacket', Category.jacket, 2, color: 0xFF9E9D24),
    item('Denim jacket', Category.jacket, 2, color: 0xFF5C6BC0, occ: ['casual', 'going-out']),
    item('Waterproof shell', Category.jacket, 2, waterproof: true, color: 0xFF00838F),
    item('Windbreaker', Category.jacket, 2, color: 0xFFEF6C00, occ: ['casual', 'gym']),
    item('Wool coat', Category.jacket, 4, color: 0xFF6D4C41, occ: ['work', 'formal', 'casual']),
    item('Winter puffer coat', Category.jacket, 5, waterproof: true, color: 0xFF37474F),
    // Shoes
    item('Sneakers', Category.shoes, 2, color: 0xFFECEFF1, occ: ['casual', 'gym']),
    item('Boots', Category.shoes, 4, waterproof: true, color: 0xFF4E342E),
    item('Sandals', Category.shoes, 1, color: 0xFFD7CCC8),
    item('Dress shoes', Category.shoes, 2, color: 0xFF212121, occ: ['work', 'formal']),
    // Accessories
    item('Scarf', Category.accessory, 4, color: 0xFFC62828),
    item('Beanie', Category.accessory, 4, color: 0xFF455A64),
    item('Cap', Category.accessory, 1, color: 0xFF1565C0),
    item('Umbrella', Category.accessory, 1, waterproof: true, color: 0xFF6A1B9A),
  ];
}
