import 'package:path/path.dart' as p;

enum VideoSource {
  pathoma('Pathoma', 'Pathology by chapter'),
  sketchyMicro('Sketchy Micro', 'Bacteria, viruses, fungi, and parasites'),
  sketchyPharm('Sketchy Pharm', 'Pharmacology by system'),
  boardsBeyond('Boards & Beyond', 'Step 1 systems and foundations'),
  personal('My folders', 'Private collections you name yourself');

  const VideoSource(this.label, this.description);
  final String label;
  final String description;
}

class VideoCatalog {
  /// Topic names are part of the local index contract. Existing manifests
  /// retain their source and section while topics are inferred on read.
  static List<String> topics(VideoSource source, String section) {
    if (section == 'Needs review') return const ['Needs review'];
    return switch (source) {
      VideoSource.pathoma => const ['Lectures', 'Needs review'],
      VideoSource.sketchyMicro => [
          ...?_microTopics[section]?.keys,
          'Needs review',
        ],
      VideoSource.sketchyPharm => [
          ...?_pharmTopics[section],
          'Needs review',
        ],
      VideoSource.boardsBeyond => [
          ...?_boardsTopics[section],
          'Needs review',
        ],
      VideoSource.personal => const ['Videos'],
    };
  }

  static String classifyTopic(VideoSource source, String section,
      String relativePath) {
    if (section == 'Needs review') return 'Needs review';
    if (source == VideoSource.pathoma) return 'Lectures';
    if (source == VideoSource.personal) {
      final folders = relativePath.replaceAll('\\', '/').split('/');
      return folders.length >= 3 ? folders[1] : 'Videos';
    }
    final text = _normalize(relativePath);
    if (source == VideoSource.sketchyMicro) {
      final groups = _microTopics[section];
      if (groups == null) return 'Needs review';
      for (final entry in groups.entries) {
        if (_containsTerm(text, entry.value)) return entry.key;
      }
      return 'Needs review';
    }
    final groups = source == VideoSource.sketchyPharm
        ? _pharmKeywords[section] : _boardsKeywords[section];
    if (groups == null) return 'Needs review';
    for (final entry in groups.entries) {
      if (_containsTerm(text, entry.value)) return entry.key;
    }
    return 'Needs review';
  }

  static String _normalize(String value) =>
      ' ${value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim()} ';

  static bool _containsTerm(String text, List<String> terms) => terms.any(
      (term) => text.contains(_normalize(term)));

  static const _microTopics = <String, Map<String, List<String>>>{
    'Bacteria': {
      'Gram-positive cocci': ['staphylococcus', 'staph', 'streptococcus', 'strep', 'enterococcus'],
      'Gram-positive bacilli': ['bacillus', 'clostridium', 'clostridioides', 'listeria', 'corynebacterium'],
      'Branching filamentous rods': ['actinomyces', 'nocardia'],
      'Gram-negative cocci': ['neisseria', 'moraxella'],
      'Gram-negative enteric bacilli': ['escherichia', 'e coli', 'klebsiella', 'proteus', 'salmonella', 'shigella', 'yersinia enterocolitica', 'enterobacter', 'serratia', 'citrobacter'],
      'Gram-negative respiratory bacilli': ['haemophilus', 'bordetella', 'legionella', 'pseudomonas', 'acinetobacter'],
      'Gram-negative zoonotic bacilli': ['brucella', 'francisella', 'pasteurella', 'yersinia pestis', 'bartonella'],
      'Mycobacteria': ['mycobacterium', 'tuberculosis', 'leprae'],
      'Spirochetes': ['borrelia', 'treponema', 'leptospira'],
      'Gram-indeterminate & atypical': ['chlamydia', 'rickettsia', 'mycoplasma', 'ureaplasma', 'coxiella', 'bacteroides', 'fusobacterium', 'vibrio', 'campylobacter', 'helicobacter', 'gardnerella', 'spirochete'],
    },
    'Viruses': {
      'Positive-sense RNA': ['picornavirus', 'poliovirus', 'coxsackie', 'echovirus', 'rhinovirus', 'hepatitis a', 'hepatitis c', 'hepatitis e', 'flavivirus', 'dengue', 'zika', 'yellow fever', 'west nile', 'coronavirus', 'sars', 'mers', 'rubella', 'togavirus', 'alphavirus', 'norovirus', 'calicivirus', 'astrovirus', 'hiv', 'retrovirus', 'htlv'],
      'Negative-sense RNA': ['influenza', 'orthomyxo', 'paramyxo', 'measles', 'mumps', 'parainfluenza', 'rsv', 'respiratory syncytial', 'rabies', 'rhabdovirus', 'ebola', 'marburg', 'filovirus', 'hantavirus', 'bunya', 'arena', 'lassa'],
      'DNA viruses': ['herpes', 'hsv', 'vzv', 'ebv', 'cmv', 'hhv', 'varicella', 'adenovirus', 'parvovirus', 'polyomavirus', 'jc virus', 'bk virus', 'papilloma', 'hpv', 'poxvirus', 'smallpox', 'molluscum', 'hepatitis b'],
      'Other virology': ['prion', 'virology overview'],
    },
    'Fungi': {
      'Systemic mycoses': ['histoplasma', 'blastomyces', 'coccidioides', 'paracoccidioides'],
      'Cutaneous mycoses': ['sporothrix', 'dermatophyte', 'tinea', 'malassezia'],
      'Opportunistic fungi': ['candida', 'aspergillus', 'cryptococcus', 'mucor', 'rhizopus', 'pneumocystis'],
    },
    'Parasites': {
      'Intestinal protozoa': ['giardia', 'entamoeba', 'cryptosporidium', 'cyclospora', 'isospora', 'cystoisospora', 'balantidium'],
      'CNS protozoa': ['toxoplasma', 'naegleria', 'acanthamoeba'],
      'Blood protozoa': ['plasmodium', 'babesia', 'trypanosoma'],
      'Other tissue protozoa': ['leishmania', 'trichomonas'],
      'Nematodes': ['ascaris', 'enterobius', 'strongyloides', 'hookworm', 'trichinella', 'wuchereria', 'onchocerca', 'necator', 'ancylostoma', 'toxocara', 'loiasis', 'loa loa'],
      'Trematodes & cestodes': ['taenia', 'echinococcus', 'schistosoma', 'clonorchis', 'paragonimus', 'diphyllobothrium', 'fasciola'],
    },
  };

