import 'package:html/parser.dart' as parser;
import 'package:qynx_qbank/src/data/clinical_reference.dart';
import 'package:qynx_qbank/src/data/offline_study_library.dart';

/// Search locally using whole phrases. The library receives only matched titles.
const caseTerms = <String, String>{
  'pv': 'pressure volume loop|afterload|end systolic volume|preload',
  'shock': 'septic shock|cardiogenic shock|obstructive shock|hypovolemic shock',
  'vq': 'ventilation perfusion|dead space|intrapulmonary shunt',
  'cf': 'cystic fibrosis|cftr|sweat chloride',
  'rta': 'renal tubular acidosis|urine anion gap',
  'abg': 'anion gap|respiratory alkalosis|metabolic acidosis|respiratory acidosis|metabolic alkalosis',
  'nephrotic': 'podocyte|proteinuria|glomerular basement membrane',
  'microcytic': 'iron deficiency|microcytic anemia|ferritin|thalassemia',
  'g6pd': 'g6pd|bite cells|heinz bodies',
  'b12': 'vitamin b12|cobalamin|methylmalonic acid|folate deficiency',
  'cortisol': 'adrenal insufficiency|addison disease|cortisol',
  'thyroid': 'thyrotropin|thyroid stimulating hormone|hypothyroidism|hyperthyroidism',
  'glycogen': 'glycogen storage|von gierke|pompe disease|mcardle disease',
  'otc': 'ornithine transcarbamylase|orotic acid|urea cycle|hyperammonemia',
  'bcell': 'agammaglobulinemia|immunodeficiency|di george syndrome',
  'allergy': 'hypersensitivity|anaphylaxis|immune complex disease',
  'medulla': 'lateral medullary|wallenberg|nucleus ambiguus',
  'cortex': 'middle cerebral artery|anterior cerebral artery|posterior cerebral artery',
  'cycle': 'luteinizing hormone|ovulation|corpus luteum',
  'receptor': 'potency|competitive antagonist|dose response',
  'gram': 'gram positive cocci|staphylococcus|streptococcus',
  'imprinting': 'angelman|prader willi|genomic imprinting',
  'necrosis': 'necrosis|apoptosis',
  'bayes': 'predictive value|likelihood ratio|pretest probability',
  'glycolysis': 'pyruvate kinase|phosphofructokinase',
  'gng': 'pyruvate carboxylase|fructose 1 6 bisphosphatase',
  'pk': 'volume of distribution|loading dose|maintenance dose|half life',
  'pd': 'partial agonist|intrinsic efficacy|ec50',
  'gastrulation': 'gastrulation|primitive streak|germ layers|hirschsprung disease',
  'outflow': 'truncus arteriosus|transposition of the great arteries|cardiac neural crest',
  'limb': 'limb bud|sonic hedgehog|apical ectodermal ridge',
  'psgn': 'subepithelial humps|post streptococcal glomerulonephritis',
  'mpgn': 'double contours|tram track|mpgn',
  'ans': 'muscarinic|nicotinic|sympathetic nervous system',
  'fao': 'beta oxidation|mcad|hypoketotic hypoglycemia',
  'oxphos': 'electron transport chain|atp synthase|uncoupling',
  'complement': 'terminal complement|ch50|membrane attack complex',
  'ppp': 'hexose monophosphate|transketolase|nadph',
  'mtdna': 'heteroplasmy|mitochondrial dna',
  'nephrosis': 'membranous nephropathy|lipiduria',
  'arches': 'pharyngeal arch|pharyngeal pouch|branchial arches',
  'lysosome': 'mannose 6 phosphate|mucolipidosis',
  'pft': 'spirometry|fev1|residual volume|total lung capacity',
  'coag': 'mixing study|factor viii|hemophilia',
  'nmj': 'lambert eaton|myasthenia gravis',
  'repair': 'mismatch repair|excision repair|microsatellite instability',
  'diuresis': 'loop diuretics|thiazide|gitelman|nkcc2',
  'pku': 'phenylalanine hydroxylase|tetrahydrobiopterin',
};

String _fold(String s) => s.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), ' ').trim();

class ReadingMatches {
  const ReadingMatches(this.guides, this.references);
  final List<StudyArticle> guides;
  final List<ReferenceEntry> references;
}

ReadingMatches matchReading(String objective, String explanation,
    List<StudyArticle> guides, List<ReferenceEntry> entries) {
  String plain(String html) {
    final doc = parser.parseFragment(html);
    for (final e in doc.querySelectorAll('script, style')) {
      e.remove();
    }
    return ' ${_fold(doc.nodes.map((n) => n.text).join(' '))} ';
  }
  final primary = plain(objective);
  final secondary = plain(explanation);
  int rank(String term) {
    final token = _fold(term);
    if (token.length < 4 || token.length > 90) return 0;
    final needle = ' $token ';
    if (primary.contains(needle)) return 100 + token.length;
    if (secondary.contains(needle)) return token.length;
    return 0;
  }
  List<T> best<T>(Iterable<T> items, Iterable<String> Function(T) terms) {
    final hits = <(int, T)>[];
    for (final item in items) {
      var score = 0;
      for (final term in terms(item)) {
        final n = rank(term);
        if (n > score) score = n;
      }
      if (score > 0) hits.add((score, item));
    }
    hits.sort((a,b) => b.$1.compareTo(a.$1));
    return hits.take(3).map((h) => h.$2).toList();
  }
  return ReadingMatches(
    best(guides, (g) => [g.title, ...?caseTerms[g.id.replaceFirst('s1-', '')]?.split('|')]),
    best(entries.where((e) => e.language == 'en' &&
        e.collection != ReferenceCollection.genes), (e) => [e.title, ...e.aliases]),
  );
}
