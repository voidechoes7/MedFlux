import 'package:flutter/material.dart';
import 'package:qynx_qbank/src/presentation/qynx_appearance.dart';

class StudySurface extends StatelessWidget {
  const StudySurface({required this.style,required this.child,super.key});
  final StudyStyle style;
  final Widget child;
  @override Widget build(BuildContext context) {
    final s=Theme.of(context).colorScheme;
    if(style==StudyStyle.classic || style==StudyStyle.focus) return child;
    final cyber=style==StudyStyle.cockpit;
    return Container(
      key:ValueKey('study-surface-${style.name}'),
      padding:EdgeInsets.all(cyber?16:14),
      decoration:BoxDecoration(
        color:s.surfaceContainerLowest.withValues(alpha:cyber ? .94 : .82),
        borderRadius:BorderRadius.circular(cyber?8:24),
        border:Border.all(color:s.primary.withValues(alpha:cyber ? .35 : .13)),
        boxShadow:[BoxShadow(color:s.primary.withValues(alpha:cyber ? .07 : .035),blurRadius:cyber?14:28,offset:const Offset(0,6))]),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        if(cyber) Padding(padding:const EdgeInsets.only(bottom:12),child:Row(children:[
          Container(width:5,height:5,color:s.primary),const SizedBox(width:7),
          Text('CLINICAL INPUT',style:TextStyle(fontSize:10,letterSpacing:2,fontWeight:FontWeight.w700,color:s.primary)),
          const SizedBox(width:12),Expanded(child:Divider(color:s.primary.withValues(alpha:.25))),
        ])),child,
      ]),
    );
  }
}

class StudyBackground extends StatelessWidget {
  const StudyBackground({required this.style,required this.child,super.key});
  final StudyStyle style;
  final Widget child;
  @override Widget build(BuildContext context) {
    final s=Theme.of(context).colorScheme;
    return DecoratedBox(decoration:BoxDecoration(
      color:s.surfaceContainerLowest,
      gradient:style==StudyStyle.glass?LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[
        Color.alphaBlend(s.primary.withValues(alpha:.07),s.surfaceContainerLowest),s.surfaceContainerLowest,
        Color.alphaBlend(s.tertiary.withValues(alpha:.06),s.surfaceContainerLowest)]):null),
      child:CustomPaint(painter:style==StudyStyle.cockpit?_Grid(s.primary.withValues(alpha:.055)):null,child:child));
  }
}
class _Grid extends CustomPainter {
  const _Grid(this.color);
  final Color color;
  @override void paint(Canvas canvas,Size size) {
    final p=Paint()..color=color..strokeWidth=.6;
    for(double x=0;x<size.width;x+=28) {canvas.drawLine(Offset(x,0),Offset(x,size.height),p);}
    for(double y=0;y<size.height;y+=28) {canvas.drawLine(Offset(0,y),Offset(size.width,y),p);}
  }
  @override bool shouldRepaint(_Grid old)=>old.color!=color;
}
