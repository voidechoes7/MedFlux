import 'package:flutter/material.dart';

/// Percentage column widths need finite constraints inside horizontal scrolling.
class StudyTableViewport extends StatelessWidget {
 const StudyTableViewport({required this.child,super.key});
 final Widget child;
 @override Widget build(BuildContext context)=>LayoutBuilder(builder:(context,constraints){
  final width=constraints.hasBoundedWidth?constraints.maxWidth:MediaQuery.sizeOf(context).width;
  return SingleChildScrollView(scrollDirection:Axis.horizontal,child:SizedBox(width:width,child:child));
 });
}
