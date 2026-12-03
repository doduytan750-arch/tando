import 'package:flutter/material.dart';
import 'catalog_panel.dart' show asText, itemId;
import 'home_content.dart';

/// One shared photo-free category layout for the customer home and admin
/// preview. Category names/order are supplied by the existing catalog.
class FeaturedCategoryGrid extends StatelessWidget {
  const FeaturedCategoryGrid({super.key, required this.categories, this.onSelected});
  final List<HomeMap> categories;
  final ValueChanged<String>? onSelected;

  // Exact known category names get meaningful built-in icons; newly created
  // or renamed categories safely fall back to a neutral category symbol.
  static IconData iconFor(String name) => switch (name.trim().toLowerCase()) {
    'siro' => Icons.local_drink_outlined,
    'sinh tố / mứt' => Icons.blender_outlined,
    'đường' => Icons.grain,
    'topping' => Icons.bubble_chart_outlined,
    'sữa / bột' => Icons.water_drop_outlined,
    'trà' => Icons.emoji_food_beverage_outlined,
    'đồ lẻ' => Icons.kitchen_outlined,
    'ly / bao bì' => Icons.takeout_dining_outlined,
    'mỳ cay' => Icons.ramen_dining_outlined,
    'đông lạnh' => Icons.ac_unit,
    'bánh tráng' => Icons.layers_outlined,
    _ => Icons.category_outlined,
  };

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, constraints) {
    const gap = 8.0, iconSize = 44.0, green = Color(0xFF18764C);
    final theme = Theme.of(context);
    final style = (theme.textTheme.labelMedium ?? const TextStyle(fontSize: 12))
      .copyWith(fontWeight: FontWeight.w600, height: 1.25, color: theme.colorScheme.onSurface);
    final scaler = MediaQuery.textScalerOf(context);
    final scale = scaler.scale(style.fontSize ?? 12) / (style.fontSize ?? 12);
    final minWidth = scale > 1.3 ? 80 * scale : 70.0;
    final columns = ((constraints.maxWidth + gap) / (minWidth + gap)).floor().clamp(2, 4).toInt();
    final lines = scale > 1.3 ? 3 : 2;
    final painter = TextPainter(
      text: TextSpan(text: List.filled(lines, 'Áy').join('\n'), style: style),
      textDirection: Directionality.of(context), textScaler: scaler,
      locale: Localizations.maybeLocaleOf(context))..layout();
    final extent = iconSize + painter.height + 28;
    painter.dispose();
    return GridView.builder(
      padding: EdgeInsets.zero, primary: false, shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns, mainAxisSpacing: gap, crossAxisSpacing: gap, mainAxisExtent: extent),
      itemCount: categories.length,
      itemBuilder: (context, index) {
        final category = categories[index];
        final id = itemId(category), name = asText(category['name']);
        return Material(
          key: ValueKey('featured-category-$id'),
          color: theme.colorScheme.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: theme.colorScheme.outlineVariant)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onSelected == null ? null : () => onSelected!(id),
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 8),
              child: Column(children: [
                Container(width: iconSize, height: iconSize,
                  decoration: BoxDecoration(color: green.withValues(alpha: .1),
                    borderRadius: BorderRadius.circular(14)),
                  child: Icon(iconFor(name), size: 24, color: green)),
                const SizedBox(height: 6),
                Expanded(child: Align(alignment: Alignment.topCenter, child: Text(name,
                  style: style, textAlign: TextAlign.center, maxLines: lines, overflow: TextOverflow.ellipsis))),
              ])),
          ),
        );
      },
    );
  });
}
