import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Compact translucent navigation with a restrained, finger-tracked selection.
class GlassDock extends StatefulWidget {
  const GlassDock({required this.destinations,required this.selectedIndex,required this.onSelected,this.lightweight,super.key});
  final List<GlassDestination> destinations;
  final int? selectedIndex;
  final ValueChanged<int> onSelected;
  final bool? lightweight;
  @override State<GlassDock> createState()=>_GlassDockState();
}
class _GlassDockState extends State<GlassDock> {
  static const _height=62.0;
  int? _pointer,_preview;
  double _fraction=.5;
  int _index(double x,double width)=>((x/width).clamp(0,.999999)*widget.destinations.length).floor();
  void _down(PointerDownEvent e,double width){
    if(_pointer!=null) return;
    HapticFeedback.selectionClick();
    setState((){_pointer=e.pointer;_preview=_index(e.localPosition.dx,width);_fraction=(e.localPosition.dx/width).clamp(0,1).toDouble();});
  }
  void _move(PointerMoveEvent e,double width){
    if(e.pointer!=_pointer) return;
    final next=_index(e.localPosition.dx,width),fraction=(e.localPosition.dx/width).clamp(0,1).toDouble();
    if(next!=_preview) HapticFeedback.selectionClick();
    if(next!=_preview||(fraction-_fraction).abs()>.008) setState((){_preview=next;_fraction=fraction;});
  }
  void _up(PointerUpEvent e,double width){
    if(e.pointer!=_pointer) return;
    final inside=e.localPosition.dx>=0&&e.localPosition.dx<=width&&e.localPosition.dy>=0&&e.localPosition.dy<=_height;
    final chosen=inside?_index(e.localPosition.dx,width):null;
    setState((){_pointer=null;_preview=null;});
    if(chosen!=null&&chosen!=widget.selectedIndex) widget.onSelected(chosen);
  }
  @override Widget build(BuildContext context){
    if (widget.lightweight ?? kIsWeb) {
      return _WebDock(destinations: widget.destinations, selectedIndex: widget.selectedIndex, onSelected: widget.onSelected);
    }
    final s=Theme.of(context).colorScheme,dark=s.brightness==Brightness.dark;
    final active=_preview??widget.selectedIndex;
    final duration=MediaQuery.disableAnimationsOf(context)?Duration.zero:Duration(milliseconds:_pointer==null?240:70);
    return Align(alignment:Alignment.bottomCenter,heightFactor:1,child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:480),
      child:Padding(padding:const EdgeInsets.fromLTRB(18,4,18,8),child:DecoratedBox(
        decoration:BoxDecoration(borderRadius:BorderRadius.circular(26),boxShadow:[BoxShadow(color:Colors.black.withValues(alpha:dark ? .22:.08),blurRadius:18,offset:const Offset(0,6))]),
        child:ClipRRect(borderRadius:BorderRadius.circular(26),child:BackdropFilter(filter:ImageFilter.blur(sigmaX:20,sigmaY:20),
          child:DecoratedBox(decoration:BoxDecoration(
            color:s.surface.withValues(alpha:dark ? .76:.73),borderRadius:BorderRadius.circular(26),
            border:Border.all(color:(dark?Colors.white:s.primary).withValues(alpha:dark ? .13:.12),width:.8)),
            child:LayoutBuilder(builder:(context,box){
              final width=box.maxWidth,tab=width/widget.destinations.length;
              return SizedBox(height:_height,child:Listener(behavior:HitTestBehavior.opaque,
                onPointerDown:(e)=>_down(e,width),onPointerMove:(e)=>_move(e,width),onPointerUp:(e)=>_up(e,width),
                onPointerCancel:(e){if(e.pointer==_pointer) setState((){_pointer=null;_preview=null;});},
                child:Stack(children:[
                  if(active!=null) AnimatedPositioned(duration:duration,curve:Curves.easeOutCubic,
                    left:_pointer==null?tab*active+4:(_fraction*width-tab/2+4).clamp(4,width-tab+4).toDouble(),
                    width:tab-8,top:5,bottom:5,child:IgnorePointer(child:DecoratedBox(decoration:BoxDecoration(
                      borderRadius:BorderRadius.circular(21),
                      gradient:LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[s.primary.withValues(alpha:dark ? .16:.12),s.tertiary.withValues(alpha:dark ? .08:.05)]),
                      border:Border.all(color:s.primary.withValues(alpha:.14),width:.7))))),
                  Row(children:[for(var i=0;i<widget.destinations.length;i++) Expanded(child:Semantics(
                    button:true,selected:active==i,label:widget.destinations[i].label,onTap:()=>widget.onSelected(i),
                    child:ExcludeSemantics(child:SizedBox(height:_height,child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
                      Icon(widget.destinations[i].icon,size:22,color:active==i?s.primary:s.onSurfaceVariant),const SizedBox(height:3),
                      Text(widget.destinations[i].label,maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:10,fontWeight:active==i?FontWeight.w700:FontWeight.w500,color:active==i?s.primary:s.onSurfaceVariant)),
                    ])))))]),
                ])));
            })),
        ))))));
  }
}
class GlassDestination {
  const GlassDestination(this.label,this.icon);
  final String label;
  final IconData icon;
}


/// Web navigation uses standard tap/keyboard gestures and an opaque surface.
/// No backdrop readback or pointer-move animation runs while content scrolls.
class _WebDock extends StatelessWidget {
  const _WebDock({required this.destinations, required this.selectedIndex,
    required this.onSelected});
  final List<GlassDestination> destinations;
  final int? selectedIndex;
  final ValueChanged<int> onSelected;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return RepaintBoundary(child: Align(alignment: Alignment.bottomCenter,
      heightFactor: 1, child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(padding: const EdgeInsets.fromLTRB(18, 4, 18, 8),
          child: DecoratedBox(decoration: BoxDecoration(
            color: colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: colors.outlineVariant)),
            child: Row(children: [for (var i = 0; i < destinations.length; i++)
              Expanded(child: Semantics(button: true, selected: selectedIndex == i,
                label: destinations[i].label,
                child: Material(color: selectedIndex == i
                    ? colors.primaryContainer : colors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(24),
                  child: InkWell(borderRadius: BorderRadius.circular(24),
                    onTap: () { if (selectedIndex != i) onSelected(i); },
                    child: ExcludeSemantics(child: SizedBox(height: 62,
                      child: Column(mainAxisAlignment: MainAxisAlignment.center,
                        children: [Icon(destinations[i].icon, size: 22,
                          color: selectedIndex == i ? colors.primary : colors.onSurfaceVariant),
                          const SizedBox(height: 3),
                          Text(destinations[i].label, maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 10,
                              fontWeight: selectedIndex == i ? FontWeight.w700 : FontWeight.w500,
                              color: selectedIndex == i ? colors.primary : colors.onSurfaceVariant)),
                        ]))))))),
            ]))))));
  }
}
