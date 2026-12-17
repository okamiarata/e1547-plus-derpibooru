import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:e1547/files/files.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/history/history.dart';
import 'package:e1547/identity/data/database.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/data/imported_description.dart';
import 'package:e1547/task/task.dart';
import 'package:e1547/traits/traits.dart';
import 'package:notified_preferences/notified_preferences.dart';

// ignore: always_use_package_imports
import 'storage.drift.dart';

/// The user's own characters (OCs, fursonas, ponysonas) — the
/// character gallery (round 17) stores them in the same app
/// database as follows and tasks. Raw SQL on purpose: the table is
/// not a generated Drift table (no codegen for it — the generated
/// files are hand-maintained), so it is created with a plain
/// `CREATE TABLE` in `onCreate`/`onUpgrade` and read through
/// `CharacterRepository` with `customSelect`/`customStatement`.
/// Lists (images, tags) are JSON columns.
const String charactersTableSql = '''
CREATE TABLE IF NOT EXISTS characters_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  type TEXT NOT NULL,
  species TEXT,
  description TEXT,
  stories TEXT,
  lore TEXT,
  wishes TEXT,
  values_text TEXT,
  skills TEXT,
  gender_identity TEXT,
  sexuality TEXT,
  pronouns TEXT,
  images TEXT NOT NULL DEFAULT '[]',
  tags TEXT NOT NULL DEFAULT '[]',
  tag_source TEXT,
  tag_link TEXT,
  tag_updated TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
''';

/// The creator sections' tables (round 18) — works (requests and
/// projects), references, notes, published-post marks, to-do tasks
/// and the activity log. Same pattern as `charactersTableSql`:
/// raw SQL on purpose, no generated Drift table code.
const String studioTablesSql = '''
CREATE TABLE IF NOT EXISTS studio_works_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  title TEXT NOT NULL,
  kind TEXT NOT NULL,
  requester TEXT,
  description TEXT,
  tags TEXT NOT NULL DEFAULT '[]',
  urgency TEXT NOT NULL,
  technique TEXT,
  due_date TEXT,
  status TEXT NOT NULL,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS studio_references_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  title TEXT NOT NULL,
  kind TEXT NOT NULL,
  path TEXT NOT NULL,
  note TEXT,
  work_id INTEGER,
  created_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS studio_notes_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  title TEXT NOT NULL,
  body TEXT,
  work_id INTEGER,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS studio_published_table (
  host TEXT NOT NULL,
  post_id INTEGER NOT NULL,
  kind TEXT NOT NULL,
  marked_at TEXT NOT NULL,
  PRIMARY KEY (host, post_id)
);
CREATE TABLE IF NOT EXISTS studio_tasks_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  title TEXT NOT NULL,
  notes TEXT,
  due_date TEXT,
  reminder_at TEXT,
  done INTEGER NOT NULL DEFAULT 0,
  work_id INTEGER,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS studio_history_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  action TEXT NOT NULL,
  section TEXT NOT NULL,
  target TEXT NOT NULL,
  detail TEXT,
  created_at TEXT NOT NULL
);
''';

/// Round 24 feeds additions (schema v16): the subscribed feeds
/// (RSS/Atom URLs, with a category per feed) and the useful-pages
/// list (user-saved links with a category). Same version as
/// `studioTablesV16Sql` — run after it on fresh installs and
/// under `if (from < 16)` on upgrade. Both tables start empty:
/// no seed entries (Okami configures them later, see FEEDS.md).
/// Read through `FeedRepository` / `UsefulPagesRepository` with
/// `customSelect`/`customStatement`, like the other raw-SQL
/// studio tables.
const String feedsTablesV16Sql = '''
CREATE TABLE IF NOT EXISTS feeds (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  url TEXT NOT NULL UNIQUE,
  title TEXT,
  category TEXT NOT NULL DEFAULT 'general',
  created_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS useful_pages (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  title TEXT NOT NULL,
  url TEXT NOT NULL,
  category TEXT NOT NULL DEFAULT 'other',
  created_at TEXT NOT NULL
);
''';

/// Character profile-source additions (schema v17): a nullable
/// `profile_source` column on the characters table, recording
/// where the character's profile was synced from (`'f-list.net'`
/// or `'wolfery.com'`, see `CharacterProfileSyncResult.source`).
/// Null = created by hand in the app, which the gallery reads as
/// Local (see `CharacterSource.of`). Run after
/// `studioTablesV16Sql` on fresh installs and under
/// `if (from < 17)` on upgrade. Existing characters keep working:
/// the column is absent-or-null for them, so they read as Local.
const String charactersTableV17Sql = '''
ALTER TABLE characters_table ADD COLUMN profile_source TEXT;
''';

/// Useful-pages description additions (schema v18): a nullable
/// `description` column on `useful_pages`, a free-text note on
/// what the page is. Null = no
/// description, so every existing row reads as empty. Run after
/// `charactersTableV17Sql` on fresh installs and under
/// `if (from < 18)` on upgrade. v18, not v17: the Characters
/// agent already took v17 for `profile_source` above.
const String usefulPagesV18Sql = '''
ALTER TABLE useful_pages ADD COLUMN description TEXT;
''';

/// Contact List additions (schema v19): the contacts table
/// (see `Contact` — name, a JSON list of methods, an optional
/// image as CharacterImage JSON, a JSON list of linked character
/// ids, category, custom label, created date). The table starts
/// empty: no seed entries. Run on fresh installs and under
/// `if (from < 19)` on upgrade. v19, not v18: the Useful Pages
/// agent already took v18 for the `description` column above,
/// and the Characters agent took v17 for `profile_source`.
const String contactsTableV19Sql = '''
CREATE TABLE IF NOT EXISTS contacts (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  methods TEXT NOT NULL DEFAULT '[]',
  image TEXT,
  characters TEXT NOT NULL DEFAULT '[]',
  category TEXT NOT NULL DEFAULT 'friend',
  custom_label TEXT,
  created_at TEXT NOT NULL
);
''';

/// Work requester + character additions (schema v20): a nullable
/// `requester_contact_id` on `studio_works_table` (the Contact
/// List id of the requester — the `requester` string stays the
/// display name), and the work's character — either a gallery
/// character id (`character_id`, a `characters_table` id: the
/// artist's own character or one of the requester contact's
/// linked characters) or a source character reference
/// (`character_tag`, the canonical tag name, + `character_source`,
/// `'derpibooru'` or `'e621'`). All nullable: existing rows read
/// as no contact, no character. Run after `contactsTableV19Sql`
/// on fresh installs and under `if (from < 20)` on upgrade. v20,
/// not v19: the Contacts agent already took v19 for the contacts
/// table above.
const String worksCharacterV20Sql = '''
ALTER TABLE studio_works_table ADD COLUMN requester_contact_id INTEGER;
ALTER TABLE studio_works_table ADD COLUMN character_id INTEGER;
ALTER TABLE studio_works_table ADD COLUMN character_tag TEXT;
ALTER TABLE studio_works_table ADD COLUMN character_source TEXT;
''';

/// Characters roleplay / writing additions (schema v21): the
/// roleplay-system column on the characters table, the
/// characters-mode Tasks storage (creation tasks + campaigns
/// with their mission bitácora), and the Stories storage
/// (stories + chapters + cast join). See `CharacterCampaign`,
/// `CharacterMission`, `CharacterCreationTask`,
/// `CharacterStory` and `CharacterChapter`.
///
/// - `roleplay_system` is nullable: existing characters read as
///   no system (the editor only shows the field for Roleplay
///   Character types).
/// - `character_creation_tasks_table.character_id` is nullable:
///   a task can be about one character or general creation work.
/// - `character_story_cast_table` is unique on
///   (story_id, character_id): a character is either in a
///   story's cast or not.
///
/// Run after `worksCharacterV20Sql` on fresh installs and under
/// `if (from < 21)` on upgrade. v21, not v20: the Contacts
/// agent already took v20 for the work character columns above.
const String characterStoriesV21Sql = '''
ALTER TABLE characters_table ADD COLUMN roleplay_system TEXT;
CREATE TABLE IF NOT EXISTS character_campaigns_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  system TEXT NOT NULL DEFAULT '',
  notes TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS character_missions_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  campaign_id INTEGER NOT NULL,
  title TEXT NOT NULL,
  notes TEXT NOT NULL DEFAULT '',
  done INTEGER NOT NULL DEFAULT 0,
  position INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS character_creation_tasks_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  character_id INTEGER,
  title TEXT NOT NULL,
  notes TEXT NOT NULL DEFAULT '',
  due_date TEXT,
  done INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS character_stories_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  title TEXT NOT NULL,
  synopsis TEXT NOT NULL DEFAULT '',
  finished INTEGER NOT NULL DEFAULT 0,
  nsfw INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS character_chapters_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  story_id INTEGER NOT NULL,
  title TEXT NOT NULL,
  body TEXT NOT NULL DEFAULT '',
  position INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS character_story_cast_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  story_id INTEGER NOT NULL,
  character_id INTEGER NOT NULL,
  created_at TEXT NOT NULL,
  UNIQUE(story_id, character_id)
);
''';