  static const _pharmTopics = <String, List<String>>{
    'Pharmacology foundations': ['Principles & kinetics'],
    'Autonomic drugs': ['Cholinergic', 'Adrenergic', 'Neuromuscular'],
    'Cardiovascular and renal': ['Blood pressure', 'Arrhythmias', 'Heart failure', 'Diuretics', 'Lipids'],
    'Blood and inflammation': ['Anticoagulation', 'Anti-inflammatory', 'Immunomodulators'],
    'Smooth muscle': ['Respiratory', 'Reproductive', 'Ophthalmic'],
    'Gastrointestinal and endocrine': ['Gastrointestinal', 'Diabetes', 'Endocrine'],
    'Neuro and psychiatry': ['Anesthesia', 'Neurology', 'Psychiatry'],
    'Antimicrobials': ['Antibacterials', 'Antivirals', 'Antifungals', 'Antiparasitics'],
    'Antineoplastics': ['Chemotherapy', 'Targeted therapy'],
  };
  static const _pharmKeywords = <String, Map<String, List<String>>>{
    'Autonomic drugs': {'Cholinergic': ['cholin', 'muscarin', 'acetylcholin'], 'Adrenergic': ['adrenerg', 'alpha blocker', 'beta blocker'], 'Neuromuscular': ['neuromuscular']},
    'Cardiovascular and renal': {'Blood pressure': ['antihypertensive', 'ace inhibitor', 'arb', 'calcium channel'], 'Arrhythmias': ['antiarrhythmic', 'arrhythmia'], 'Heart failure': ['heart failure', 'inotrop'], 'Diuretics': ['diuretic'], 'Lipids': ['statin', 'lipid']},
    'Antimicrobials': {'Antibacterials': ['antibiotic', 'penicillin', 'cephalosporin', 'macrolide'], 'Antivirals': ['antiviral'], 'Antifungals': ['antifungal'], 'Antiparasitics': ['antiparasitic']},
  };

