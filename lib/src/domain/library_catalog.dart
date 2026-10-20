/// Stable local namespaces. Slot zero is the original Step 1 bank; slots 1–3
/// retain the IDs used by existing self-assessment progress and cloud backups.
class LibraryPathway {
  const LibraryPathway(this.id, this.title, this.description, this.symbol);
  final String id;
  final String title;
  final String description;
  final String symbol;
}

class LibrarySource {
  const LibrarySource(this.id, this.title, this.description);
  final String id;
  final String title;
  final String description;
}

enum LibraryPackageAction { coreStep1, assessment, questionBank, form }

class LibraryPackage {
  const LibraryPackage(this.id, this.title, this.group, this.slot, this.action);
  final String id;
  final String title;
  final String group;
  final int slot;
  final LibraryPackageAction action;
  String get sourceTitle => id.startsWith('usmle.uworld.')
      ? 'UWorld' : id.startsWith('usmle.amboss.') ? 'AMBOSS' : 'NBME';
  String get displayName => '$sourceTitle · $title';
  String get contentKind => slot == 0 ? 'step1' : slot <= 3
      ? 'assessment-$slot' : 'library-$slot';
  bool get isAssessment => action == LibraryPackageAction.assessment ||
      action == LibraryPackageAction.form;
}

abstract final class LibraryCatalog {
  static const pathways = <LibraryPathway>[
    LibraryPathway('usmle', 'USMLE', 'United States · Steps 1, 2 CK and 3', 'US'),
  ];
  static const sources = <LibrarySource>[
    LibrarySource('uworld', 'UWorld', 'Steps 1, 2 CK, 3 and self assessments'),
    LibrarySource('amboss', 'AMBOSS', 'Step 1 question bank'),
    LibrarySource('nbme', 'NBME', 'Numbered basic science forms'),
  ];
  static const core = LibrarySource('uworld', 'UWorld',
      'Steps 1, 2 CK, 3 and self assessments');
  static List<LibrarySource> sourcesFor(String pathwayId) =>
      pathwayId == 'usmle' ? sources : const [];

  static final List<LibraryPackage> packages = [
    const LibraryPackage('usmle.uworld.step1', 'Step 1 QBank', 'Step 1', 0, LibraryPackageAction.coreStep1),
    for (var slot = 1; slot <= 3; slot++)
      LibraryPackage('usmle.uworld.step1.sa$slot', 'Self assessment $slot', 'Step 1', slot, LibraryPackageAction.assessment),
    const LibraryPackage('usmle.uworld.step2ck', 'Step 2 CK QBank', 'Step 2 CK', 4, LibraryPackageAction.questionBank),
    for (var number = 1; number <= 3; number++)
      LibraryPackage('usmle.uworld.step2ck.sa$number', 'Self assessment $number', 'Step 2 CK', number + 5, LibraryPackageAction.assessment),
    const LibraryPackage('usmle.uworld.step3', 'Step 3 QBank', 'Step 3', 5, LibraryPackageAction.questionBank),
    for (var number = 1; number <= 2; number++)
      LibraryPackage('usmle.uworld.step3.sa$number', 'Self assessment $number', 'Step 3', number + 8, LibraryPackageAction.assessment),
    const LibraryPackage('usmle.uworld.clinical', 'Clinical QBank', 'Additional', 25, LibraryPackageAction.questionBank),
    const LibraryPackage('usmle.amboss.step1', 'Step 1 QBank', 'Step 1', 11, LibraryPackageAction.questionBank),
    for (var index = 0; index < 13; index++)
      LibraryPackage('usmle.nbme.form${index == 0 ? 21 : index + 22}',
          'Form ${index == 0 ? 21 : index + 22}', 'Step 1', index + 12, LibraryPackageAction.form),
  ];

  static List<LibraryPackage> packagesFor(String pathwayId, String sourceId) {
    if (pathwayId != 'usmle') return const [];
    return switch (sourceId) {
      'uworld' => packages.where((p) => p.id.startsWith('usmle.uworld.')).toList(),
      'amboss' => packages.where((p) => p.id.startsWith('usmle.amboss.')).toList(),
      'nbme' => packages.where((p) => p.id.startsWith('usmle.nbme.')).toList(),
      _ => const [],
    };
  }

  static LibraryPackage? forSlot(int slot) {
    for (final entry in packages) {
      if (entry.slot == slot) return entry;
    }
    return null;
  }
}
