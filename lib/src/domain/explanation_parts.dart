import 'package:html/parser.dart' as parser;

/// Separates the source objective without inventing or rewriting clinical text.
class ExplanationParts {
  ExplanationParts(this.body,this.objective);
  final String body;
  final String? objective;
  factory ExplanationParts.parse(String source) {
    final doc=parser.parseFragment(source);
    final label=RegExp(r'^\s*educational\s+objective\s*:?',caseSensitive:false);
    final candidates=doc.querySelectorAll('p,div,section').where((e)=>label.hasMatch(e.text)).toList();
    if(candidates.isEmpty) return ExplanationParts(source,null);
    final element=candidates.last;
    var content=element.innerHtml.replaceFirst(RegExp(r'(<[^>]+>)*\s*Educational\s+objective\s*:?\s*(</[^>]+>)*',caseSensitive:false),'');
    if(element.text.replaceFirst(label,'').trim().isEmpty && element.nextElementSibling!=null) {
      final next=element.nextElementSibling!;
      content=next.outerHtml; next.remove();
    }
    element.remove();
    return ExplanationParts(doc.nodes.map((n)=>n.outerHtml).join(),content);
  }
}
