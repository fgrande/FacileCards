import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:facilecards/data/database.dart';
import 'package:facilecards/data/usage.dart';
import 'package:flutter_test/flutter_test.dart';

/// Frequenza d'uso (decisione 125).
void main() {
  final t0 = DateTime(2026, 12, 1, 12);

  group('punteggio', () {
    test('mai usata: zero', () {
      expect(usageScoreAt(0, null, t0), 0);
      expect(usageScoreAt(5, null, t0), 0);
    });

    test('dimezza ogni 30 giorni', () {
      expect(usageScoreAt(8, t0, t0), 8);
      expect(
        usageScoreAt(8, t0, t0.add(const Duration(days: 30))),
        closeTo(4, 1e-9),
      );
      expect(
        usageScoreAt(8, t0, t0.add(const Duration(days: 60))),
        closeTo(2, 1e-9),
      );
    });

    test('orologio spostato indietro: il punteggio non cambia', () {
      expect(usageScoreAt(3, t0, t0.subtract(const Duration(days: 5))), 3);
    });

    test('valori non validi valgono zero', () {
      expect(usageScoreAt(-1, t0, t0), 0);
      expect(usageScoreAt(double.nan, t0, t0), 0);
      expect(usageScoreAt(double.infinity, t0, t0), 0);
    });

    test('ogni apertura aggiunge un punto al valore di oggi', () {
      expect(usageScoreAfterUse(0, null, t0), 1);
      expect(
        usageScoreAfterUse(4, t0, t0.add(const Duration(days: 30))),
        closeTo(3, 1e-9),
      );
    });

    test('usata spesso adesso batte usata tanto tempo fa', () {
      final now = t0.add(const Duration(days: 120));
      // Vecchia: 20 aperture quattro mesi fa. Nuova: 3 aperture questa settimana.
      final old = usageScoreAt(20, t0, now);
      var recent = 0.0;
      DateTime? last;
      for (var d = 3; d >= 1; d--) {
        final at = now.subtract(Duration(days: d));
        recent = usageScoreAfterUse(recent, last, at);
        last = at;
      }
      expect(usageScoreAt(recent, last, now), greaterThan(old));
    });
  });

  group('database', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
    tearDown(() => db.close());

    test('aprire la tessera aggiorna ultimo uso e punteggio', () async {
      final section = await db.defaultSection();
      final id = newId();
      await db
          .into(db.cards)
          .insert(
            CardsCompanion.insert(
              id: Value(id),
              typeId: 'generic',
              name: 'Biblioteca',
              code: '123',
              codeFormat: 'code128',
              sectionId: section.id,
            ),
          );
      Future<Card> card() =>
          (db.select(db.cards)..where((c) => c.id.equals(id))).getSingle();

      expect((await card()).useScore, 0);
      await db.markCardUsed(id, at: t0);
      expect((await card()).useScore, 1);
      expect((await card()).lastUsedAt, t0);
      await db.markCardUsed(id, at: t0.add(const Duration(days: 30)));
      expect((await card()).useScore, closeTo(1.5, 1e-9));
      expect((await card()).lastUsedAt, t0.add(const Duration(days: 30)));
    });

    test('tessera che non c\'è: nessun errore', () async {
      await db.markCardUsed('nessuna', at: t0);
    });
  });
}
