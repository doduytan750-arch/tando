import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tando/core/retained_tabs.dart';

class CounterPage extends StatefulWidget{
  const CounterPage({super.key,required this.label,required this.opened});
  final String label;
  final VoidCallback opened;
  @override
  State<CounterPage> createState()=>_CounterPageState();
}
class _CounterPageState extends State<CounterPage>{
  int count=0;
  @override
  void initState(){super.initState();widget.opened();}
  @override
  Widget build(BuildContext context)=>Column(children:[
    Text('${widget.label}: $count'),
    TextButton(onPressed:()=>setState(()=>count++),child:const Text('Tăng')),
  ]);
}
void main(){
  testWidgets('subtabs mount once, retain state and stay at top',(tester)async{
    int orders=0,sales=0;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:RetainedTabs(labels:const ['Đơn','Doanh số'],pages:[
      CounterPage(label:'Đơn',opened:()=>orders++),
      CounterPage(label:'Doanh số',opened:()=>sales++),
    ]))));
    expect(orders,1);expect(sales,0);
    final top=tester.getTopLeft(find.text('Đơn'));
    await tester.tap(find.text('Tăng'));await tester.pumpAndSettle();
    await tester.tap(find.text('Doanh số'));await tester.pumpAndSettle();
    expect(orders,1);expect(sales,1);
    await tester.tap(find.text('Đơn'));await tester.pumpAndSettle();
    expect(find.text('Đơn: 1'),findsOneWidget);
    expect(tester.getTopLeft(find.text('Đơn')),top);
    await tester.tap(find.text('Doanh số'));await tester.pumpAndSettle();
    expect(sales,1);expect(orders,1);
  });
}
