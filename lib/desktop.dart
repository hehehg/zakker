import 'dart:io';
import 'package:launch_at_startup/launch_at_startup.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

class _WL with WindowListener { @override void onWindowClose() { windowManager.hide(); } }
class _TL with TrayListener {
  @override void onTrayIconMouseDown() { windowManager.show(); windowManager.focus(); }
  @override void onTrayIconRightMouseDown() { trayManager.popUpContextMenu(); }
  @override void onTrayMenuItemClick(MenuItem m) { if (m.key == 'open') { windowManager.show(); windowManager.focus(); } else { exit(0); } }
}
Future<void> winInit(List<String> args) async {
  await windowManager.ensureInitialized();
  await windowManager.setPreventClose(true);
  windowManager.addListener(_WL());
  await trayManager.setIcon('assets/icon/app.ico');
  await trayManager.setToolTip('ذكّرني');
  await trayManager.setContextMenu(Menu(items: [MenuItem(key: 'open', label: 'فتح'), MenuItem(key: 'exit', label: 'خروج')]));
  trayManager.addListener(_TL());
  launchAtStartup.setup(appName: 'Zakker', appPath: Platform.resolvedExecutable, args: ['--hidden']);
  if (args.contains('--hidden')) { await windowManager.waitUntilReadyToShow(null, () async { await windowManager.hide(); }); }
}

void desktopShow() { windowManager.show(); windowManager.focus(); }
Future<void> desktopAuto(bool v) async { v ? await launchAtStartup.enable() : await launchAtStartup.disable(); }