/// Round 24 materials / custom-request v2 additions (schema
/// v16): the materials library and its user-created categories,
/// the user-created commission types, template images, and the
/// new columns on templates and works (currency, software,
/// custom type, materials). Run after `studioTablesV15Sql` on
/// fresh installs and under `if (from < 16)` on upgrade.
/// Existing templates keep their cost and read as USD where the
/// currency column is absent (see `StudioTemplate.fromRow`).
const String studioTablesV16Sql = '''
CREATE TABLE IF NOT EXISTS studio_materials_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  category TEXT NOT NULL DEFAULT '',
  images TEXT NOT NULL DEFAULT '[]',
  tags TEXT NOT NULL DEFAULT '[]',
  price REAL NOT NULL DEFAULT 0,
  currency TEXT NOT NULL DEFAULT 'MXN',
  provider TEXT NOT NULL DEFAULT '',
  link TEXT NOT NULL DEFAULT '',
  contact TEXT NOT NULL DEFAULT '',
  stock INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS studio_material_categories_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL UNIQUE,
  created_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS studio_custom_types_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL UNIQUE,
  created_at TEXT NOT NULL
);
ALTER TABLE studio_templates_table ADD COLUMN currency TEXT;
ALTER TABLE studio_templates_table ADD COLUMN custom_type TEXT;
ALTER TABLE studio_templates_table ADD COLUMN software TEXT;
ALTER TABLE studio_templates_table ADD COLUMN software_custom TEXT;
ALTER TABLE studio_templates_table ADD COLUMN images TEXT NOT NULL DEFAULT '[]';
ALTER TABLE studio_templates_table ADD COLUMN materials TEXT NOT NULL DEFAULT '[]';
ALTER TABLE studio_works_table ADD COLUMN currency TEXT;
ALTER TABLE studio_works_table ADD COLUMN software TEXT;
ALTER TABLE studio_works_table ADD COLUMN software_custom TEXT;
ALTER TABLE studio_works_table ADD COLUMN request_type TEXT;
ALTER TABLE studio_works_table ADD COLUMN materials TEXT NOT NULL DEFAULT '[]';
''';

/// Round 22 medium additions (schema v15): a nullable `medium`
/// column on published-post marks, manually recorded works, works
/// (requests/projects) and references, so everything in the
/// creator sections can be categorized Digital / Tradicional /
/// Mixed Media (see `StudioMedium`). Null = unset, so every
/// existing row reads as unset. Run after `studioTablesV14Sql` on
/// fresh installs and under `if (from < 15)` on upgrade.
const String studioTablesV15Sql = '''
ALTER TABLE studio_published_table ADD COLUMN medium TEXT;
ALTER TABLE studio_manual_published_table ADD COLUMN medium TEXT;
ALTER TABLE studio_works_table ADD COLUMN medium TEXT;
ALTER TABLE studio_references_table ADD COLUMN medium TEXT;
''';

/// Round 22 FanArts + NSFW-flag additions (schema v14): an `nsfw`
/// flag on published-post marks and on manually recorded works,
/// so the portfolio pages can hide NSFW works in one switch (see
/// `Settings.hideNsfwPublished`). Default 0 = SFW, so every
/// existing row reads as SFW. Run after `studioTablesV13Sql` on
/// fresh installs and under `if (from < 14)` on upgrade.
const String studioTablesV14Sql = '''
ALTER TABLE studio_published_table ADD COLUMN nsfw INTEGER NOT NULL DEFAULT 0;
ALTER TABLE studio_manual_published_table ADD COLUMN nsfw INTEGER NOT NULL DEFAULT 0;
''';

/// Round 22 pricing additions (schema v13): custom-request
/// templates and saved price quotes, plus a price on requests
/// and a budget on projects. Run after `studioTablesV12Sql` on
/// fresh installs and under `if (from < 13)` on upgrade — the
/// `ALTER TABLE`s add the new columns to the v12 works table.
const String studioTablesV13Sql = '''
CREATE TABLE IF NOT EXISTS studio_templates_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  type TEXT NOT NULL,
  cost REAL NOT NULL DEFAULT 0,
  medium TEXT NOT NULL,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS studio_quotes_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  work_id INTEGER,
  kind TEXT NOT NULL,
  currency TEXT NOT NULL,
  base_label TEXT,
  base_amount REAL NOT NULL DEFAULT 0,
  services TEXT NOT NULL DEFAULT '[]',
  materials TEXT NOT NULL DEFAULT '[]',
  rush_type TEXT NOT NULL,
  rush_value REAL NOT NULL DEFAULT 0,
  shipping REAL NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
ALTER TABLE studio_works_table ADD COLUMN price REAL;
ALTER TABLE studio_works_table ADD COLUMN budget REAL;
ALTER TABLE studio_works_table ADD COLUMN template_id INTEGER;
''';

/// Round 22 additions to the creator sections' tables (schema
/// v12): manually recorded published works, upload drafts
/// (saved / scheduled), published-post links per work, a category
/// on references and published URLs on works. Run after
/// `studioTablesSql` on fresh installs and under `if (from < 12)`
/// on upgrade — the `ALTER TABLE`s add the new columns to the
/// v11 tables.
const String studioTablesV12Sql = '''
CREATE TABLE IF NOT EXISTS studio_manual_published_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  host TEXT NOT NULL,
  post_id INTEGER,
  kind TEXT NOT NULL,
  title TEXT NOT NULL,
  url TEXT NOT NULL,
  thumbnail_url TEXT,
  local_file TEXT,
  created_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS studio_drafts_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  title TEXT NOT NULL,
  file_name TEXT,
  tags TEXT NOT NULL DEFAULT '[]',
  rating TEXT NOT NULL,
  description TEXT,
  sources TEXT NOT NULL DEFAULT '[]',
  target_ids TEXT NOT NULL DEFAULT '[]',
  anonymous INTEGER NOT NULL DEFAULT 0,
  fa_category TEXT,
  fa_theme TEXT,
  fa_species TEXT,
  fa_gender TEXT,
  fa_scrap INTEGER NOT NULL DEFAULT 0,
  fa_lock_comments INTEGER NOT NULL DEFAULT 0,
  fa_folder_ids TEXT NOT NULL DEFAULT '[]',
  work_id INTEGER,
  scheduled_at TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS studio_work_links_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  work_id INTEGER NOT NULL,
  host TEXT NOT NULL,
  post_id INTEGER,
  url TEXT NOT NULL,
  title TEXT NOT NULL,
  kind TEXT NOT NULL,
  created_at TEXT NOT NULL
);
ALTER TABLE studio_references_table ADD COLUMN category_type TEXT;
ALTER TABLE studio_references_table ADD COLUMN category_value TEXT;
ALTER TABLE studio_works_table ADD COLUMN published_urls TEXT NOT NULL DEFAULT '[]';
''';

