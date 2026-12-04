Future<Map<String,dynamic>?> browserLocation() async => null;
bool get browserLocationAvailable => false;
bool get browserSharingAvailable => false;
Future<String> browserShare(String text, bool image) async => 'unsupported';
Future<void> browserPreparePush(String handle,String publicKey) async {}
Future<String> browserEnablePush(String handle) async => 'unsupported';
Future<void> browserBadge(String handle,int count) async {}
