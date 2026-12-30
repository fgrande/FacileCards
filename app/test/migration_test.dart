import 'dart:io';

import 'package:drift/native.dart';
import 'package:facilecards/data/database.dart';
import 'package:facilecards/data/migration_backup.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as raw;

/// Prove sullo schema e sulle migrazioni (decisione 88, punto B8): un
/// database nuovo coincide con l'ultimo schema salvato in `fixtures/`, e uno
/// di ogni versione precedente si apre senza perdere niente.
void main() {
  late Directory dir;
  setUp(
    () async =>
        dir = await Directory.systemTemp.createTemp('facilecards_migration'),
  );
  tearDown(() => dir.delete(recursive: true));

  /// Le istruzioni CREATE TABLE di un database, in ordine di nome.
  List<String> tablesOf(raw.Database db) => db
      .select(
        "SELECT sql FROM sqlite_master WHERE type = 'table' "
        "AND name NOT LIKE 'sqlite_%' ORDER BY name",
      )
      .map((r) => r['sql'] as String)
      .toList();

  test(
    'la versione del programma di copia coincide con quella del database',
    () {
      expect(migrationTargetVersion, AppDatabase.currentSchemaVersion);
    },
  );

  test('un database nuovo ha lo schema salvato in fixtures', () async {
    final file = File('${dir.path}/nuovo.sqlite');
    final db = AppDatabase.forTesting(NativeDatabase(file));
    await db.defaultSection();
    await db.close();

    final created = raw.sqlite3.open(file.path);
    addTearDown(created.close);
    final saved = raw.sqlite3.openInMemory();
    addTearDown(saved.close);
    saved.execute(
      File('test/fixtures/schema_v${AppDatabase.currentSchemaVersion}.sql')
          .readAsStringSync(),
    );

    expect(created.userVersion, AppDatabase.currentSchemaVersion);
    expect(saved.userVersion, AppDatabase.currentSchemaVersion);
    expect(tablesOf(created), tablesOf(saved));
  });

  /// Un database della versione 1 (quello della 1.0.0+10) con dati veri.
  File databaseV1() {
    final file = File('${dir.path}/facilecards.sqlite');
    final old = raw.sqlite3.open(file.path);
    old.execute(File('test/fixtures/schema_v1.sql').readAsStringSync());
    old.execute('''
      INSERT INTO sections (id, name, is_default) VALUES ('s1', 'Generale', 1);
      INSERT INTO card_types (id, name, is_generic) VALUES ('generic', 'Generica', 1);
      INSERT INTO cards (id, type_id, name, code, code_format, section_id,
          last_used_at, favorite, notes)
        VALUES ('usata', 'generic', 'Biblioteca', '111', 'code128', 's1',
          1764500000, 1, 'Al piano terra');
      INSERT INTO cards (id, type_id, name, code, code_format, section_id)
        VALUES ('mai', 'generic', 'Palestra', '222', 'qr', 's1');
      INSERT INTO card_images (card_id, side, file_name)
        VALUES ('usata', 'front', 'usata-front.jpg');
      INSERT INTO settings (key, value) VALUES ('listSort', 'lastUsed');
    ''');
    old.close();
    return file;
  }

  test('dalla versione 1: niente si perde, punteggio di partenza', () async {
    final file = databaseV1();
    final db = AppDatabase.forTesting(
      NativeDatabase(file, setup: backupBeforeMigration),
    );
    final cards = {for (final c in await db.select(db.cards).get()) c.id: c};
    final images = await db.select(db.cardImages).get();
    final sort = await db.setting(SettingKeys.listSort);
    await db.close();

    expect(cards.keys.toSet(), {'usata', 'mai'});
    final used = cards['usata']!;
    expect(used.name, 'Biblioteca');
    expect(used.code, '111');
    expect(used.notes, 'Al piano terra');
    expect(used.favorite, isTrue);
    expect(used.lastUsedAt,
        DateTime.fromMillisecondsSinceEpoch(1764500000 * 1000));
    // Già aperta almeno una volta: parte da 1; mai aperta: da 0.
    expect(used.useScore, 1);
    expect(cards['mai']!.useScore, 0);
    expect(cards['mai']!.lastUsedAt, isNull);
    expect(images.single.fileName, 'usata-front.jpg');
    expect(sort, 'lastUsed');

    // Copia di sicurezza della versione 1, ancora apribile con i dati.
    final backup = File('${file.path}.v1.bak');
    expect(backup.existsSync(), isTrue);
    final copy = raw.sqlite3.open(backup.path);
    addTearDown(copy.close);
    expect(copy.userVersion, 1);
    expect(copy.select('SELECT COUNT(*) AS n FROM cards').first['n'], 2);

    // Dopo la migrazione le colonne sono quelle di un database nuovo.
    final migrated = raw.sqlite3.open(file.path);
    addTearDown(migrated.close);
    final saved = raw.sqlite3.openInMemory();
    addTearDown(saved.close);
    saved.execute(File('test/fixtures/schema_v2.sql').readAsStringSync());
    Set<String> columns(raw.Database d, String table) =>
        d.select('PRAGMA table_info($table)').map((r) {
          final dflt = r['dflt_value'];
          return '${r['name']} ${r['type']} ${r['notnull']} $dflt';
        }).toSet();
    expect(migrated.userVersion, 2);
    for (final t in ['cards', 'sections', 'card_types', 'card_images',
        'settings']) {
      expect(columns(migrated, t), columns(saved, t), reason: t);
    }
  });

  test('un database nuovo non fa copie', () async {
    final file = File('${dir.path}/nuovo.sqlite');
    final db = AppDatabase.forTesting(
      NativeDatabase(file, setup: backupBeforeMigration),
    );
    await db.defaultSection();
    await db.close();
    expect(dir.listSync().where((f) => f.path.endsWith('.bak')), isEmpty);
  });
}
