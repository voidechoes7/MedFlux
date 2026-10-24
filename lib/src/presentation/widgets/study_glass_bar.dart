import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Swiping navigates only; it never submits an answer or finishes a test.
class StudyGlassBar extends StatefulWidget {
  const StudyGlassBar({required this.child,this.onPrevious,this.onNext,super.key});
  final Widget child;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  @override State<StudyGlassBar> createState()=>_StudyGlassBarState();
}

class _StudyGlassBarState extends State<StudyGlassBar> {
  double _drag=0;
  @override Widget build(BuildContext context) {
    final s=Theme.of(context).colorScheme;
    final dark=s.brightness==Brightness.dark;
    return SafeArea(top:false,child:Padding(
      padding:const EdgeInsets.fromLTRB(12,5,12,8),
      child:GestureDetector(
        key:const ValueKey('study-glass-swipe'),
        behavior:HitTestBehavior.opaque,
        onHorizontalDragStart:(_)=>setState(()=>_drag=0),
        onHorizontalDragUpdate:(event)=>setState(()=>_drag+=event.delta.dx),
        onHorizontalDragCancel:()=>setState(()=>_drag=0),
        onHorizontalDragEnd:(_) {
          final action=_drag < -56 ? widget.onNext : _drag > 56 ? widget.onPrevious : null;
          setState(()=>_drag=0);
          if(action!=null) { HapticFeedback.selectionClick(); action(); }
        },
        child:AnimatedContainer(
          duration:MediaQuery.disableAnimationsOf(context)?Duration.zero:const Duration(milliseconds:120),
          transform:Matrix4.translationValues((_drag*.08).clamp(-12.0,12.0),0,0),
          decoration:BoxDecoration(borderRadius:BorderRadius.circular(26),boxShadow:[
            BoxShadow(color:s.primary.withValues(alpha:dark ? .12:.07),blurRadius:22,offset:const Offset(0,5))]),
          child:ClipRRect(borderRadius:BorderRadius.circular(26),child:BackdropFilter(
            filter:ImageFilter.blur(sigmaX:24,sigmaY:24),
            child:Container(
              decoration:BoxDecoration(borderRadius:BorderRadius.circular(26),
                color:s.surface.withValues(alpha:dark ? .64:.72),
                gradient:LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[
                  s.primary.withValues(alpha:dark ? .10:.035),Colors.white.withValues(alpha:dark ? .035:.36),s.tertiary.withValues(alpha:.065)]),
                border:Border.all(color:s.primary.withValues(alpha:.22))),
              padding:const EdgeInsets.fromLTRB(5,5,5,7),
              child:Column(mainAxisSize:MainAxisSize.min,children:[
                Semantics(label:'Swipe left for next question or right for previous',child:Padding(
                  padding:const EdgeInsets.only(bottom:4),
                  child:Row(mainAxisAlignment:MainAxisAlignment.center,children:[
                    Icon(Icons.chevron_left_rounded,size:12,color:s.onSurfaceVariant),
                    Container(width:28,height:3,decoration:BoxDecoration(color:s.primary.withValues(alpha:.4),borderRadius:BorderRadius.circular(4))),
                    Icon(Icons.chevron_right_rounded,size:12,color:s.onSurfaceVariant),
                  ]))),
                widget.child,
              ]),
            ))),
        ),
      ),
    ));
  }
}