/// Round 25 additions (schema v22): the manual-works metadata,
/// depicted characters, artist/provider contact fields, feed
/// marks, outgoing artist requests, mainstream characters +
/// relationships, story kinds + chapter blocks, notes/journals
/// and Lore/Wiki entries. See the per-table docs in the models.
///
/// - New columns are nullable or carry a default, so existing
///   rows survive: manual tags/description default to empty,
///   stories `kind` defaults to `'story'`, notes `type` defaults
///   to `'note'`, chapter `blocks` defaults to `'[]'`.
/// - Chapter bodies are backfilled in `onUpgrade` (Dart, after
///   this SQL runs): each non-empty body becomes one text block
///   `[{"type":"text","data":{"text": body}}]`; empty bodies
///   stay `'[]'`. Fresh installs have no chapters to convert.
///
/// Run after `characterStoriesV21Sql` on fresh installs and
/// under `if (from < 22)` on upgrade. v22, not v21: the Stories
/// agent already took v21 for the stories tables above.
const String studioTablesV22Sql = '''
ALTER TABLE studio_manual_published_table ADD COLUMN tags TEXT NOT NULL DEFAULT '[]';
ALTER TABLE studio_manual_published_table ADD COLUMN description TEXT NOT NULL DEFAULT '';
ALTER TABLE studio_manual_published_table ADD COLUMN upload_date TEXT;
ALTER TABLE studio_manual_published_table ADD COLUMN requester_name TEXT;
ALTER TABLE studio_manual_published_table ADD COLUMN requester_contact_id INTEGER;
ALTER TABLE studio_manual_published_table ADD COLUMN publication_links TEXT NOT NULL DEFAULT '[]';
CREATE TABLE IF NOT EXISTS depicted_characters (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  franchise TEXT NOT NULL DEFAULT '',
  image TEXT NOT NULL,
  owner_contact_id INTEGER,
  kind TEXT NOT NULL DEFAULT 'fanart',
  created_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS manual_work_characters (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  manual_id INTEGER NOT NULL,
  character_id INTEGER NOT NULL,
  position INTEGER NOT NULL DEFAULT 0,
  UNIQUE(manual_id, character_id)
);
ALTER TABLE contacts ADD COLUMN is_artist INTEGER NOT NULL DEFAULT 0;
ALTER TABLE contacts ADD COLUMN artist_pages TEXT NOT NULL DEFAULT '[]';
ALTER TABLE contacts ADD COLUMN provider_page TEXT;
ALTER TABLE contacts ADD COLUMN is_self INTEGER NOT NULL DEFAULT 0;
ALTER TABLE contacts ADD COLUMN artist_tag TEXT;
ALTER TABLE contacts ADD COLUMN artist_tag_source TEXT;
ALTER TABLE contacts ADD COLUMN artist_tag_link TEXT;
ALTER TABLE contacts ADD COLUMN character_tags TEXT NOT NULL DEFAULT '[]';
ALTER TABLE studio_materials_table ADD COLUMN provider_contact_id INTEGER;
CREATE TABLE IF NOT EXISTS feed_marks (
  key TEXT PRIMARY KEY,
  favorite INTEGER NOT NULL DEFAULT 0,
  watch_later INTEGER NOT NULL DEFAULT 0,
  read INTEGER NOT NULL DEFAULT 0,
  custom_tags TEXT NOT NULL DEFAULT '[]',
  notes TEXT NOT NULL DEFAULT '',
  title TEXT,
  feed_title TEXT,
  image_url TEXT,
  updated_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS artist_requests (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  artist_contact_id INTEGER NOT NULL,
  description TEXT NOT NULL DEFAULT '',
  tags TEXT NOT NULL DEFAULT '[]',
  "references" TEXT NOT NULL DEFAULT '[]',
  character_ids TEXT NOT NULL DEFAULT '[]',
  agreed_date TEXT,
  status TEXT NOT NULL DEFAULT 'pending',
  delivered_link TEXT,
  delivered_file TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
ALTER TABLE characters_table ADD COLUMN franchise TEXT;
ALTER TABLE characters_table ADD COLUMN source_kind TEXT;
CREATE TABLE IF NOT EXISTS character_relationships (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  character_id INTEGER NOT NULL,
  related_character_id INTEGER NOT NULL,
  relation TEXT NOT NULL DEFAULT 'friend',
  created_at TEXT NOT NULL,
  UNIQUE(character_id, related_character_id)
);
ALTER TABLE character_stories_table ADD COLUMN kind TEXT NOT NULL DEFAULT 'story';
ALTER TABLE character_chapters_table ADD COLUMN blocks TEXT NOT NULL DEFAULT '[]';
ALTER TABLE studio_notes_table ADD COLUMN type TEXT NOT NULL DEFAULT 'note';
ALTER TABLE studio_notes_table ADD COLUMN tags TEXT NOT NULL DEFAULT '[]';
ALTER TABLE studio_notes_table ADD COLUMN images TEXT NOT NULL DEFAULT '[]';
ALTER TABLE studio_notes_table ADD COLUMN blocks TEXT NOT NULL DEFAULT '[]';
ALTER TABLE studio_notes_table ADD COLUMN links TEXT NOT NULL DEFAULT '[]';
ALTER TABLE studio_notes_table ADD COLUMN subtitle TEXT;
ALTER TABLE studio_notes_table ADD COLUMN hero_image TEXT;
ALTER TABLE studio_notes_table ADD COLUMN hero_mode TEXT;
CREATE TABLE IF NOT EXISTS lore_entries (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  title TEXT NOT NULL,
  blocks TEXT NOT NULL DEFAULT '[]',
  linked_entities TEXT NOT NULL DEFAULT '[]',
  source TEXT NOT NULL DEFAULT 'local',
  source_url TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
''';

/// Build 2 additions (schema v23): story and chapter covers,
/// story tags, and the feed category of stories and journals.
///
/// - New columns are nullable or carry a default, so existing
///   rows survive: story/chapter `cover` is null (no cover),
///   story `tags` defaults to `'[]'`, and `category` defaults
///   to `'general'` on stories and journals.
/// - No backfill: old stories and journals keep their dates —
///   their `updated_at` already exists (see the v22 notes), so
///   the feed orders them by it without a migration.
///
/// Run after `studioTablesV22Sql` on fresh installs and under
/// `if (from < 23)` on upgrade.
const String studioTablesV23Sql = '''
ALTER TABLE character_stories_table ADD COLUMN cover TEXT;
ALTER TABLE character_stories_table ADD COLUMN tags TEXT NOT NULL DEFAULT '[]';
ALTER TABLE character_stories_table ADD COLUMN category TEXT NOT NULL DEFAULT 'general';
ALTER TABLE character_chapters_table ADD COLUMN cover TEXT;
ALTER TABLE studio_notes_table ADD COLUMN category TEXT NOT NULL DEFAULT 'general';
''';

/// Phase-2 Part B additions (schema v24): the FurAffinity feed
/// cursors — one highest-known submission id per watched author
/// (`fa_feed_state`, see `FurAffinityFeedRepository`). The feed
/// itself is never stored: only the cursors are, so a refresh
/// can tell new submissions from ones already shown.
///
/// Part C EXTENDS this same block (feed_marks saved/content,
/// custom_wikis) — do not bump the version again for the same
/// build; append to this SQL and the `if (from < 24)` migration
/// below, keeping v24 one coherent migration.
///
/// Run after `studioTablesV23Sql` on fresh installs and under
/// `if (from < 24)` on upgrade.
const String studioTablesV24Sql = '''
CREATE TABLE IF NOT EXISTS fa_feed_state (
  user TEXT PRIMARY KEY,
  last_id INTEGER NOT NULL DEFAULT 0,
  updated_at TEXT NOT NULL
);
ALTER TABLE feed_marks ADD COLUMN saved INTEGER NOT NULL DEFAULT 0;
ALTER TABLE feed_marks ADD COLUMN nsfw INTEGER NOT NULL DEFAULT 0;
ALTER TABLE feed_marks ADD COLUMN content TEXT;
CREATE TABLE IF NOT EXISTS custom_wikis (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  api_url TEXT NOT NULL,
  article_url TEXT NOT NULL,
  supports_extracts INTEGER NOT NULL DEFAULT 1,
  created_at TEXT NOT NULL
);
''';

/// Dedicated build 3, Part 3 additions (schema v25): the
/// per-tag "add to feed" toggle for New Submissions
/// (`tag_feed_settings`, see `TagSubscriptionRepository`).
/// One row per (gallery source identity, subscribed tag):
/// `add_to_feed` is 0 by default — a tag's posts show only in
/// New Submissions until the user turns it on, and only then do
/// they also appear in the main Feeds stream. The row is keyed
/// by identity + tag, not by the follow row, so the toggle
/// survives an unsubscribe + resubscribe; deleting the identity
/// drops its rows (trigger below, same shape as the
/// delete_identity_follows trigger in onCreate).
///
/// Run after `studioTablesV24Sql` on fresh installs and under
/// `if (from < 25)` on upgrade.
const String studioTablesV25Sql = '''
CREATE TABLE IF NOT EXISTS tag_feed_settings (
  identity INTEGER NOT NULL,
  tag TEXT NOT NULL,
  add_to_feed INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (identity, tag)
);
CREATE TRIGGER IF NOT EXISTS delete_identity_tag_feed_settings
AFTER DELETE ON identities_table
BEGIN
  DELETE FROM tag_feed_settings WHERE identity = OLD.id;
END;
''';

/// Fanfics phase 1 additions (schema v26): the imported-fanfic
/// metadata on stories (author, source, external id, rating,
/// word count) and the per-chapter external id + source URL, so
/// an imported Fimfiction fanfic can be updated with only its
/// new chapters (see `lib/studio/data/fanfic.dart`). All columns
/// are nullable: local stories and chapters keep nulls.
///
/// Run after `studioTablesV25Sql` on fresh installs and under
/// `if (from < 26)` on upgrade.
const String studioTablesV26Sql = '''
ALTER TABLE character_stories_table ADD COLUMN author TEXT;
ALTER TABLE character_stories_table ADD COLUMN author_url TEXT;
ALTER TABLE character_stories_table ADD COLUMN source TEXT;
ALTER TABLE character_stories_table ADD COLUMN source_url TEXT;
ALTER TABLE character_stories_table ADD COLUMN external_id TEXT;
ALTER TABLE character_stories_table ADD COLUMN rating TEXT;
ALTER TABLE character_stories_table ADD COLUMN word_count INTEGER;
ALTER TABLE character_chapters_table ADD COLUMN external_id TEXT;
ALTER TABLE character_chapters_table ADD COLUMN source_url TEXT;
CREATE INDEX IF NOT EXISTS character_stories_source_external
  ON character_stories_table (source, external_id);
''';

/// Telegram channels in Feeds additions (schema v27): the
/// user's optional NSFW mark on a feed subscription (`feeds.nsfw`,
/// see `FeedSubscription.nsfw`). Telegram carries no rating
/// signal, so the checkbox at add time is the only mark.
/// Default 0 = unmarked, so every existing feed reads unmarked.
///
/// Run after `studioTablesV26Sql` on fresh installs and under
/// `if (from < 27)` on upgrade.
const String feedsNsfwV27Sql = '''
ALTER TABLE feeds ADD COLUMN nsfw INTEGER NOT NULL DEFAULT 0;
''';

/// Reference thumbnails (schema v28): user-assigned thumbnail
/// image for imported audio/video references.
const String referenceThumbnailV28Sql = '''
ALTER TABLE studio_references_table ADD COLUMN thumbnail_path TEXT;
''';

