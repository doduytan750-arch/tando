import 'package:flutter/material.dart';

/// Mount each page only on first visit. Switching keeps controllers, results,
/// scroll position and drafts; hidden pages do not tick or take focus.
class LazyPageStack extends StatefulWidget{
  const LazyPageStack({super.key,required this.index,required this.pages});
  final int index;
  final List<Widget> pages;
  @override
  State<LazyPageStack> createState()=>_LazyPageStackState();
}
class _LazyPageStackState extends State<LazyPageStack>{
  final visited=<int>{};
  @override
  Widget build(BuildContext context){
    visited.add(widget.index);
    return IndexedStack(index:widget.index,children:[
      for(var i=0;i<widget.pages.length;i++)
        visited.contains(i)?TickerMode(enabled:i==widget.index,child:ExcludeFocus(excluding:i!=widget.index,child:widget.pages[i])):
          const SizedBox.shrink(),
    ]);
  }
}
class RetainedTabs extends StatefulWidget{
  const RetainedTabs({super.key,required this.labels,required this.pages});
  final List<String> labels;
  final List<Widget> pages;
  @override
  State<RetainedTabs> createState()=>_RetainedTabsState();
}
class _RetainedTabsState extends State<RetainedTabs> with SingleTickerProviderStateMixin{
  late final controller=TabController(length:widget.labels.length,vsync:this,animationDuration:Duration.zero);
  int selected=0;
  @override
  void dispose(){controller.dispose();super.dispose();}
  @override
  Widget build(BuildContext context)=>Column(children:[
    Material(color:Theme.of(context).scaffoldBackgroundColor,child:TabBar(controller:controller,
      tabs:[for(final label in widget.labels)Tab(text:label)],
      onTap:(index){if(index!=selected)setState(()=>selected=index);})),
    Expanded(child:LazyPageStack(index:selected,pages:widget.pages)),
  ]);
}
