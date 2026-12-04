import 'dart:io' show Platform;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/net/api.dart';
import 'core/net/session_store.dart';
import 'state/providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);

  final session = SessionStore();
  await session.load();
  await _identifyDevice();

  late final ProviderContainer container;
  final api = Api(session, onSessionEnded: () => container.read(authProvider.notifier).sessionEnded());
  container = ProviderContainer(overrides: [
    sessionStoreProvider.overrideWithValue(session),
    apiProvider.overrideWithValue(api),
  ]);

  runApp(UncontrolledProviderScope(container: container, child: const KinshipApp()));
}

Future<void> _identifyDevice() async {
  final info = DeviceInfoPlugin();
  try {
    if (Platform.isIOS) {
      final i = await info.iosInfo;
      DeviceIdentity.platform = 'ios';
      DeviceIdentity.name = i.name.isNotEmpty ? i.name : i.utsname.machine;
    } else if (Platform.isAndroid) {
      final a = await info.androidInfo;
      DeviceIdentity.platform = 'android';
      DeviceIdentity.name = '${a.manufacturer} ${a.model}';
    }
  } catch (_) {}
}
