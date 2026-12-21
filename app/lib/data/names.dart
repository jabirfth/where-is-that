/// Rules shared by item and place names.
library;

/// Longest name kept, in characters.
const maxNameLength = 100;

/// Trims [name] and keeps at most [maxNameLength] characters; returns null
/// when nothing is left.
String? cleanName(String? name) {
  final trimmed = name?.trim() ?? '';
  if (trimmed.isEmpty) return null;
  final runes = trimmed.runes;
  if (runes.length <= maxNameLength) return trimmed;
  return String.fromCharCodes(runes.take(maxNameLength)).trimRight();
}

/// True when every word of [queryKey] starts a word of one of [keys].
/// All arguments are search keys.
bool matchesWords(String queryKey, Iterable<String?> keys) {
  final words = queryKey.split(' ').where((w) => w.isNotEmpty);
  return words.every(
    (word) => keys.any(
      (key) => key != null && (key.startsWith(word) || key.contains(' $word')),
    ),
  );
}
