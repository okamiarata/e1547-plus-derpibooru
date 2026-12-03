/// The medium a studio work, reference or published post was
/// made in — the high-level category, not the specific technique
/// (`StudioWork.technique` is the specific one, e.g. "acuarela"
/// or "Clip Studio Paint"). Kept separate from
/// `StudioTemplateMedium`: templates only have digital /
/// traditional, no mixed.
///
/// Stored by enum name in the database (nullable — unset when
/// the source does not say and the user has not set it yet; see
/// `studioTablesV15Sql`).
enum StudioMedium {
  digital('Digital'),
  traditional('Tradicional'),
  mixed('Mixed Media');

  const StudioMedium(this.label);

  final String label;

  static StudioMedium? fromName(String? name) =>
      StudioMedium.values.where((medium) => medium.name == name).firstOrNull;
}

/// Whether a work whose medium is [value] (`null` = unset) stays
/// visible under the [filter] chip (`null` = All): All shows
/// everything, a medium chip shows only that medium — unset works
/// appear under All only.
bool studioMediumMatches(StudioMedium? filter, StudioMedium? value) =>
    filter == null || filter == value;