/// EPUB/PDF character attachments (schema v29): JSON list of
/// attached books per character. Default empty, existing rows
/// survive untouched.
const String characterBooksV29Sql = '''
ALTER TABLE characters_table ADD COLUMN book_attachments TEXT NOT NULL DEFAULT '[]';
''';

/// Character nicknames, reference sheet and Adopt / Fandom
/// Species fields (schema v30, Okami 2026-12-07).
const String characterExtrasV30Sql = '''
ALTER TABLE characters_table ADD COLUMN nicknames TEXT NOT NULL DEFAULT '[]';
ALTER TABLE characters_table ADD COLUMN reference_sheet TEXT;
ALTER TABLE characters_table ADD COLUMN is_adopt_or_fandom_species INTEGER NOT NULL DEFAULT 0;
ALTER TABLE characters_table ADD COLUMN creator_artist TEXT NOT NULL DEFAULT '';
ALTER TABLE characters_table ADD COLUMN creator_artist_url TEXT NOT NULL DEFAULT '';
ALTER TABLE characters_table ADD COLUMN species_url TEXT NOT NULL DEFAULT '';
ALTER TABLE characters_table ADD COLUMN adopt_terms TEXT NOT NULL DEFAULT '';
ALTER TABLE characters_table ADD COLUMN extra_fields TEXT NOT NULL DEFAULT '[]';
''';

/// Roleplay checkbox and role fields (schema v31, Okami
/// 2026-12-08).
const String characterRoleplayV31Sql = '''
ALTER TABLE characters_table ADD COLUMN is_roleplay INTEGER NOT NULL DEFAULT 0;
ALTER TABLE characters_table ADD COLUMN roleplay_skills TEXT NOT NULL DEFAULT '[]';
ALTER TABLE characters_table ADD COLUMN roleplay_currency TEXT NOT NULL DEFAULT '';
ALTER TABLE characters_table ADD COLUMN roleplay_enemies TEXT NOT NULL DEFAULT '';
ALTER TABLE characters_table ADD COLUMN roleplay_allies TEXT NOT NULL DEFAULT '';
ALTER TABLE characters_table ADD COLUMN roleplay_missions TEXT NOT NULL DEFAULT '';
ALTER TABLE characters_table ADD COLUMN roleplay_blocks TEXT NOT NULL DEFAULT '[]';
''';

/// Character columns + NSFW column (schema v32, Okami
/// 2026-12-08).
const String characterColumnsV32Sql = '''
ALTER TABLE characters_table ADD COLUMN appearance TEXT NOT NULL DEFAULT '';
ALTER TABLE characters_table ADD COLUMN history_timeline TEXT NOT NULL DEFAULT '';
ALTER TABLE characters_table ADD COLUMN personality TEXT NOT NULL DEFAULT '';
ALTER TABLE characters_table ADD COLUMN likes_dislikes TEXT NOT NULL DEFAULT '';
ALTER TABLE characters_table ADD COLUMN inventory TEXT NOT NULL DEFAULT '';
ALTER TABLE characters_table ADD COLUMN voice TEXT NOT NULL DEFAULT '';
ALTER TABLE characters_table ADD COLUMN credits_links TEXT NOT NULL DEFAULT '';
ALTER TABLE characters_table ADD COLUMN nsfw_fetishes TEXT NOT NULL DEFAULT '';
ALTER TABLE characters_table ADD COLUMN nsfw_genitals TEXT NOT NULL DEFAULT '';
ALTER TABLE characters_table ADD COLUMN nsfw_lewd_skills TEXT NOT NULL DEFAULT '';
ALTER TABLE characters_table ADD COLUMN nsfw_allowed TEXT NOT NULL DEFAULT '';
ALTER TABLE characters_table ADD COLUMN nsfw_not_allowed TEXT NOT NULL DEFAULT '';
ALTER TABLE characters_table ADD COLUMN is_nsfw INTEGER NOT NULL DEFAULT 0;
ALTER TABLE characters_table ADD COLUMN nsfw_blocks TEXT NOT NULL DEFAULT '[]';
''';

/// Character linked items (schema v34, §115): JSON list of
/// wikis/files/posts/pools/comics linked to a character.
const String characterLinkedItemsV34Sql = '''
ALTER TABLE characters_table ADD COLUMN linked_items TEXT NOT NULL DEFAULT '[]';
''';

/// Creator music/video/writing (schema v35, §143): manual
/// works in every Creator section carry a content type
/// (image/video/music/writing) and an optional hover cover
/// (NoteImage JSON). Existing rows read as image, no cover.
const String manualContentTypeV35Sql = '''
ALTER TABLE studio_manual_published_table ADD COLUMN content_type TEXT NOT NULL DEFAULT 'image';
ALTER TABLE studio_manual_published_table ADD COLUMN cover TEXT;
''';

/// Local rename of a source work (schema v36, §148): sources
/// like Bluesky have no post title, so the imported name can
/// be wrong; the override lives only in the app, keyed by
/// host + post id, independent of its category mark.
const String publishedTitlesV36Sql = '''
CREATE TABLE IF NOT EXISTS studio_published_titles_table (
  host TEXT NOT NULL,
  post_id INTEGER NOT NULL,
  title TEXT NOT NULL,
  PRIMARY KEY (host, post_id)
);
''';

/// Task 5 sections (schema v37, Okami 2026-12-12): material
/// offers, Shop Lists, Services/Subscriptions, Wishlist and
/// Downloads. Manual/local first; shop imports fill same rows.
const String task5V37Sql = '''
CREATE TABLE IF NOT EXISTS studio_material_offers_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT, material_id INTEGER NOT NULL,
  provider TEXT NOT NULL DEFAULT '', price REAL NOT NULL DEFAULT 0,
  currency TEXT NOT NULL DEFAULT 'MXN', link TEXT NOT NULL DEFAULT '',
  image_url TEXT NOT NULL DEFAULT '', nsfw INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL, updated_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS studio_shop_lists_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL,
  work_id INTEGER, created_at TEXT NOT NULL, updated_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS studio_shop_list_items_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT, list_id INTEGER NOT NULL,
  material_id INTEGER, offer_id INTEGER, name TEXT NOT NULL,
  provider TEXT NOT NULL DEFAULT '', price REAL NOT NULL DEFAULT 0,
  currency TEXT NOT NULL DEFAULT 'MXN', quantity INTEGER NOT NULL DEFAULT 1,
  bought INTEGER NOT NULL DEFAULT 0, paid INTEGER NOT NULL DEFAULT 0,
  link TEXT NOT NULL DEFAULT '', created_at TEXT NOT NULL, updated_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS studio_services_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT, scope TEXT NOT NULL DEFAULT 'service',
  name TEXT NOT NULL, provider TEXT NOT NULL DEFAULT '', price REAL NOT NULL DEFAULT 0,
  currency TEXT NOT NULL DEFAULT 'MXN', link TEXT NOT NULL DEFAULT '',
  image_url TEXT NOT NULL DEFAULT '', period TEXT NOT NULL DEFAULT 'none',
  active INTEGER NOT NULL DEFAULT 1, installments_total INTEGER NOT NULL DEFAULT 1,
  installments_paid INTEGER NOT NULL DEFAULT 0, nsfw INTEGER NOT NULL DEFAULT 0,
  notes TEXT NOT NULL DEFAULT '', source_host TEXT NOT NULL DEFAULT '',
  source_post_id INTEGER, created_at TEXT NOT NULL, updated_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS studio_downloads_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT, category TEXT NOT NULL,
  title TEXT NOT NULL, source TEXT NOT NULL DEFAULT '', url TEXT NOT NULL DEFAULT '',
  file_path TEXT NOT NULL DEFAULT '', metadata TEXT NOT NULL DEFAULT '{}',
  nsfw INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL);
''';

/// Task 11 (schema v38, Okami 2026-12-12): notification centre
/// log + Notify-me registry (artists/feeds; tags stay in
/// Subscriptions). studio_tasks_table gains kind/notify/
/// location/external_uid via guarded ALTERs in [_applyTask11].
const String task11V38Sql = '''
CREATE TABLE IF NOT EXISTS notification_log_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT, kind TEXT NOT NULL,
  title TEXT NOT NULL, body TEXT NOT NULL DEFAULT '',
  image_url TEXT NOT NULL DEFAULT '', is_read INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS notify_subscriptions_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT, kind TEXT NOT NULL,
  sub_key TEXT NOT NULL, label TEXT NOT NULL DEFAULT '',
  enabled INTEGER NOT NULL DEFAULT 1, created_at TEXT NOT NULL,
  UNIQUE(kind, sub_key));
''';

