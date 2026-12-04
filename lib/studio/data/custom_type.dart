/// A user-created commission type (round 24, D2).
///
/// The built-in types live in `StudioTemplateType`; when the
/// artist picks "Other" there and types a new type, the name is
/// saved here (`studio_custom_types_table`) so it appears in the
/// type dropdown afterwards. Names are unique (case-insensitive
/// on insert — see `StudioRepository.insertCustomType`).
class StudioCustomType {
  const StudioCustomType({this.id, required this.name});

  factory StudioCustomType.fromRow(Map<String, Object?> row) =>
      StudioCustomType(
        id: row['id'] as int?,
        name: row['name'] as String? ?? '',
      );

  final int? id;

  final String name;
}
