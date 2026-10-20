class BackupImportSummary {
  const BackupImportSummary({
    required this.attemptsAdded,
    required this.sessionsAdded,
    required this.notesMerged,
    required this.marksMerged,
  });

  final int attemptsAdded;
  final int sessionsAdded;
  final int notesMerged;
  final int marksMerged;
}

class BackupException implements Exception {
  const BackupException(this.message);

  final String message;

  @override
  String toString() => message;
}