  static const _boardsTopics = <String, List<String>>{
    'Cardiology': ['Foundations & physiology', 'ECG & arrhythmias', 'Coronary disease', 'Heart failure & cardiomyopathy', 'Valvular disease', 'Congenital heart disease', 'Vascular disease & blood pressure', 'Cardiac pharmacology'],
    'Anatomy': ['Foundations', 'Regional anatomy', 'Clinical anatomy'],
    'Behavioral science': ['Behavior & development', 'Ethics & communication'],
    'Biochemistry': ['Metabolism', 'Molecular biology', 'Nutrition'],
    'Biostatistics and epidemiology': ['Study design', 'Statistics', 'Epidemiology'],
    'Cell biology': ['Cell structure', 'Cell signaling'],
    'Dermatology': ['Inflammatory', 'Infectious', 'Neoplastic'],
    'Endocrinology': ['Pituitary & thyroid', 'Adrenal', 'Diabetes & metabolism'],
    'Gastroenterology': ['Esophagus & stomach', 'Intestine', 'Liver & pancreas'],
    'Genetics': ['Inheritance', 'Molecular genetics'],
    'Hematology': ['Red cells', 'White cells', 'Coagulation'],
    'Immunology': ['Innate immunity', 'Adaptive immunity', 'Immune disorders'],
    'Infectious disease': ['Bacteria', 'Viruses', 'Fungi & parasites'],
    'Musculoskeletal': ['Bone & joints', 'Muscle & connective tissue'],
    'Neurology': ['Neuroanatomy', 'Neurologic disorders'],
    'Pathology': ['General pathology', 'Organ pathology'],
    'Pharmacology': ['Principles', 'Drug classes'],
    'Physiology': ['Foundations', 'Organ physiology'],
    'Psychiatry': ['Mood & anxiety', 'Psychotic disorders', 'Treatments'],
    'Pulmonology': ['Physiology', 'Obstructive & restrictive', 'Vascular'],
    'Renal': ['Physiology', 'Glomerular', 'Tubular & electrolytes'],
    'Reproductive': ['Female reproductive', 'Male reproductive', 'Pregnancy'],
  };
  static const _boardsKeywords = <String, Map<String, List<String>>>{
    'Cardiology': {
      'ECG & arrhythmias': ['ecg', 'ekg', 'arrhythmia', 'atrial fibrillation', 'heart block', 'tachycardia'],
      'Coronary disease': ['coronary', 'ischemia', 'ischemic', 'myocardial infarction', 'acute coronary'],
      'Heart failure & cardiomyopathy': ['heart failure', 'cardiomyopathy'],
      'Valvular disease': ['valve', 'valvular', 'aortic stenosis', 'mitral'],
      'Congenital heart disease': ['congenital', 'septal defect', 'tetralogy'],
      'Vascular disease & blood pressure': ['hypertension', 'blood pressure', 'aneurysm', 'vascular', 'aorta'],
      'Cardiac pharmacology': ['cardiac drugs', 'antiarrhythmic drugs', 'antihypertensive drugs'],
      'Foundations & physiology': ['cardiac cycle', 'cardiac anatomy', 'heart sounds', 'hemodynamic', 'physiology'],
    },
  };
  static const pathoma = <String>[
    '01 · Growth adaptations and cellular injury',
    '02 · Inflammation and repair',
    '03 · Neoplasia',
    '04 · Hemostasis and related disorders',
    '05 · Red blood cell disorders',
    '06 · White blood cell disorders',
    '07 · Vascular pathology',
    '08 · Cardiac pathology',
    '09 · Respiratory pathology',
    '10 · Gastrointestinal pathology',
    '11 · Exocrine pancreas, gallbladder, and liver',
    '12 · Renal pathology',
    '13 · Female reproductive pathology',
    '14 · Male reproductive pathology',
    '15 · Endocrine pathology',
    '16 · Breast pathology',
    '17 · Central nervous system pathology',
    '18 · Musculoskeletal pathology',
    '19 · Skin pathology',
  ];

  static const micro = <String>[
    'Bacteria',
    'Viruses',
    'Fungi',
    'Parasites',
    'Needs review',
  ];

  static const pharm = <String>[
    'Pharmacology foundations',
    'Autonomic drugs',
    'Cardiovascular and renal',
    'Blood and inflammation',
    'Smooth muscle',
    'Gastrointestinal and endocrine',
    'Neuro and psychiatry',
    'Antimicrobials',
    'Antineoplastics',
    'Needs review',
  ];

  static const boards = <String>[
    'Anatomy', 'Behavioral science', 'Biochemistry',
    'Biostatistics and epidemiology', 'Cardiology', 'Cell biology',
    'Dermatology', 'Endocrinology', 'Gastroenterology', 'Genetics',
    'Hematology', 'Immunology', 'Infectious disease',
    'Musculoskeletal', 'Neurology', 'Pathology', 'Pharmacology',
    'Physiology', 'Psychiatry', 'Pulmonology', 'Renal',
    'Reproductive', 'Needs review',
  ];

  static List<String> sections(VideoSource source) => switch (source) {
        VideoSource.pathoma => [...pathoma, 'Needs review'],
        VideoSource.sketchyMicro => micro,
        VideoSource.sketchyPharm => pharm,
        VideoSource.boardsBeyond => boards,
        VideoSource.personal => const ['Needs review'],
      };

