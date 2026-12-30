import 'dart:math' as math;

/// Frequenza d'uso delle tessere (decisione 125): ogni apertura della
/// scheda vale 1 punto e i punti dimezzano ogni [usageHalfLife]. Così
/// "Più usate" mette in cima le tessere usate spesso adesso, non quelle
/// usate tanto molto tempo fa. Sulla tessera si salvano solo il punteggio e
/// la data dell'ultimo uso: il valore di oggi si ricava da questi due.
const usageHalfLife = Duration(days: 30);

/// Punteggio di una tessera al momento [now], dato quello salvato all'ultimo
/// uso [lastUsedAt]. Senza ultimo uso, o con un punteggio non valido, vale 0.
double usageScoreAt(double score, DateTime? lastUsedAt, DateTime now) {
  if (lastUsedAt == null || !score.isFinite || score <= 0) return 0;
  // Orologio del telefono spostato all'indietro: nessun calo, non un aumento.
  final elapsed = now.difference(lastUsedAt).inSeconds;
  if (elapsed <= 0) return score;
  return score * math.pow(0.5, elapsed / usageHalfLife.inSeconds);
}

/// Punteggio da salvare quando la tessera si apre al momento [now].
double usageScoreAfterUse(double score, DateTime? lastUsedAt, DateTime now) =>
    usageScoreAt(score, lastUsedAt, now) + 1;
