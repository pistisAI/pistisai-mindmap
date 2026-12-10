import 'package:flutter/material.dart';

/// The hue (in degrees) rides with the type in the vocabulary, so the colour is
/// data, never a renderer constant. `hueColor` turns a degree into the display
/// colour; saturation and lightness are fixed so every type sits on the same
/// value ramp and stays readable on the dark canvas.
Color hueColor(int hue, {double s = 0.60, double l = 0.55}) =>
    HSLColor.fromAHSL(1.0, hue.toDouble().clamp(0, 360), s, l).toColor();

/// One type's visual: hue, shape and label travel together by contract — colour
/// is never the only channel, so a colourblind reader still reads the type as a
/// shape and a word.
class TypeVisual {
  final Color color;
  final String shape;
  final String label;
  const TypeVisual({required this.color, required this.shape, required this.label});
}

/// The resolved vocabulary read out of `graph.json["vocabulary"]`. A kind that is
/// not here is unknown, and the caller shows the `untyped` fallback rather than a
/// guessed colour.
class TypeRegistry {
  final Map<String, TypeVisual> _byKind;
  final int maxVisible;
  const TypeRegistry(this._byKind, {this.maxVisible = 6});

  /// The vocabulary visual for an entity kind, or null if the kind is unknown.
  TypeVisual? entityVisual(String kind) => _byKind[kind];

  String? labelFor(String kind) => _byKind[kind]?.label;

  static TypeRegistry fromJson(Map<String, dynamic> vocab) {
    final map = <String, TypeVisual>{};
    final list = (vocab['entity_types'] as List?) ?? const [];
    for (final raw in list) {
      final m = (raw as Map).cast<String, dynamic>();
      final type = m['type'].toString();
      map[type] = TypeVisual(
        color: hueColor((m['hue'] as num?)?.toInt() ?? 210),
        shape: (m['shape'] ?? 'circle').toString(),
        label: (m['label'] ?? type).toString(),
      );
    }
    return TypeRegistry(
      map,
      maxVisible: (vocab['max_visible_entity_types'] as num?)?.toInt() ?? 6,
    );
  }

  /// The legend for the distinct kinds present in one view, capped at
  /// [maxVisible]; a surplus collapses into a single labelled `other` entry so the
  /// map never silently merges distinct types.
  List<(String, String)> legendFor(Iterable<String> kinds) {
    final seen = <String>[];
    for (final k in kinds) {
      if (k.isEmpty || seen.contains(k)) continue;
      seen.add(k);
    }
    final out = <(String, String)>[];
    var other = 0;
    for (var i = 0; i < seen.length; i++) {
      if (i < maxVisible) {
        out.add((_byKind[seen[i]]?.label ?? seen[i], seen[i]));
      } else {
        other++;
      }
    }
    if (other > 0) out.add(('other', 'other'));
    return out;
  }
}

/// The label for a kind, whatever it is: the vocabulary's own word when it knows
/// the kind, the bare token otherwise, and `untyped` for an empty kind.
String kindLabel(TypeRegistry? registry, String kind) {
  if (kind.isEmpty) return 'untyped';
  return registry?.labelFor(kind) ?? kind;
}