/// Task 6 (schema v39, Okami 2026-12-12, §175): Useful Sites
/// tags + free-form category, the Resources catalogue (apps,
/// games, downloads, extensions, mods) and the shared Attach
/// File table (owner kind/id; copied into studio_attachments on
/// Android, linked in place on desktop — mode records which).
/// useful_pages columns go through guarded ALTERs in
/// `_applyTask6`; the new tables are IF NOT EXISTS.
const String task6V39Sql = '''
CREATE TABLE IF NOT EXISTS studio_resources_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT, kind TEXT NOT NULL DEFAULT 'other',
  title TEXT NOT NULL, url TEXT NOT NULL DEFAULT '',
  description TEXT NOT NULL DEFAULT '', category TEXT NOT NULL DEFAULT '',
  tags TEXT NOT NULL DEFAULT '[]', platform TEXT NOT NULL DEFAULT '',
  version TEXT NOT NULL DEFAULT '', author TEXT NOT NULL DEFAULT '',
  license TEXT NOT NULL DEFAULT '', price TEXT NOT NULL DEFAULT '',
  image_url TEXT NOT NULL DEFAULT '', nsfw INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL, updated_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS studio_attachments_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT, owner_kind TEXT NOT NULL,
  owner_id TEXT NOT NULL, name TEXT NOT NULL, path TEXT NOT NULL,
  original_path TEXT NOT NULL DEFAULT '', mode TEXT NOT NULL DEFAULT 'linked',
  size_bytes INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL);
CREATE INDEX IF NOT EXISTS studio_attachments_owner
  ON studio_attachments_table (owner_kind, owner_id);
''';

/// §188–§189 (schema v43, Okami 2026-12-12): event attendees
/// (attendees JSON on studio_tasks_table, guarded ALTER in
/// _applyAttendeesPlaylist) and Playlist — folders that act
/// as playlists plus their song/video items (Gallery posts,
/// local files, imported links).
const String playlistV43Sql = '''
CREATE TABLE IF NOT EXISTS studio_playlists_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL,
  parent_id INTEGER, created_at TEXT NOT NULL, updated_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS studio_playlist_items_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT, folder_id INTEGER,
  title TEXT NOT NULL, media_kind TEXT NOT NULL DEFAULT 'audio',
  source_kind TEXT NOT NULL DEFAULT 'gallery',
  artist TEXT NOT NULL DEFAULT '', source_host TEXT NOT NULL DEFAULT '',
  source_post_id INTEGER, url TEXT NOT NULL DEFAULT '',
  file_path TEXT NOT NULL DEFAULT '',
  thumbnail_url TEXT NOT NULL DEFAULT '',
  nsfw INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL, updated_at TEXT NOT NULL);
CREATE INDEX IF NOT EXISTS studio_playlist_items_folder
  ON studio_playlist_items_table (folder_id);
''';

/// §202–§203 (schema v48, Okami 2026-12-12): purchase
/// history (ranking + note) for Wishlist, Materials and
/// Services, and task Activities (checklist JSON on
/// studio_tasks_table, guarded ALTER in
/// [_applyPurchaseHistoryActivities]).
const String purchaseHistoryV48Sql = '''
CREATE TABLE IF NOT EXISTS studio_purchase_history_table (
  id INTEGER PRIMARY KEY AUTOINCREMENT, scope TEXT NOT NULL,
  kind TEXT NOT NULL DEFAULT '', source_kind TEXT NOT NULL DEFAULT '',
  source_id INTEGER, name TEXT NOT NULL,
  provider TEXT NOT NULL DEFAULT '', price REAL NOT NULL DEFAULT 0,
  currency TEXT NOT NULL DEFAULT 'MXN',
  rating INTEGER NOT NULL DEFAULT 0, note TEXT NOT NULL DEFAULT '',
  purchased_at TEXT NOT NULL, created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL);
CREATE INDEX IF NOT EXISTS studio_purchase_history_scope
  ON studio_purchase_history_table (scope, purchased_at);
''';

@DriftDatabase(
  tables: [
    IdentitiesTable,
    TraitsTable,
    HistoriesTable,
    HistoriesIdentitiesTable,
    FollowsTable,
    FollowsIdentitiesTable,
    TasksTable,
    TasksIdentitiesTable,
    QueryStorageTable,
    FileCacheTable,
  ],
)
class AppDatabase extends $AppDatabase {
  AppDatabase(super.e);

  @override
  int get schemaVersion => 58;

  /// §655: idempotent schema DDL. A desktop database can carry
  /// columns from a partially-applied migration while its
  /// user_version still names an older schema; replaying a bare
  /// ALTER then aborts startup with "duplicate column name"
  /// (category_type on the AppImage). Skip ADD COLUMN when the
  /// column already exists, preserving every existing row.
  Future<void> _applySchemaSql(String sql) async {
    if (!sql.contains('ALTER TABLE')) {
      await customStatement(sql);
      return;
    }
    for (final String raw in sql.split(';')) {
      final String statement = raw.trim();
      if (statement.isEmpty) continue;
      final RegExpMatch? alter = RegExp(
        r'^ALTER TABLE\s+(\w+)\s+ADD COLUMN\s+"?(\w+)"?',
        caseSensitive: false,
      ).firstMatch(statement);
      if (alter != null) {
        final List<QueryRow> columns = await customSelect(
          'PRAGMA table_info(${alter.group(1)})',
        ).get();
        if (columns.isEmpty) continue;
        if (columns.any((row) => row.read<String>('name') == alter.group(2))) {
          continue;
        }
      }
      await customStatement(statement);
    }
  }

  /// §642 (schema v58): Submit multi-upload/series on upload
  /// drafts — items JSON plus publish-immediately and
  /// apply-rating-to-all.
  Future<void> _applyUploadMulti() async {
    final List<QueryRow> columns = await customSelect(
      'PRAGMA table_info(studio_drafts_table)',
    ).get();
    if (columns.isEmpty) return;
    final Set<String> names = {
      for (final QueryRow r in columns) r.read<String>('name'),
    };
    const Map<String, String> additions = {
      'multi_upload': 'INTEGER NOT NULL DEFAULT 0',
      'multi_items': "TEXT NOT NULL DEFAULT ''",
      'publish_immediately': 'INTEGER NOT NULL DEFAULT 1',
      'apply_rating_all': 'INTEGER NOT NULL DEFAULT 1',
    };
    for (final MapEntry<String, String> e in additions.entries) {
      if (!names.contains(e.key)) {
        await customStatement(
          'ALTER TABLE studio_drafts_table ADD COLUMN '
          '${e.key} ${e.value}',
        );
      }
    }
  }

  /// §640 (schema v57): Submit content type + chosen
  /// thumbnail (NoteImage JSON) on upload drafts.
  Future<void> _applyUploadContentType() async {
    final List<QueryRow> columns = await customSelect(
      'PRAGMA table_info(studio_drafts_table)',
    ).get();
    if (columns.isEmpty) return;
    final Set<String> names = {
      for (final QueryRow r in columns) r.read<String>('name'),
    };
    if (!names.contains('content_type')) {
      await customStatement(
        'ALTER TABLE studio_drafts_table ADD COLUMN content_type '
        "TEXT NOT NULL DEFAULT 'artwork'",
      );
    }
    if (!names.contains('thumbnail')) {
      await customStatement(
        'ALTER TABLE studio_drafts_table ADD COLUMN thumbnail '
        "TEXT NOT NULL DEFAULT ''",
      );
    }
    if (!names.contains('tag_mode')) {
      await customStatement(
        'ALTER TABLE studio_drafts_table ADD COLUMN tag_mode '
        "TEXT NOT NULL DEFAULT 'all'",
      );
    }
    if (!names.contains('per_source_tags')) {
      await customStatement(
        'ALTER TABLE studio_drafts_table ADD COLUMN '
        "per_source_tags TEXT NOT NULL DEFAULT '{}'",
      );
    }
  }

  /// §601 (schema v56): custom icon on Useful Sites/Pages
  /// (local file, image URL or post link, NoteImage field).
  /// Null/empty keeps the automatic favicon; preloaded rows
  /// are untouched.
  Future<void> _applyUsefulPageIcon() async {
    final List<QueryRow> columns = await customSelect(
      'PRAGMA table_info(useful_pages)',
    ).get();
    if (columns.isEmpty) return;
    if (!columns.any((row) => row.read<String>('name') == 'icon')) {
      await customStatement(
        'ALTER TABLE useful_pages ADD COLUMN icon '
        "TEXT NOT NULL DEFAULT ''",
      );
    }
  }

  /// §576 (schema v55): Shop List hover image (file / image
  /// URL / post link, NoteImage JSON), assigned on create.
  Future<void> _applyShopListHover() async {
    final List<QueryRow> columns = await customSelect(
      'PRAGMA table_info(studio_shop_lists_table)',
    ).get();
    if (columns.isEmpty) return;
    if (!columns.any((row) => row.read<String>('name') == 'hover')) {
      await customStatement(
        'ALTER TABLE studio_shop_lists_table ADD COLUMN hover '
        "TEXT NOT NULL DEFAULT ''",
      );
    }
  }

