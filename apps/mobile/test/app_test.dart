import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tando/core/app.dart';

void main() {
  testWidgets('customer has quick ordering and account destinations', (tester) async {
    await tester.pumpWidget(const TandoApp(channel: AppChannel.customer));
    expect(find.text('Tân Đô Order'), findsOneWidget);
    expect(find.text('Đặt nhanh'), findsOneWidget);
    expect(find.text('Khách hàng'), findsNothing);
    await tester.tap(find.text('Đặt nhanh'));
    await tester.pumpAndSettle();
    expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex, 2);
  });

  testWidgets('admin has CRM and separate navigation', (tester) async {
    await tester.pumpWidget(const TandoApp(channel: AppChannel.admin));
    expect(find.text('Tân Đô Sales'), findsOneWidget);
    expect(find.text('Khách hàng'), findsOneWidget);
    expect(find.text('Đặt nhanh'), findsNothing);
    await tester.tap(find.text('Khách hàng'));
    await tester.pumpAndSettle();
    expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex, 2);
  });
}
