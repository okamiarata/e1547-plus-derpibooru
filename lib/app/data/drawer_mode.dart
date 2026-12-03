/// Which set of sections the navigation drawer shows.
///
/// Stored as a setting (Settings.drawerMode) by enum name (see
/// `createEnumSetting`), so adding modes later never moves a saved
/// value. Modes only change the drawer menu — never the active
/// source (the source switcher and its status dots are untouched).
enum DrawerMode {
  /// The current viewer functions: browse, search, follows, pools,
  /// forums.
  viewer,

  /// The creator tools: commissions, artworks, requests, projects,
  /// references, finished work, submit and journal.
  creator,

  /// The character gallery: OCs, fursonas and ponysonas.
  characters,
}