  /// §372 (schema v54): Useful Sites / Pages structure —
  /// section kind/name, audience Furry/Brony/General and NSFW
  /// on useful_pages; audience on Resources (Tools land there).
  /// Category/section names stay editable data from Okami's
  /// list; nothing is seeded.
  Future<void> _applyUseful372() async {
    Future<void> add(String table, Map<String, String> additions) async {
      final List<QueryRow> columns = await customSelect(
        'PRAGMA table_info($table)',
      ).get();
      if (columns.isEmpty) return;
      final Set<String> names = {
        for (final QueryRow r in columns) r.read<String>('name'),
      };
      for (final MapEntry<String, String> e in additions.entries) {
        if (!names.contains(e.key)) {
          await customStatement(
            'ALTER TABLE $table ADD COLUMN ${e.key} ${e.value}',
          );
        }
      }
    }

    await add('useful_pages', {
      'section_kind': "TEXT NOT NULL DEFAULT 'pages'",
      'section_name': "TEXT NOT NULL DEFAULT ''",
      'audience': "TEXT NOT NULL DEFAULT 'general'",
      'nsfw': 'INTEGER NOT NULL DEFAULT 0',
    });
    await add('studio_resources_table', {
      'audience': "TEXT NOT NULL DEFAULT 'general'",
    });
  }

  /// §370 (schema v53): Streaming sources (Jellyfin,
  /// Nextcloud/WebDAV, FTP, external embeds, Custom/Dev).
  /// Secret column is local only and blanked in snapshots.
  Future<void> _applyStreamingSources() async {
    await customStatement(
      'CREATE TABLE IF NOT EXISTS multimedia_streaming_sources_table ('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, '
      "kind TEXT NOT NULL DEFAULT 'custom', base_url TEXT NOT NULL DEFAULT '', "
      "username TEXT NOT NULL DEFAULT '', secret TEXT NOT NULL DEFAULT '', "
      "auth_kind TEXT NOT NULL DEFAULT 'none', nsfw INTEGER NOT NULL DEFAULT 0, "
      'created_at TEXT NOT NULL, updated_at TEXT NOT NULL)',
    );
  }

  Future<void> _applyTask11() async {
    await _applySchemaSql(task11V38Sql);
    final List<QueryRow> columns = await customSelect(
      'PRAGMA table_info(studio_tasks_table)',
    ).get();
    if (columns.isEmpty) return;
    final Set<String> names = {
      for (final QueryRow r in columns) r.read<String>('name'),
    };
    const Map<String, String> additions = {
      'kind': "TEXT NOT NULL DEFAULT 'task'",
      'notify': 'INTEGER NOT NULL DEFAULT 0',
      'location': "TEXT NOT NULL DEFAULT ''",
      'external_uid': "TEXT NOT NULL DEFAULT ''",
    };
    for (final MapEntry<String, String> e in additions.entries) {
      if (!names.contains(e.key)) {
        await customStatement(
          'ALTER TABLE studio_tasks_table ADD COLUMN ${e.key} ${e.value}',
        );
      }
    }
  }

  /// §185 (schema v41): event type on studio_tasks_table.
  /// Guarded ALTERs, like task 11.
  Future<void> _applyEventType() async {
    final List<QueryRow> columns = await customSelect(
      'PRAGMA table_info(studio_tasks_table)',
    ).get();
    if (columns.isEmpty) return;
    final Set<String> names = {
      for (final QueryRow r in columns) r.read<String>('name'),
    };
    const Map<String, String> additions = {
      'event_type': "TEXT NOT NULL DEFAULT ''",
      'event_type_custom': "TEXT NOT NULL DEFAULT ''",
      'notification_sound_path': "TEXT NOT NULL DEFAULT ''",
    };
    for (final MapEntry<String, String> e in additions.entries) {
      if (!names.contains(e.key)) {
        await customStatement(
          'ALTER TABLE studio_tasks_table ADD COLUMN ${e.key} ${e.value}',
        );
      }
    }
  }

  /// §187 (schema v42): hover cover + linked app elements
  /// on studio_tasks_table. Guarded ALTERs, like §185.
  Future<void> _applyTaskCoverLinks() async {
    final List<QueryRow> columns = await customSelect(
      'PRAGMA table_info(studio_tasks_table)',
    ).get();
    if (columns.isEmpty) return;
    final Set<String> names = {
      for (final QueryRow r in columns) r.read<String>('name'),
    };
    const Map<String, String> additions = {
      'cover': "TEXT NOT NULL DEFAULT ''",
      'linked_items': "TEXT NOT NULL DEFAULT '[]'",
    };
    for (final MapEntry<String, String> e in additions.entries) {
      if (!names.contains(e.key)) {
        await customStatement(
          'ALTER TABLE studio_tasks_table ADD COLUMN '
          '${e.key} ${e.value}',
        );
      }
    }
  }

  /// §195 (schema v44): Wishlist/Services product images and
  /// service examples (NoteImage JSON lists). Guarded ALTERs.
  Future<void> _applyServiceImages() async {
    final List<QueryRow> columns = await customSelect(
      'PRAGMA table_info(studio_services_table)',
    ).get();
    if (columns.isEmpty) return;
    final Set<String> names = {
      for (final QueryRow r in columns) r.read<String>('name'),
    };
    for (final String column in ['images', 'examples']) {
      if (!names.contains(column)) {
        await customStatement(
          'ALTER TABLE studio_services_table ADD COLUMN $column '
          "TEXT NOT NULL DEFAULT '[]'",
        );
      }
    }
  }

  /// §196 (schema v45): service type + free-text Other on
  /// studio_services_table. Guarded ALTERs.
  Future<void> _applyServiceType() async {
    final List<QueryRow> columns = await customSelect(
      'PRAGMA table_info(studio_services_table)',
    ).get();
    if (columns.isEmpty) return;
    final Set<String> names = {
      for (final QueryRow r in columns) r.read<String>('name'),
    };
    for (final String column in ['service_type', 'custom_service_type']) {
      if (!names.contains(column)) {
        await customStatement(
          'ALTER TABLE studio_services_table ADD COLUMN $column '
          "TEXT NOT NULL DEFAULT ''",
        );
      }
    }
  }

  /// §199 (schema v46): For Me / Gift + gift contact on
  /// studio_services_table. Guarded ALTERs.
  Future<void> _applyServiceGift() async {
    final List<QueryRow> columns = await customSelect(
      'PRAGMA table_info(studio_services_table)',
    ).get();
    if (columns.isEmpty) return;
    final Set<String> names = {
      for (final QueryRow r in columns) r.read<String>('name'),
    };
    const Map<String, String> additions = {
      'gift': 'INTEGER NOT NULL DEFAULT 0',
      'gift_contact_id': 'INTEGER',
      'gift_contact_name': "TEXT NOT NULL DEFAULT ''",
    };
    for (final MapEntry<String, String> e in additions.entries) {
      if (!names.contains(e.key)) {
        await customStatement(
          'ALTER TABLE studio_services_table ADD COLUMN '
          '${e.key} ${e.value}',
        );
      }
    }
  }

  /// §201 (schema v47): Wishlist bought marking + Shop List
  /// cart (list scope/open-closed, cart entry → wishlist
  /// element). Guarded ALTERs.
  Future<void> _applyWishlistShopList() async {
    Future<void> add(String table, Map<String, String> additions) async {
      final List<QueryRow> columns = await customSelect(
        'PRAGMA table_info($table)',
      ).get();
      if (columns.isEmpty) return;
      final Set<String> names = {
        for (final QueryRow r in columns) r.read<String>('name'),
      };
      for (final MapEntry<String, String> e in additions.entries) {
        if (!names.contains(e.key)) {
          await customStatement(
            'ALTER TABLE $table ADD COLUMN ${e.key} ${e.value}',
          );
        }
      }
    }

    await add('studio_services_table', {
      'bought': 'INTEGER NOT NULL DEFAULT 0',
    });
    await add('studio_shop_lists_table', {
      'scope': "TEXT NOT NULL DEFAULT 'creator'",
      'closed': 'INTEGER NOT NULL DEFAULT 0',
    });
    await add('studio_shop_list_items_table', {'service_id': 'INTEGER'});
  }

  /// §202–§203 (schema v48): purchase history table +
  /// task Activities column. Guarded.
  Future<void> _applyPurchaseHistoryActivities() async {
    await _applySchemaSql(purchaseHistoryV48Sql);
    final List<QueryRow> columns = await customSelect(
      'PRAGMA table_info(studio_tasks_table)',
    ).get();
    if (columns.isEmpty) return;
    if (!columns.any((row) => row.read<String>('name') == 'activities')) {
      await customStatement(
        'ALTER TABLE studio_tasks_table ADD COLUMN activities '
        "TEXT NOT NULL DEFAULT '[]'",
      );
    }
  }

  /// §218 (schema v49): Missions / Quests scope on
  /// studio_tasks_table. Guarded ALTER, like §185.
  Future<void> _applyMissionScope() async {
    final List<QueryRow> columns = await customSelect(
      'PRAGMA table_info(studio_tasks_table)',
    ).get();
    if (columns.isEmpty) return;
    if (!columns.any((row) => row.read<String>('name') == 'scope')) {
      await customStatement(
        'ALTER TABLE studio_tasks_table ADD COLUMN scope '
        "TEXT NOT NULL DEFAULT 'tasks'",
      );
    }
  }