  static String title(String filename) => p.basenameWithoutExtension(filename)
      .replaceAll(RegExp(r'[_]+'), ' ')
      .trim();

  static String classify(VideoSource source, String relativePath) {
    if (source == VideoSource.personal) {
      final folders = relativePath.replaceAll('\\', '/').split('/');
      return folders.length >= 2 && folders.first.isNotEmpty
          ? folders.first : 'Needs review';
    }
    final name = title(p.posix.basename(relativePath));
    final lower = relativePath.toLowerCase().replaceAll(RegExp(r'[_\-]+'), ' ');
    if (source == VideoSource.pathoma) {
      // Filenames such as 21, 81, 101, 1510 map to chapters 2, 8, 10, 15.
      final digits = RegExp(r'^\s*(\d{2,6})(?!\d)').firstMatch(name)?.group(1);
      if (digits != null) {
        final chapter = digits.length >= 3
            ? int.parse(digits.substring(0, 2))
            : int.parse(digits.substring(0, 1));
        if (chapter >= 1 && chapter <= 19) return pathoma[chapter - 1];
      }
    } else if (source == VideoSource.sketchyMicro) {
      for (final section in micro.take(4)) {
        if (lower.contains(section.toLowerCase())) return section;
      }
      if (_contains(lower, _parasites)) return 'Parasites';
      if (_contains(lower, _fungi)) return 'Fungi';
      if (_contains(lower, _viruses)) return 'Viruses';
      if (_contains(lower, _bacteria)) return 'Bacteria';
    } else {
      final sections = source == VideoSource.sketchyPharm ? pharm : boards;
      for (final section in sections.take(sections.length - 1)) {
        if (lower.contains(section.toLowerCase()) ||
            lower.contains(section.split(' and ').first.toLowerCase())) {
          return section;
        }
      }
      if (source == VideoSource.boardsBeyond &&
          _contains(lower, ['heart', 'cardiac', 'ecg', 'ekg', 'arrhythmia',
            'valve', 'vascular', 'hypertension', 'myocardial', 'coronary'])) {
        return 'Cardiology';
      }
    }
    return 'Needs review';
  }

  static bool _contains(String text, List<String> terms) =>
      terms.any((term) => text.contains(term));

  static const _parasites = <String>[
    'plasmodium', 'toxoplasma', 'giardia', 'trypanosoma', 'leishmania',
    'trichomonas', 'entamoeba', 'cryptosporidium', 'babesia', 'taenia',
    'echinococcus', 'schistosoma', 'ascaris', 'enterobius', 'strongyloides',
    'hookworm', 'trichinella', 'wuchereria', 'onchocerca', 'clonorchis',
    'paragonimus', 'diphyllobothrium', 'necator', 'ancylostoma',
  ];
  static const _fungi = <String>[
    'candida', 'aspergillus', 'cryptococcus', 'histoplasma', 'blastomyces',
    'coccidioides', 'mucor', 'rhizopus', 'pneumocystis', 'sporothrix',
    'dermatophyte', 'malassezia', 'tinea',
  ];
  static const _viruses = <String>[
    'virus', 'hiv', 'hsv', 'vzv', 'ebv', 'cmv', 'hhv', 'hpv', 'hepatitis',
    'adenovirus', 'parvovirus', 'polyomavirus', 'papillomavirus',
    'coronavirus', 'influenza', 'rhinovirus', 'rotavirus', 'norovirus',
    'poliovirus', 'coxsackie', 'measles', 'mumps', 'rubella', 'rabies',
    'ebola', 'dengue', 'zika', 'yellow fever', 'smallpox', 'herpes',
  ];
  static const _bacteria = <String>[
    'staphylococcus', 'staph ', 'streptococcus', 'strep ', 'enterococcus',
    'bacillus', 'clostridium', 'c difficile', 'listeria', 'corynebacterium',
    'mycobacterium', 'neisseria', 'moraxella', 'haemophilus', 'bordetella',
    'legionella', 'pseudomonas', 'escherichia', 'e coli', 'klebsiella',
    'proteus', 'salmonella', 'shigella', 'yersinia', 'vibrio', 'campylobacter',
    'helicobacter', 'bacteroides', 'fusobacterium', 'actinomyces',
    'nocardia', 'borrelia', 'treponema', 'leptospira', 'chlamydia',
    'rickettsia', 'mycoplasma', 'ureaplasma', 'bartonella', 'brucella',
    'francisella', 'pasteurella', 'gardnerella', 'acinetobacter',
  ];
}
