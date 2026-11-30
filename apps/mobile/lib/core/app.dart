import 'package:flutter/material.dart';

enum AppChannel { admin, customer }

class TandoApp extends StatelessWidget {
  const TandoApp({super.key, required this.channel});
  final AppChannel channel;

  @override
  Widget build(BuildContext context) {
    final admin = channel == AppChannel.admin;
    return MaterialApp(
      title: admin ? 'Tân Đô Sales' : 'Tân Đô Order',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: admin ? const Color(0xFF17549C) : const Color(0xFF18764C),
        ),
        useMaterial3: true,
      ),
      home: _FoundationShell(channel: channel),
    );
  }
}

class _FoundationShell extends StatefulWidget {
  const _FoundationShell({required this.channel});
  final AppChannel channel;

  @override
  State<_FoundationShell> createState() => _FoundationShellState();
}

class _FoundationShellState extends State<_FoundationShell> {
  int selected = 0;

  @override
  Widget build(BuildContext context) {
    final admin = widget.channel == AppChannel.admin;
    final tabs = admin
        ? const [
            ('Tổng quan', Icons.dashboard_outlined),
            ('Đơn hàng', Icons.receipt_long_outlined),
            ('Khách hàng', Icons.people_outline),
            ('Sản phẩm', Icons.inventory_2_outlined),
            ('Cài đặt', Icons.settings_outlined),
          ]
        : const [
            ('Trang chủ', Icons.home_outlined),
            ('Sản phẩm', Icons.storefront_outlined),
            ('Đặt nhanh', Icons.shopping_cart_outlined),
            ('Đơn hàng', Icons.receipt_long_outlined),
            ('Tài khoản', Icons.person_outline),
          ];
    return Scaffold(
      appBar: AppBar(title: Text(admin ? 'Tân Đô Sales' : 'Tân Đô Order')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(tabs[selected].$2, size: 48),
              const SizedBox(height: 16),
              Text(tabs[selected].$1, style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 8),
              const Text(
                'Nền tảng LOT 00. Chức năng này sẽ được triển khai theo kế hoạch V1.0.',
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: selected,
        onDestinationSelected: (index) => setState(() => selected = index),
        destinations: [
          for (final tab in tabs)
            NavigationDestination(icon: Icon(tab.$2), label: tab.$1),
        ],
      ),
    );
  }
}