  /// §249 (schema v50): Playlist metadata — liked
  /// (favorites), tags JSON and a manual cover file path.
  /// Guarded ALTERs.
  Future<void> _applyPlaylistMetadata() async {
    final List<QueryRow> columns = await customSelect(
      'PRAGMA table_info(studio_playlist_items_table)',
    ).get();
    if (columns.isEmpty) return;
    final Set<String> names = {
      for (final QueryRow r in columns) r.read<String>('name'),
    };
    const Map<String, String> additions = {
      'liked': 'INTEGER NOT NULL DEFAULT 0',
      'tags': "TEXT NOT NULL DEFAULT '[]'",
      'cover_path': "TEXT NOT NULL DEFAULT ''",
    };
    for (final MapEntry<String, String> e in additions.entries) {
      if (!names.contains(e.key)) {
        await customStatement(
          'ALTER TABLE studio_playlist_items_table ADD COLUMN '
          '${e.key} ${e.value}',
        );
      }
    }
  }

  /// §252 (schema v51): Playlist folders belong to the
  /// Audio or Video column (kind on studio_playlists_table;
  /// legacy folders default 'mixed' and show in both).
  Future<void> _applyPlaylistFolderKind() async {
    final List<QueryRow> columns = await customSelect(
      'PRAGMA table_info(studio_playlists_table)',
    ).get();
    if (columns.isEmpty) return;
    if (!columns.any((row) => row.read<String>('name') == 'kind')) {
      await customStatement(
        'ALTER TABLE studio_playlists_table ADD COLUMN kind '
        "TEXT NOT NULL DEFAULT 'mixed'",
      );
    }
  }

  /// §369 (schema v52): Multimedia Watch Later + playback
  /// History on the existing Playlist items. Guarded ALTERs,
  /// so folders, covers and items migrate in place.
  Future<void> _applyMultimediaMarks() async {
    final List<QueryRow> columns = await customSelect(
      'PRAGMA table_info(studio_playlist_items_table)',
    ).get();
    if (columns.isEmpty) return;
    final Set<String> names = {
      for (final QueryRow r in columns) r.read<String>('name'),
    };
    const Map<String, String> additions = {
      'watch_later': 'INTEGER NOT NULL DEFAULT 0',
      'last_played_at': "TEXT NOT NULL DEFAULT ''",
    };
    for (final MapEntry<String, String> e in additions.entries) {
      if (!names.contains(e.key)) {
        await customStatement(
          'ALTER TABLE studio_playlist_items_table ADD COLUMN '
          '${e.key} ${e.value}',
        );
      }
    }
  }

  /// §188–§192 (schema v43): attendees, Playlist tables and
  /// Wishlist product type columns.
  Future<void> _applyAttendeesPlaylist() async {
    await _applySchemaSql(playlistV43Sql);
    final List<QueryRow> serviceColumns = await customSelect(
      'PRAGMA table_info(studio_services_table)',
    ).get();
    if (serviceColumns.isNotEmpty) {
      final Set<String> names = {
        for (final QueryRow r in serviceColumns) r.read<String>('name'),
      };
      for (final String column in [
        'product_format',
        'service_format',
        'custom_period',
      ]) {
        if (!names.contains(column)) {
          await customStatement(
            'ALTER TABLE studio_services_table ADD COLUMN $column '
            "TEXT NOT NULL DEFAULT ''",
          );
        }
      }
    }
    final List<QueryRow> columns = await customSelect(
      'PRAGMA table_info(studio_tasks_table)',
    ).get();
    if (columns.isEmpty) return;
    if (!columns.any((row) => row.read<String>('name') == 'attendees')) {
      await customStatement(
        'ALTER TABLE studio_tasks_table ADD COLUMN attendees '
        "TEXT NOT NULL DEFAULT '[]'",
      );
    }
  }

  Future<void> _applyTask6() async {
    await _applySchemaSql(task6V39Sql);
    final List<QueryRow> columns = await customSelect(
      'PRAGMA table_info(useful_pages)',
    ).get();
    if (columns.isEmpty) return;
    final Set<String> names = {
      for (final QueryRow r in columns) r.read<String>('name'),
    };
    const Map<String, String> additions = {
      'tags': "TEXT NOT NULL DEFAULT '[]'",
      'custom_category': "TEXT NOT NULL DEFAULT ''",
    };
    for (final MapEntry<String, String> e in additions.entries) {
      if (!names.contains(e.key)) {
        await customStatement(
          'ALTER TABLE useful_pages ADD COLUMN ${e.key} ${e.value}',
        );
      }
    }
  }

