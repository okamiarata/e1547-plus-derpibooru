/// The software a digital commission is made in (round 24, D4).
///
/// Stored by enum name on the template / work; `other` takes a
/// free-text name in the template's / work's `softwareCustom`
/// field. Only meaningful when the medium
/// is digital — traditional work uses the materials list instead
/// (see `StudioMaterial`).
enum StudioSoftware {
  clipStudioPaint('Clip Studio Paint'),
  photoshop('Photoshop'),
  krita('Krita'),
  procreate('Procreate'),
  procraft('Procraft'),
  goPaint('GoPaint'),
  affinity('Affinity'),
  gimp('GIMP'),
  blender('Blender'),
  figma('Figma'),
  medibang('MediBang Paint'),
  ibisPaint('ibisPaint'),
  other('Other');

  const StudioSoftware(this.label);

  final String label;

  static StudioSoftware? fromName(String? name) => StudioSoftware.values
      .where((software) => software.name == name)
      .firstOrNull;
}

/// The display label for a software choice: the custom name when
/// the choice is `other` and one was typed, otherwise the
/// software's own label; empty when no software is set.
String digitalSoftwareLabel(StudioSoftware? software, String custom) {
  if (software == null) return '';
  if (software == StudioSoftware.other && custom.trim().isNotEmpty) {
    return custom.trim();
  }
  return software.label;
}
