import 'offline_store.dart';

OfflineStore? _shared;
OfflineStore deviceStore() => _shared ??= MemoryOfflineStore();