  /// Task 7 (schema v40): a request can name its commission
  /// platform and the manual external link to it. Guarded
  /// ALTERs, like task 11, so a v39 database (task 6) and a
  /// fresh install both land on the same columns.
  Future<void> _applyTask7() async {
    final List<QueryRow> columns = await customSelect(
      'PRAGMA table_info(studio_works_table)',
    ).get();
    if (columns.isEmpty) return;
    final Set<String> names = {
      for (final QueryRow r in columns) r.read<String>('name'),
    };
    const Map<String, String> additions = {
      'platform': "TEXT NOT NULL DEFAULT ''",
      'external_url': "TEXT NOT NULL DEFAULT ''",
    };
    for (final MapEntry<String, String> e in additions.entries) {
      if (!names.contains(e.key)) {
        await customStatement(
          'ALTER TABLE studio_works_table ADD COLUMN ${e.key} ${e.value}',
        );
      }
    }
  }

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) {
      return m.createAll().then((_) async {
        await _applySchemaSql(charactersTableSql);
        await _applySchemaSql(studioTablesSql);
        await _applySchemaSql(studioTablesV12Sql);
        await _applySchemaSql(studioTablesV13Sql);
        await _applySchemaSql(studioTablesV14Sql);
        await _applySchemaSql(studioTablesV15Sql);
        await _applySchemaSql(studioTablesV16Sql);
        await _applySchemaSql(feedsTablesV16Sql);
        await _applySchemaSql(charactersTableV17Sql);
        await _applySchemaSql(usefulPagesV18Sql);
        await _applySchemaSql(contactsTableV19Sql);
        await _applySchemaSql(worksCharacterV20Sql);
        await _applySchemaSql(characterStoriesV21Sql);
        await _applySchemaSql(studioTablesV22Sql);
        await _applySchemaSql(studioTablesV23Sql);
        await _applySchemaSql(studioTablesV24Sql);
        await _applySchemaSql(studioTablesV25Sql);
        await _applySchemaSql(studioTablesV26Sql);
        await _applySchemaSql(feedsNsfwV27Sql);
        await _applySchemaSql(referenceThumbnailV28Sql);
        await _applySchemaSql(characterBooksV29Sql);
        await _applySchemaSql(characterExtrasV30Sql);
        await _applySchemaSql(characterRoleplayV31Sql);
        await _applySchemaSql(characterColumnsV32Sql);
        await _applySchemaSql(characterLinkedItemsV34Sql);
        await _applySchemaSql(manualContentTypeV35Sql);
        await _applySchemaSql(publishedTitlesV36Sql);
        await _applySchemaSql(task5V37Sql);
        await _applyTask11();
        await _applyTask6();
        await _applyTask7();
        await _applyEventType();
        await _applyTaskCoverLinks();
        await _applyAttendeesPlaylist();
        await _applyServiceImages();
        await _applyServiceType();
        await _applyServiceGift();
        await _applyWishlistShopList();
        await _applyPurchaseHistoryActivities();
        await _applyMissionScope();
        await _applyPlaylistMetadata();
        await _applyPlaylistFolderKind();
        await _applyMultimediaMarks();
        await _applyStreamingSources();
        await _applyUseful372();
        await _applyShopListHover();
        await _applyUsefulPageIcon();
        await _applyUploadContentType();
        await _applyUploadMulti();
        await customStatement('''
              CREATE TRIGGER delete_identity_follows
              AFTER DELETE ON identities_table
              BEGIN
                  DELETE FROM follows_table
                  WHERE id IN (SELECT follow FROM follows_identities_table WHERE identity = OLD.id);
              END;
              CREATE TRIGGER delete_identity_histories
              AFTER DELETE ON identities_table
              BEGIN
                  DELETE FROM histories_table
                  WHERE id IN (SELECT history FROM histories_identities_table WHERE identity = OLD.id);
              END;
              CREATE TRIGGER delete_identity_tasks
              AFTER DELETE ON identities_table
              BEGIN
                  DELETE FROM tasks_table
                  WHERE id IN (SELECT task FROM tasks_identities_table WHERE identity = OLD.id);
              END;
            ''');
      });
    },
    onUpgrade: (m, from, to) async {
      if (from < 4) {
        await customStatement('''
              DELETE FROM identities_table
              WHERE type != 'e621';
              ''');
        await m.alterTable(TableMigration(identitiesTable));
        await m.alterTable(
          TableMigration(
            traitsTable,
            newColumns: [traitsTable.userId, traitsTable.perPage],
          ),
        );
      }
      if (from < 5) {
        await m.alterTable(
          TableMigration(
            traitsTable,
            newColumns: [traitsTable.writeHistory, traitsTable.trimHistory],
          ),
        );
      }
      if (from < 6) {
        final existing = await customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'tasks_table'",
        ).get();
        if (existing.isEmpty) {
          await m.createTable(tasksTable);
          await m.createTable(tasksIdentitiesTable);
          await customStatement('''
                CREATE TRIGGER delete_identity_tasks
                AFTER DELETE ON identities_table
                BEGIN
                    DELETE FROM tasks_table
                    WHERE id IN (SELECT task FROM tasks_identities_table WHERE identity = OLD.id);
                END;
              ''');
        }
      }
      if (from >= 6 && from < 7) {
        await m.addColumn(tasksTable, tasksTable.metadata);
      }
      if (from < 8) {
        await m.createTable(queryStorageTable);
      }
      if (from < 9) {
        await m.createTable(fileCacheTable);
        // createTable does not create indexes, unlike createAll.
        await m.create(fileCacheLookup);
        await m.create(fileCacheTouched);
      }
      if (from < 10) {
        await _applySchemaSql(charactersTableSql);
      }
      if (from < 11) {
        await _applySchemaSql(studioTablesSql);
      }
      if (from < 12) {
        await _applySchemaSql(studioTablesV12Sql);
      }
      if (from < 13) {
        await _applySchemaSql(studioTablesV13Sql);
      }
      if (from < 14) {
        await _applySchemaSql(studioTablesV14Sql);
      }
      if (from < 15) {
        await _applySchemaSql(studioTablesV15Sql);
      }
      if (from < 16) {
        await _applySchemaSql(studioTablesV16Sql);
        await _applySchemaSql(feedsTablesV16Sql);
      }
      if (from < 17) {
        await _applySchemaSql(charactersTableV17Sql);
      }
      if (from < 18) {
        await _applySchemaSql(usefulPagesV18Sql);
      }
      if (from < 19) {
        await _applySchemaSql(contactsTableV19Sql);
      }
      if (from < 20) {
        await _applySchemaSql(worksCharacterV20Sql);
      }
      if (from < 21) {
        await _applySchemaSql(characterStoriesV21Sql);
      }
      if (from < 22) {
        await _applySchemaSql(studioTablesV22Sql);
        // Backfill the chapter blocks: each existing plain-text
        // body becomes a single text block (see the v22 SQL doc
        // above). Empty bodies stay '[]' — a text block with no
        // text is noise, and fromRow synthesizes one from the
        // body anyway when it is read back.
        final List<QueryRow> chapters = await customSelect(
          'SELECT id, body FROM character_chapters_table',
        ).get();
        for (final QueryRow chapter in chapters) {
          final String body = chapter.read<String>('body');
          if (body.isEmpty) continue;
          await customStatement(
            'UPDATE character_chapters_table SET blocks = ? WHERE id = ?',
            [
              jsonEncode([
                {
                  'type': 'text',
                  'data': {'text': body},
                },
              ]),
              chapter.read<int>('id'),
            ],
          );
        }
      }
      if (from < 23) {
        await _applySchemaSql(studioTablesV23Sql);
      }
      if (from < 24) {
        await _applySchemaSql(studioTablesV24Sql);
      }
      if (from < 25) {
        await _applySchemaSql(studioTablesV25Sql);
      }
      if (from < 26) {
        await _applySchemaSql(studioTablesV26Sql);
      }
      if (from < 27) {
        // Guarded: a database that somehow has no feeds table
        // (partial fixtures, a hand-trimmed store) gets the
        // table with the column instead of a failed ALTER.
        final List<QueryRow> columns = await customSelect(
          'PRAGMA table_info(feeds)',
        ).get();
        if (columns.isEmpty) {
          await customStatement('''
CREATE TABLE IF NOT EXISTS feeds (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  url TEXT NOT NULL UNIQUE,
  title TEXT,
  category TEXT NOT NULL DEFAULT 'general',
  nsfw INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL
);
''');
        } else if (!columns.any((row) => row.read<String>('name') == 'nsfw')) {
          await _applySchemaSql(feedsNsfwV27Sql);
        }
      }
      if (from < 58) {
        await _applyUploadMulti();
      }
      if (from < 57) {
        await _applyUploadContentType();
      }
      if (from < 56) {
        await _applyUsefulPageIcon();
      }
      if (from < 55) {
        await _applyShopListHover();
      }
      if (from < 54) {
        await _applyUseful372();
      }
      if (from < 53) {
        await _applyStreamingSources();
      }
      if (from < 52) {
        await _applyMultimediaMarks();
      }
      if (from < 51) {
        await _applyPlaylistFolderKind();
      }
      if (from < 50) {
        await _applyPlaylistMetadata();
      }
      if (from < 49) {
        await _applyMissionScope();
      }
      if (from < 48) {
        await _applyPurchaseHistoryActivities();
      }
      if (from < 47) {
        await _applyWishlistShopList();
      }
      if (from < 46) {
        await _applyServiceGift();
      }
      if (from < 45) {
        await _applyServiceType();
      }
      if (from < 44) {
        await _applyServiceImages();
      }
      if (from < 43) {
        await _applyAttendeesPlaylist();
      }
      if (from < 42) {
        await _applyTaskCoverLinks();
      }
      if (from < 41) {
        await _applyEventType();
      }
      if (from < 39) {
        await _applyTask6();
      }
      if (from < 40) {
        await _applyTask7();
      }
      if (from < 38) {
        await _applyTask11();
      }
      if (from < 37) {
        await _applySchemaSql(task5V37Sql);
      }
      if (from < 36) {
        await _applySchemaSql(publishedTitlesV36Sql);
      }
      if (from < 35) {
        final List<QueryRow> columns = await customSelect(
          'PRAGMA table_info(studio_manual_published_table)',
        ).get();
        if (columns.isNotEmpty &&
            !columns.any((row) => row.read<String>('name') == 'content_type')) {
          await _applySchemaSql(manualContentTypeV35Sql);
        }
      }
      if (from < 34) {
        final List<QueryRow> columns = await customSelect(
          'PRAGMA table_info(characters_table)',
        ).get();
        if (columns.isNotEmpty &&
            !columns.any((row) => row.read<String>('name') == 'linked_items')) {
          await _applySchemaSql(characterLinkedItemsV34Sql);
        }
      }
      if (from < 33) {
        // Clean imported story synopses (HTML/BBCode/entities
        // from EPUB/fanfic metadata). Local stories untouched;
        // updated_at deliberately not changed.
        final List<QueryRow> tables = await customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' "
          "AND name = 'character_stories_table'",
        ).get();
        final List<QueryRow> markColumns = await customSelect(
          'PRAGMA table_info(feed_marks)',
        ).get();
        if (markColumns.isNotEmpty &&
            !markColumns.any((row) => row.read<String>('name') == 'nsfw')) {
          await customStatement(
            'ALTER TABLE feed_marks ADD COLUMN nsfw INTEGER NOT NULL DEFAULT 0',
          );
        }
        if (tables.isNotEmpty) {
          final List<QueryRow> rows = await customSelect(
            'SELECT id, synopsis FROM character_stories_table '
            'WHERE source IS NOT NULL',
          ).get();
          for (final QueryRow row in rows) {
            final String synopsis = row.read<String>('synopsis');
            final String cleaned = cleanImportedDescription(synopsis);
            if (cleaned != synopsis) {
              await customStatement(
                'UPDATE character_stories_table SET synopsis = ? '
                'WHERE id = ?',
                [cleaned, row.read<int>('id')],
              );
            }
          }
        }
      }
      if (from < 32) {
        final List<QueryRow> columns = await customSelect(
          'PRAGMA table_info(characters_table)',
        ).get();
        if (columns.isNotEmpty &&
            !columns.any((row) => row.read<String>('name') == 'is_nsfw')) {
          await _applySchemaSql(characterColumnsV32Sql);
        }
      }
      if (from < 31) {
        final List<QueryRow> columns = await customSelect(
          'PRAGMA table_info(characters_table)',
        ).get();
        if (columns.isNotEmpty &&
            !columns.any((row) => row.read<String>('name') == 'is_roleplay')) {
          await _applySchemaSql(characterRoleplayV31Sql);
        }
      }
      if (from < 30) {
        final List<QueryRow> columns = await customSelect(
          'PRAGMA table_info(characters_table)',
        ).get();
        if (columns.isNotEmpty &&
            !columns.any((row) => row.read<String>('name') == 'nicknames')) {
          await _applySchemaSql(characterExtrasV30Sql);
        }
      }
      if (from < 29) {
        final List<QueryRow> columns = await customSelect(
          'PRAGMA table_info(characters_table)',
        ).get();
        if (columns.isNotEmpty &&
            !columns.any(
              (row) => row.read<String>('name') == 'book_attachments',
            )) {
          await _applySchemaSql(characterBooksV29Sql);
        }
      }
      if (from < 28) {
        final List<QueryRow> columns = await customSelect(
          'PRAGMA table_info(studio_references_table)',
        ).get();
        if (columns.isNotEmpty &&
            !columns.any(
              (row) => row.read<String>('name') == 'thumbnail_path',
            )) {
          await _applySchemaSql(referenceThumbnailV28Sql);
        }
      }
    },
    beforeOpen: (details) => customStatement('PRAGMA foreign_keys = ON'),
  );
}

/// Holds various databases for the app.
class AppStorage {
  const AppStorage({
    required this.preferences,
    required this.temporaryFiles,
    required this.queryCache,
    required this.sqlite,
  });

  final SharedPreferences preferences;
  final String temporaryFiles;
  final CachedQuery queryCache;
  final AppDatabase sqlite;

  Future<void> close() async {
    queryCache.deleteCache();
    await sqlite.close();
  }
}
