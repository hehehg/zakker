import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:adhan/adhan.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:launch_at_startup/launch_at_startup.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';
import 'package:hijri/hijri_calendar.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzd;
import 'package:timezone/timezone.dart' as tz;
import 'firebase_options.dart';

const green = Color(0xFF0B6B4F), gold = Color(0xFFC9A24B);
const offsetsAll = {0: 'وقت المهمة', 5: 'قبلها 5 د', 15: 'قبلها 15 د', 30: 'قبلها 30 د', 60: 'قبلها ساعة', 1440: 'قبلها يوم'};
const repeats = ['مرة واحدة', 'يوميًا', 'أسبوعيًا', 'أيام محددة', 'كل عدد أيام', 'هجري سنويًا', 'هجري شهريًا', 'رمضان (عدّاد)', 'كل عدد ساعات', 'أوقات متعددة'];
const hMonths = ['محرم', 'صفر', 'ربيع الأول', 'ربيع الآخر', 'جمادى الأولى', 'جمادى الآخرة', 'رجب', 'شعبان', 'رمضان', 'شوال', 'ذو القعدة', 'ذو الحجة'];
const wd = ['الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
HijriCalendar hj(DateTime d) => HijriCalendar.fromDate(d.add(Duration(days: store.hOff)));
String hs(DateTime d) { final h = hj(d); return '${h.hDay}/${h.hMonth}/${h.hYear} هـ'; }
String _body(T t, String? b, int o) { final s = b ?? (o == 0 ? 'حان موعد التذكير' : offsetsAll[o]!); return t.quote.isEmpty ? s : '${t.quote} • $s'; }

// مواعيد التذكير حسب نوع التكرار (rep) خلال فترة قادمة
List<(DateTime, String?)> occ(T t, DateTime from, int days) {
  final due = DateTime.fromMillisecondsSinceEpoch(t.due), out = <(DateTime, String?)>[];
  if (t.rep == 0) return [(due, null)];
  if (t.rep >= 8) {
    final sl = <int>[];
    if (t.rep == 8) { for (var m = due.hour * 60 + due.minute; m <= t.eh * 60 + 59 && m < 1440; m += t.n * 60) { sl.add(m); } }
    else { for (final x in t.times.split(RegExp(r'[,،\s]+'))) { final q = x.split(':'); final hh = q.length == 2 ? int.tryParse(q[0]) : null, mm = q.length == 2 ? int.tryParse(q[1]) : null; if (hh != null && mm != null && hh < 24 && mm < 60) sl.add(hh * 60 + mm); } sl.sort(); }
    for (var i = 0; i < days; i++) { for (final m in sl) { out.add((DateTime(from.year, from.month, from.day + i, m ~/ 60, m % 60), null)); } }
    return out;
  }
  final d0 = DateTime.utc(due.year, due.month, due.day);
  for (var i = 0; i < days; i++) {
    final d = DateTime(from.year, from.month, from.day + i, due.hour, due.minute), h = hj(d);
    String? b; var ok = false;
    if (t.rep == 1) ok = true;
    else if (t.rep == 2) ok = d.weekday == due.weekday;
    else if (t.rep == 3) ok = t.days.contains(d.weekday);
    else if (t.rep == 4) ok = DateTime.utc(d.year, d.month, d.day).difference(d0).inDays % t.n == 0;
    else if (t.rep == 5) ok = h.hMonth == t.hm && t.hd.contains(h.hDay);
    else if (t.rep == 6) ok = t.hd.contains(h.hDay);
    else if (h.hMonth == 9) { ok = true; b = 'اليوم ${h.hDay} من رمضان — باقي ${30 - h.hDay} يومًا'; }
    else {
      var x = 1;
      while (x < 400 && hj(d.add(Duration(days: x))).hMonth != 9) { x++; }
      if (x <= 30) { ok = true; b = 'باقي $x يومًا على رمضان'; }
    }
    if (ok) out.add((d, b));
  }
  return out;
}

T tp(int i, String t, String note, String q, int h, int m, int rep, {List<int>? days, int n = 2, int hm = 1, List<int>? hd, int cat = 1}) {
  final x = DateTime.now();
  return T(500000000 + i, t, note, DateTime(x.year, x.month, x.day, h, m).millisecondsSinceEpoch, [0], rep, false, false, 1)
    ..on = false..quote = q..days = days ?? []..n = n..hm = hm..hd = hd ?? []..cat = cat;
}

List<T> templates() => [
  tp(0, 'شرب الماء', 'الكمية: 250 مل (عدّلها حسب حاجتك)', 'جسمك يشكرك.. اشرب الآن 💧', 10, 0, 1, cat: 5),
  tp(1, 'تناول الطعام', 'وجبة متوازنة في موعدها', 'بسم الله.. وكُلْ مما يليك 🍽️', 13, 0, 1, cat: 5),
  tp(2, 'أخذ الدواء', 'اسم الدواء: ...   الجرعة: ...', 'التزامك بدوائك خطوة نحو العافية 💊', 9, 0, 1, cat: 5),
  tp(3, 'صيام الاثنين والخميس', 'يذكّرك مساء الأحد والأربعاء لنية صيام الغد', 'تُعرَض الأعمال الاثنين والخميس.. فأحبُّ أن يُعرَض عملي وأنا صائم 🤍', 21, 0, 3, days: [7, 3]),
  tp(4, 'صيام الأيام البيض', 'يذكّرك مساء 12 و13 و14 هجري لصيام 13 و14 و15. عدّل الأيام الهجرية لو احتجت', 'صيام ثلاثة أيام من كل شهر كصيام الدهر 🌕', 21, 0, 6, hd: [12, 13, 14]),
  tp(5, 'صيام داود (يوم وإفطار يوم)', 'يذكّرك مساء اليوم السابق لكل يوم صيام. عدّل تاريخ التذكير ليوافق أول مساء لك', 'أحبُّ الصيام إلى الله صيام داود 🌙', 21, 0, 4, n: 2),
  tp(6, 'صيام يوم وإفطار يومين', 'يوم صيام ثم يومان إفطار. عدّل تاريخ البداية', 'خطوة ثابتة خير من اندفاعة منقطعة 🌿', 21, 0, 4, n: 3),
  tp(7, 'صيام عاشوراء (10 محرم)', 'قال ﷺ: «صيام يوم عاشوراء أحتسب على الله أن يكفّر السنة التي قبله» رواه مسلم', 'يومٌ يكفّر سنة ماضية ✨', 21, 0, 5, hm: 1, hd: [9]),
  tp(8, 'صيام تاسوعاء (9 محرم)', 'تذكير مساء 8 محرم لصيام التاسع مع العاشر', 'لئن بقيتُ إلى قابل لأصومنّ التاسع 🌙', 21, 0, 5, hm: 1, hd: [8]),
  tp(9, 'صيام يوم عرفة (9 ذو الحجة)', 'قال ﷺ: «أحتسب على الله أن يكفّر السنة التي قبله والسنة التي بعده» رواه مسلم (لغير الحاج)', 'يوم المغفرة.. لا تفوّته ✨', 21, 0, 5, hm: 12, hd: [8]),
  tp(10, 'رمضان', 'عدّاد تنازلي لرمضان، وأيام الشهر المتبقية أثناءه', 'رمضان فرصة العمر.. استعدّ 🌙', 9, 0, 7),
  tp(11, 'قيام الليل', 'ركعتان خفيفتان تكفي.. المهم الاستمرار', 'قُم.. ففي الليل ساعة إجابة 🌙', 3, 30, 1),
  tp(12, 'السنن الرواتب (12 ركعة)', 'قال ﷺ: «ما من عبد مسلم يصلي لله كل يوم ثنتي عشرة ركعة تطوعًا غير فريضة إلا بنى الله له بيتًا في الجنة» رواه مسلم. الركعات: 2 قبل الفجر، 4 قبل الظهر و2 بعدها، 2 بعد المغرب، 2 بعد العشاء', 'اثنتا عشرة ركعة.. وبيتٌ لك في الجنة 🏡', 6, 0, 1),
];
const cats = ['عام', 'عبادة', 'عمل', 'دراسة', 'أسرة', 'صحة'];
const pris = ['عادية', 'مهمة', 'عاجلة'];
const List<Color?> priColors = [null, Colors.orange, Colors.red];
const cities = {'الإسماعيلية': [30.5965, 32.2715], 'القاهرة': [30.0444, 31.2357], 'الإسكندرية': [31.2001, 29.9187], 'مكة': [21.4225, 39.8262], 'المدينة': [24.4686, 39.6142]};
const sounds = {'': 'صوت النظام', 'adhan_time': 'حان وقت الصلاة', 'salawat': 'اللهم صل على نبينا محمد', 'takbeer': 'الله أكبر', 'subhanallah': 'سبحان الله', 'yahayy': 'يا حي يا قيوم', 'humhama': 'همهمة', 'cough': 'كحة'};
const sndExt = {'adhan_time': 'wav', 'salawat': 'wav', 'takbeer': 'mp3', 'subhanallah': 'mp3', 'yahayy': 'mp3', 'humhama': 'mp3', 'cough': 'wav'};
const methods = [CalculationMethod.egyptian, CalculationMethod.umm_al_qura, CalculationMethod.muslim_world_league, CalculationMethod.karachi, CalculationMethod.north_america];
const mNames = ['الهيئة المصرية', 'أم القرى', 'رابطة العالم الإسلامي', 'كراتشي', 'أمريكا الشمالية'];
const pNames = ['الفجر', 'الظهر', 'العصر', 'المغرب', 'العشاء'];
final navKey = GlobalKey<NavigatorState>();
AudioPlayer? _ap;
Future<void> playSnd(String k, {bool loop = false}) async {
  if (k.isEmpty) return;
  _ap ??= AudioPlayer(); await _ap!.stop(); await _ap!.setReleaseMode(loop ? ReleaseMode.loop : ReleaseMode.release);
  await _ap!.play(AssetSource('sounds/$k.${sndExt[k]}'));
}
void showAlarm(T t, int nid) => navKey.currentState?.push(MaterialPageRoute(fullscreenDialog: true, builder: (_) => AlarmScreen(t, nid)));
NotificationDetails nd(bool alarm, [String snd = '']) {
  final s = snd.isEmpty ? null : RawResourceAndroidNotificationSound(snd);
  return NotificationDetails(android: alarm
    ? AndroidNotificationDetails('alarm_$snd', 'منبهات', importance: Importance.max, priority: Priority.max, category: AndroidNotificationCategory.alarm, fullScreenIntent: true, audioAttributesUsage: AudioAttributesUsage.alarm, additionalFlags: Int32List.fromList([4]), sound: s, ongoing: true, autoCancel: false)
    : AndroidNotificationDetails('tasks_$snd', 'تذكير المهمات', importance: Importance.max, priority: Priority.high, sound: s));
}

class T {
  int id, due, rep, upd, cat = 0, pri = 0, n = 2, hm = 1, eh = 22; String title, note, quote = '', snd = '', times = ''; List<int> offs, days = [], hd = []; bool done, del, alarm = false, on = true;
  T(this.id, this.title, this.note, this.due, this.offs, this.rep, this.done, this.del, this.upd);
  Map<String, dynamic> toJson() => {'id': id, 'title': title, 'note': note, 'due': due, 'offs': offs, 'rep': rep, 'done': done, 'del': del, 'upd': upd, 'cat': cat, 'pri': pri, 'alarm': alarm, 'on': on, 'quote': quote, 'days': days, 'n': n, 'hm': hm, 'hd': hd, 'snd': snd, 'eh': eh, 'times': times};
  factory T.fromJson(Map<String, dynamic> j) => T(j['id'], j['title'], j['note'] ?? '', j['due'], List<int>.from(j['offs']), j['rep'], j['done'], j['del'] ?? false, j['upd'])..cat = j['cat'] ?? 0..pri = j['pri'] ?? 0..alarm = j['alarm'] ?? false..on = j['on'] ?? true..quote = j['quote'] ?? ''..days = List<int>.from(j['days'] ?? [])..n = j['n'] ?? 2..hm = j['hm'] ?? 1..hd = List<int>.from(j['hd'] ?? [])..snd = j['snd'] ?? ''..eh = j['eh'] ?? 22..times = j['times'] ?? '';
}

class Store extends ChangeNotifier {
  List<T> tasks = []; bool syncOn = true, fb = false, dark = false, salawat = true; String? status; String city = 'الإسماعيلية'; int filter = -1, hOff = 0, pm = 0, asr = 0, sH = 1; List<int> adj = [0, 0, 0, 0, 0]; String prayerSnd = 'adhan_time', salawatSnd = 'salawat'; bool autoStart = false, _busy = false, _again = false;
  late SharedPreferences sp;
  final np = FlutterLocalNotificationsPlugin();

  Future<void> init() async {
    sp = await SharedPreferences.getInstance();
    syncOn = sp.getBool('sync') ?? true; dark = sp.getBool('dark') ?? false; salawat = sp.getBool('sal') ?? true; city = sp.getString('city') ?? city; hOff = sp.getInt('hoff') ?? 0; pm = sp.getInt('pm') ?? 0; asr = sp.getInt('asr') ?? 0; sH = sp.getInt('sh') ?? 1; prayerSnd = sp.getString('psnd') ?? 'adhan_time'; salawatSnd = sp.getString('ssnd') ?? 'salawat'; autoStart = sp.getBool('auto') ?? false;
    final ad = (sp.getString('adj') ?? '0,0,0,0,0').split(','); if (ad.length == 5) adj = ad.map((e) => int.tryParse(e) ?? 0).toList();
    tasks = (jsonDecode(sp.getString('tasks') ?? '[]') as List).map((e) => T.fromJson(e)).toList();
    if (!(sp.getBool('seeded') ?? false)) { tasks.addAll(templates()); sp.setBool('seeded', true); sp.setString('tasks', jsonEncode(tasks.map((e) => e.toJson()).toList())); }
    try { await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform); fb = true; } catch (_) {}
    tzd.initializeTimeZones();
    try { tz.setLocalLocation(tz.getLocation(await FlutterTimezone.getLocalTimezone())); } catch (_) {}
    await np.initialize(onDidReceiveNotificationResponse: (r) => _open(r.payload), const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      windows: WindowsInitializationSettings(appName: 'ذكّرني', appUserModelId: 'com.zakker.app', guid: 'b1f0c1de-4a53-4a6e-9a1d-5a1f3d0c7e11')));
    if (Platform.isAndroid) {
      final a = np.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      await a?.requestNotificationsPermission(); await a?.requestExactAlarmsPermission();
    }
    await schedule();
    Timer.periodic(const Duration(seconds: 30), (_) => _tick());
    if (Platform.isAndroid) np.getNotificationAppLaunchDetails().then((d) { if (d?.didNotificationLaunchApp ?? false) Future.delayed(const Duration(seconds: 1), () => _open(d!.notificationResponse?.payload)); });
    sync();
  }

  void _save() { sp.setString('tasks', jsonEncode(tasks.map((e) => e.toJson()).toList())); notifyListeners(); }
  List<T> get live => tasks.where((t) => !t.del).toList()..sort((a, b) => a.due.compareTo(b.due));

  Future<void> upsert(T t) async {
    t.upd = DateTime.now().millisecondsSinceEpoch;
    final i = tasks.indexWhere((e) => e.id == t.id);
    i < 0 ? tasks.add(t) : tasks[i] = t;
    _save(); await schedule(); sync();
  }

  // أندرويد: إشعارات مجدولة (تعمل والتطبيق مقفول). ويندوز: فحص دوري أثناء تشغيل التطبيق.
  Future<void> schedule() async {
    if (_busy) { _again = true; return; }
    _busy = true;
    try { do { _again = false; await _schedule(); } while (_again); } finally { _busy = false; }
  }

  void save2() { sp.setInt('pm', pm); sp.setInt('asr', asr); sp.setInt('sh', sH); sp.setString('adj', adj.join(',')); sp.setString('psnd', prayerSnd); sp.setString('ssnd', salawatSnd); sp.setBool('auto', autoStart); notifyListeners(); schedule(); }
  Future<void> setAuto(bool v) async { autoStart = v; v ? await launchAtStartup.enable() : await launchAtStartup.disable(); save2(); }
  String _asnd(int id) => id >= 1700000000 ? salawatSnd : id < 1500000100 ? prayerSnd : '';
  void _open(String? pl) {
    final x = (pl ?? '').split('|'); if (x.length != 2) return;
    final l = tasks.where((e) => '${e.id}' == x[0]).toList(); if (l.isNotEmpty) showAlarm(l.first, int.tryParse(x[1]) ?? 0);
  }
  void fireWin(T t, int nid, String body) {
    if (t.alarm) { windowManager.show(); windowManager.focus(); showAlarm(t, nid); } else { np.show(nid, t.title, body, null); playSnd(t.snd); }
  }
  Future<void> snooze(T t, int nid, int m) async {
    await np.cancel(nid);
    if (Platform.isAndroid) {
      await np.zonedSchedule(nid, t.title, t.quote.isEmpty ? 'تذكير مؤجّل' : t.quote, tz.TZDateTime.now(tz.local).add(Duration(minutes: m)), nd(true, t.snd),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle, payload: '${t.id}|$nid');
    } else { Timer(Duration(minutes: m), () => fireWin(t, nid, 'تذكير مؤجّل')); }
  }

  Future<void> _schedule() async {
    if (!Platform.isAndroid) return;
    await np.cancelAll();
    for (final e in auto()) {
      await np.zonedSchedule(e.$1, e.$3, e.$4, tz.TZDateTime.from(e.$2, tz.local), nd(false, _asnd(e.$1)),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle);
    }
    final now = DateTime.now(); var cnt = 0;
    for (final t in tasks.where((t) => !t.del && !t.done && t.on)) {
      final os = occ(t, now, t.rep >= 8 ? 4 : t.rep == 5 ? 400 : t.rep == 6 ? 90 : 21);
      for (var k = 0; k < os.length; k++) {
        for (var j = 0; j < t.offs.length; j++) {
          final o = t.offs[j], at = os[k].$1.subtract(Duration(minutes: o));
          if (at.isBefore(now) || ++cnt > 450) continue;
          await np.zonedSchedule((t.id % 10000) * 10000 + k * 10 + j, t.title, _body(t, os[k].$2, o), tz.TZDateTime.from(at, tz.local), nd(t.alarm, t.snd),
            androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle, payload: '${t.id}|${(t.id % 10000) * 10000 + k * 10 + j}');
        }
      }
    }
  }

  // مواقيت الصلاة تُحسب محليًا (تعمل أوفلاين) + أذكار الصباح والمساء
  List<(int, DateTime, String, String)> auto({bool all = false}) {
    final c = cities[city]!, p = methods[pm].getParameters(), now = DateTime.now();
    if (asr == 1) p.madhab = Madhab.hanafi;
    final out = <(int, DateTime, String, String)>[];
    for (var d = 0; d < 7; d++) {
      final pt = PrayerTimes(Coordinates(c[0], c[1]), DateComponents.from(now.add(Duration(days: d))), p);
      final ps = [('الفجر', pt.fajr), ('الظهر', pt.dhuhr), ('العصر', pt.asr), ('المغرب', pt.maghrib), ('العشاء', pt.isha)];
      for (var k = 0; k < 5; k++) out.add((1500000000 + d * 10 + k, ps[k].$2.toLocal().add(Duration(minutes: adj[k])), 'حان موعد صلاة ${ps[k].$1}', 'حيّ على الصلاة 🕌'));
      out.add((1500000100 + d, ps[0].$2.toLocal().add(Duration(minutes: adj[0] + 30)), 'أذكار الصباح', 'ابدأ يومك بذكر الله ☀️'));
      out.add((1500000200 + d, ps[2].$2.toLocal().add(Duration(minutes: adj[2] + 30)), 'أذكار المساء', 'حصّن نفسك بأذكار المساء 🌙'));
      if (salawat && d < 3) { var j = 0; for (var hh = 7; hh <= 23; hh += sH) { out.add((1700000000 + d * 100 + j++, DateTime(now.year, now.month, now.day + d, hh), 'صلِّ على النبي ﷺ', 'اللهم صلِّ وسلِّم على نبينا محمد')); } }
    }
    return out.where((e) => all || e.$2.isAfter(now)).toList();
  }

  final fired = <String>{};
  void _tick() {
    if (!Platform.isWindows) return;
    final n = DateTime.now(), nm = n.millisecondsSinceEpoch;
    for (final e in auto(all: true)) {
      final at = e.$2.millisecondsSinceEpoch;
      if (nm >= at && nm < at + 120000 && fired.add('a${e.$1}')) { np.show(e.$1, e.$3, e.$4, null); playSnd(_asnd(e.$1)); }
    }
    for (final t in tasks.where((t) => !t.del && !t.done && t.on)) {
      for (final (w, b) in occ(t, n.subtract(const Duration(days: 1)), 3)) {
        for (final o in t.offs) {
          final at = w.millisecondsSinceEpoch - o * 60000, k = '${t.id}-$o-$at';
          if (nm >= at && nm < at + 120000 && fired.add(k)) fireWin(t, (t.id % 10000) * 10000 + o, _body(t, b, o));
        }
      }
    }
  }

  Future<void> sync() async {
    if (!syncOn || !fb || FirebaseAuth.instance.currentUser == null) return;
    try {
      final col = FirebaseFirestore.instance.collection('users/${FirebaseAuth.instance.currentUser!.uid}/tasks');
      final remote = {for (final d in (await col.get()).docs) d.id: T.fromJson(d.data())};
      for (final r in remote.values) {
        final i = tasks.indexWhere((t) => t.id == r.id);
        if (i < 0) tasks.add(r); else if (r.upd > tasks[i].upd) tasks[i] = r;
      }
      for (final t in tasks) {
        final r = remote['${t.id}'];
        if (r == null || t.upd > r.upd) await col.doc('${t.id}').set(t.toJson());
      }
      status = 'تمت المزامنة ${DateFormat.Hm().format(DateTime.now())}'; _save(); schedule();
    } catch (_) { status = 'تعذرت المزامنة (أوفلاين؟)'; notifyListeners(); }
  }

  Future<String> auth(String e, String p, bool up) async {
    try {
      up ? await FirebaseAuth.instance.createUserWithEmailAndPassword(email: e, password: p)
         : await FirebaseAuth.instance.signInWithEmailAndPassword(email: e, password: p);
      await sync(); return 'تم تسجيل الدخول';
    } catch (x) { return 'خطأ: $x'; }
  }
  void setPref({bool? d, bool? s, String? c, int? ho}) {
    dark = d ?? dark; salawat = s ?? salawat; city = c ?? city; hOff = ho ?? hOff;
    sp.setBool('dark', dark); sp.setBool('sal', salawat); sp.setString('city', city); sp.setInt('hoff', hOff); notifyListeners(); schedule();
  }
  void setSync(bool v) { syncOn = v; sp.setBool('sync', v); notifyListeners(); if (v) sync(); }
}

final store = Store();
void main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isWindows) await winInit(args);
  await store.init();
  runApp(ListenableBuilder(listenable: store, builder: (_, __) => MaterialApp(
    navigatorKey: navKey, debugShowCheckedModeBanner: false, themeMode: store.dark ? ThemeMode.dark : ThemeMode.light,
    darkTheme: ThemeData(useMaterial3: true, colorScheme: ColorScheme.fromSeed(seedColor: green, secondary: gold, brightness: Brightness.dark)),
    theme: ThemeData(useMaterial3: true, colorScheme: ColorScheme.fromSeed(seedColor: green, secondary: gold), scaffoldBackgroundColor: const Color(0xFFF7F3E8)),
    builder: (c, w) => Directionality(textDirection: ui.TextDirection.rtl, child: w!),
    home: const Home())));
}

class Home extends StatelessWidget {
  const Home({super.key});
  @override
  Widget build(BuildContext c) => ListenableBuilder(listenable: store, builder: (c, _) {
    final l = store.live.where((t) => store.filter < 0 || t.cat == store.filter).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('﷽  ذكّرني'), backgroundColor: green, foregroundColor: Colors.white, actions: [
        IconButton(icon: const Icon(Icons.mosque), onPressed: () => showDialog(context: c, builder: (_) => const Prayers())),
        IconButton(icon: const Icon(Icons.bar_chart), onPressed: () => showDialog(context: c, builder: (_) => const Stats())),
        IconButton(icon: const Icon(Icons.sync), onPressed: store.sync),
        IconButton(icon: const Icon(Icons.settings), onPressed: () => showDialog(context: c, builder: (_) => const Settings()))]),
      floatingActionButton: FloatingActionButton.extended(backgroundColor: gold, onPressed: () => edit(c, null), icon: const Icon(Icons.add), label: const Text('مهمة جديدة')),
      body: Column(children: [SizedBox(height: 48, child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.all(6), children: [for (var i = -1; i < cats.length; i++) Padding(padding: const EdgeInsets.symmetric(horizontal: 3), child: ChoiceChip(label: Text(i < 0 ? 'الكل' : cats[i]), selected: store.filter == i, onSelected: (_) { store.filter = i; store.setPref(); }))])), Expanded(child: l.isEmpty ? const Center(child: Text('لا توجد مهام.. استعن بالله وابدأ ✨'))
        : ListView(padding: const EdgeInsets.all(12), children: [for (final t in l) Card(child: ListTile(
            leading: Switch(value: t.on, activeColor: green, onChanged: (v) { t.on = v; store.upsert(t); }),
            title: Text(t.title, style: TextStyle(color: priColors[t.pri], decoration: t.done ? TextDecoration.lineThrough : null)),
            subtitle: Text('${DateFormat('EEE d MMM – hh:mm a').format(DateTime.fromMillisecondsSinceEpoch(t.due))}  •  ${repeats[t.rep]}  •  ${cats[t.cat]}${t.alarm ? '  ⏰' : ''}'),
            onTap: () => detail(c, t),
            trailing: const Icon(Icons.chevron_left)))]))]),
      bottomNavigationBar: store.status == null ? null : Padding(padding: const EdgeInsets.all(8), child: Text(store.status!, textAlign: TextAlign.center)));
  });
}

void edit(BuildContext c, T? old) {
  final t = old ?? T(DateTime.now().microsecondsSinceEpoch % 1000000000, '', '', DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch, [0, 15], 0, false, false, 0);
  final title = TextEditingController(text: t.title), note = TextEditingController(text: t.note), quote = TextEditingController(text: t.quote);
  showModalBottomSheet(context: c, isScrollControlled: true, builder: (_) => StatefulBuilder(builder: (c, set) {
    final d = DateTime.fromMillisecondsSinceEpoch(t.due);
    return Padding(padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(c).viewInsets.bottom + 16), child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      TextField(controller: title, decoration: const InputDecoration(labelText: 'المهمة')),
      TextField(controller: note, decoration: const InputDecoration(labelText: 'التفاصيل (الكمية / اسم الدواء والجرعة / ...)')),
      TextField(controller: quote, decoration: const InputDecoration(labelText: 'عبارة محفّزة (تظهر في الإشعار)')),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: OutlinedButton.icon(icon: const Icon(Icons.event), label: Text(DateFormat('d MMM yyyy').format(d)), onPressed: () async {
          final p = await showDatePicker(context: c, initialDate: d, firstDate: DateTime(2020), lastDate: DateTime(2100));
          if (p != null) set(() => t.due = DateTime(p.year, p.month, p.day, d.hour, d.minute).millisecondsSinceEpoch);
        })),
        const SizedBox(width: 8),
        Expanded(child: OutlinedButton.icon(icon: const Icon(Icons.access_time), label: Text(DateFormat('hh:mm a').format(d)), onPressed: () async {
          final p = await showTimePicker(context: c, initialTime: TimeOfDay.fromDateTime(d));
          if (p != null) set(() => t.due = DateTime(d.year, d.month, d.day, p.hour, p.minute).millisecondsSinceEpoch);
        }))]),
      Wrap(spacing: 6, children: [for (final e in offsetsAll.entries) FilterChip(label: Text(e.value), selected: t.offs.contains(e.key),
        onSelected: (v) => set(() => v ? t.offs.add(e.key) : t.offs.remove(e.key)))]),
      DropdownButton<int>(value: t.rep, isExpanded: true, items: [for (var i = 0; i < repeats.length; i++) DropdownMenuItem(value: i, child: Text(repeats[i]))], onChanged: (v) => set(() => t.rep = v!)),
      if (t.rep == 3) Wrap(spacing: 4, children: [for (var d = 1; d <= 7; d++) FilterChip(label: Text(wd[d - 1]), selected: t.days.contains(d), onSelected: (v) => set(() => v ? t.days.add(d) : t.days.remove(d)))]),
      if (t.rep == 4 || t.rep == 8) TextField(decoration: InputDecoration(labelText: t.rep == 8 ? 'كل كم ساعة؟ (يبدأ من وقت التذكير)' : 'كل كم يوم؟'), keyboardType: TextInputType.number, controller: TextEditingController(text: '${t.n}'), onChanged: (v) => t.n = (int.tryParse(v) ?? t.n).clamp(1, 365).toInt()),
      if (t.rep == 8) TextField(decoration: const InputDecoration(labelText: 'آخر ساعة في اليوم (0-23)'), keyboardType: TextInputType.number, controller: TextEditingController(text: '${t.eh}'), onChanged: (v) => t.eh = (int.tryParse(v) ?? t.eh).clamp(0, 23).toInt()),
      if (t.rep == 9) TextField(decoration: const InputDecoration(labelText: 'الأوقات (مثل 08:00, 14:30, 21:00)'), controller: TextEditingController(text: t.times), onChanged: (v) => t.times = v),
      if (t.rep == 5 || t.rep == 6) Row(children: [
        if (t.rep == 5) Expanded(child: DropdownButton<int>(value: t.hm, isExpanded: true, items: [for (var i = 1; i <= 12; i++) DropdownMenuItem(value: i, child: Text(hMonths[i - 1]))], onChanged: (v) => set(() => t.hm = v!))),
        const SizedBox(width: 8),
        Expanded(child: TextField(decoration: const InputDecoration(labelText: 'الأيام الهجرية (مثل 13,14,15)'), controller: TextEditingController(text: t.hd.join(',')), onChanged: (v) => t.hd = v.split(RegExp(r'[,،\s]+')).map(int.tryParse).whereType<int>().toList()))]),
      Row(children: [
        Expanded(child: DropdownButton<int>(value: t.cat, isExpanded: true, items: [for (var i = 0; i < cats.length; i++) DropdownMenuItem(value: i, child: Text(cats[i]))], onChanged: (v) => set(() => t.cat = v!))),
        const SizedBox(width: 8),
        Expanded(child: DropdownButton<int>(value: t.pri, isExpanded: true, items: [for (var i = 0; i < 3; i++) DropdownMenuItem(value: i, child: Text(pris[i]))], onChanged: (v) => set(() => t.pri = v!)))]),
      DropdownButton<String>(value: t.snd, isExpanded: true, items: [for (final e in sounds.entries) DropdownMenuItem(value: e.key, child: Text('النغمة: ${e.value}'))], onChanged: (v) { set(() => t.snd = v!); playSnd(v!); }),
      SwitchListTile(title: const Text('منبّه بصوت وشاشة كاملة'), value: t.alarm, onChanged: (v) => set(() => t.alarm = v)),
      SwitchListTile(title: const Text('مفعّل'), value: t.on, onChanged: (v) => set(() => t.on = v)),
      FilledButton(style: FilledButton.styleFrom(backgroundColor: green), onPressed: () async {
        if (title.text.trim().isEmpty) return;
        t.title = title.text.trim(); t.note = note.text; t.quote = quote.text.trim(); if (t.offs.isEmpty) t.offs = [0];
        final cl = clashes(t);
        if (cl.isNotEmpty && !(await confirmClash(c, cl))) return;
        store.upsert(t); Navigator.pop(c);
      }, child: const Text('حفظ'))])));
  }));
}

class Settings extends StatefulWidget { const Settings({super.key}); @override State<Settings> createState() => _S(); }
class _S extends State<Settings> {
  final e = TextEditingController(), p = TextEditingController(); String msg = '';
  @override
  Widget build(BuildContext c) {
    final u = store.fb ? FirebaseAuth.instance.currentUser : null;
    return AlertDialog(title: const Text('الإعدادات'), content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      SwitchListTile(title: const Text('المزامنة التلقائية'), value: store.syncOn, onChanged: (v) { store.setSync(v); setState(() {}); }),
      SwitchListTile(title: const Text('الوضع الداكن'), value: store.dark, onChanged: (v) { store.setPref(d: v); setState(() {}); }),
      SwitchListTile(title: const Text('تذكير بالصلاة على النبي ﷺ كل ساعة'), value: store.salawat, onChanged: (v) { store.setPref(s: v); setState(() {}); }),
      DropdownButton<String>(value: store.city, isExpanded: true, items: [for (final k in cities.keys) DropdownMenuItem(value: k, child: Text('مدينة المواقيت: $k'))], onChanged: (v) { store.setPref(c: v); setState(() {}); }),
      Row(children: [Expanded(child: Text('التاريخ الهجري: ${hs(DateTime.now())}  (فرق ${store.hOff})')),
        IconButton(icon: const Icon(Icons.remove), onPressed: () { store.setPref(ho: store.hOff - 1); setState(() {}); }),
        IconButton(icon: const Icon(Icons.add), onPressed: () { store.setPref(ho: store.hOff + 1); setState(() {}); })]),
      DropdownButton<String>(value: store.prayerSnd, isExpanded: true, items: [for (final e in sounds.entries) DropdownMenuItem(value: e.key, child: Text('نغمة الصلوات: ${e.value}'))], onChanged: (v) { store.prayerSnd = v!; store.save2(); playSnd(v); setState(() {}); }),
      DropdownButton<String>(value: store.salawatSnd, isExpanded: true, items: [for (final e in sounds.entries) DropdownMenuItem(value: e.key, child: Text('نغمة الصلاة على النبي: ${e.value}'))], onChanged: (v) { store.salawatSnd = v!; store.save2(); playSnd(v); setState(() {}); }),
      DropdownButton<int>(value: store.sH, isExpanded: true, items: [for (final h in [1, 2, 3, 4, 6]) DropdownMenuItem(value: h, child: Text('الصلاة على النبي كل $h ساعة'))], onChanged: (v) { store.sH = v!; store.save2(); setState(() {}); }),
      if (Platform.isWindows) SwitchListTile(title: const Text('التشغيل مع ويندوز (في الخلفية)'), value: store.autoStart, onChanged: (v) { store.setAuto(v); setState(() {}); }),
      if (!store.fb) const Text('Firebase غير مفعّل - عدّل firebase_options.dart')
      else if (u != null) ...[Text(u.email ?? ''), TextButton(onPressed: () async { await FirebaseAuth.instance.signOut(); setState(() {}); }, child: const Text('تسجيل خروج'))]
      else ...[
        TextField(controller: e, decoration: const InputDecoration(labelText: 'البريد')),
        TextField(controller: p, obscureText: true, decoration: const InputDecoration(labelText: 'كلمة المرور')),
        Row(children: [
          TextButton(onPressed: () async { msg = await store.auth(e.text, p.text, false); setState(() {}); }, child: const Text('دخول')),
          TextButton(onPressed: () async { msg = await store.auth(e.text, p.text, true); setState(() {}); }, child: const Text('حساب جديد'))])],
      Text(msg)])));
  }
}

class Stats extends StatelessWidget {
  const Stats({super.key});
  @override
  Widget build(BuildContext c) {
    final l = store.live, now = DateTime.now().millisecondsSinceEpoch, done = l.where((t) => t.done).length;
    return AlertDialog(title: const Text('إحصائياتك'), content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('الإجمالي: ${l.length}  •  المنجزة: $done  •  المتأخرة: ${l.where((t) => !t.done && t.due < now).length}'),
      const SizedBox(height: 8),
      LinearProgressIndicator(value: l.isEmpty ? 0 : done / l.length, color: green, minHeight: 10),
      const SizedBox(height: 12),
      for (var i = 0; i < cats.length; i++) Text('${cats[i]}: ${l.where((t) => t.cat == i).length}')]));
  }
}

void detail(BuildContext ctx, T t) {
  final now = DateTime.now(), nx = occ(t, now, t.rep == 5 ? 400 : t.rep == 6 ? 90 : 21).where((e) => e.$1.isAfter(now)).take(3).toList();
  showModalBottomSheet(context: ctx, isScrollControlled: true, builder: (_) => StatefulBuilder(builder: (c, set) => Padding(padding: const EdgeInsets.all(16),
    child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(t.title, style: Theme.of(c).textTheme.titleLarge),
      if (t.quote.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text('✨ ${t.quote}', style: const TextStyle(color: gold, fontSize: 18, fontWeight: FontWeight.bold))),
      if (t.note.isNotEmpty) Text(t.note),
      const SizedBox(height: 8),
      Text('التكرار: ${repeats[t.rep]}  •  ${cats[t.cat]}'),
      for (final e in nx) Text('• ${DateFormat('EEE d MMM yyyy – hh:mm a').format(e.$1)}   |   ${hs(e.$1)}'),
      SwitchListTile(title: const Text('مفعّل'), value: t.on, onChanged: (v) { t.on = v; store.upsert(t); set(() {}); }),
      Wrap(spacing: 8, children: [
        FilledButton.icon(icon: const Icon(Icons.edit), label: const Text('تعديل'), onPressed: () { Navigator.pop(c); edit(ctx, t); }),
        if (t.rep == 0) OutlinedButton.icon(icon: const Icon(Icons.check), label: Text(t.done ? 'إلغاء التم' : 'تم'), onPressed: () { t.done = !t.done; store.upsert(t); Navigator.pop(c); }),
        OutlinedButton.icon(icon: const Icon(Icons.delete_outline), label: const Text('حذف'), onPressed: () { t.del = true; store.upsert(t); Navigator.pop(c); })])])))));
}

// منع تكرار الميعاد: يدوّر على تذكيرات مفعّلة في نفس اليوم والساعة والدقيقة
List<String> clashes(T t) {
  final now = DateTime.now(), d = DateTime.fromMillisecondsSinceEpoch(t.due), base = t.rep == 0 ? DateTime(d.year, d.month, d.day) : now;
  int hz(T x) => t.rep == 0 ? 1 : x.rep == 5 ? 400 : x.rep == 6 ? 90 : 21;
  bool same(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day && a.hour == b.hour && a.minute == b.minute;
  final mine = occ(t, base, hz(t)), out = <String>[];
  for (final o in store.tasks.where((o) => o.id != t.id && !o.del && !o.done && o.on)) {
    for (final a in occ(o, base, hz(o))) {
      if (mine.any((m) => same(m.$1, a.$1))) { out.add('• ${o.title} — ${DateFormat('EEE d MMM – hh:mm a').format(a.$1)}'); break; }
    }
  }
  return out;
}

Future<bool> confirmClash(BuildContext c, List<String> l) async => await showDialog<bool>(context: c, builder: (d) => AlertDialog(
  title: const Text('الميعاد ده موجود بالفعل'),
  content: Text('فيه تذكير في نفس اليوم والساعة:\n${l.take(4).join('\n')}${l.length > 4 ? '\n...' : ''}'),
  actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('إلغاء')), FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('إضافة على أي حال'))])) ?? false;

class Prayers extends StatefulWidget { const Prayers({super.key}); @override State<Prayers> createState() => _P(); }
class _P extends State<Prayers> {
  @override
  Widget build(BuildContext c) {
    final k = cities[store.city]!, p = methods[store.pm].getParameters();
    if (store.asr == 1) p.madhab = Madhab.hanafi;
    final pt = PrayerTimes(Coordinates(k[0], k[1]), DateComponents.from(DateTime.now()), p), f = DateFormat('hh:mm a');
    final ts = [pt.fajr, pt.dhuhr, pt.asr, pt.maghrib, pt.isha];
    void up() { store.save2(); setState(() {}); }
    return AlertDialog(title: Text('مواقيت الصلاة — ${store.city}'), content: SizedBox(width: 320, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      DropdownButton<int>(value: store.pm, isExpanded: true, items: [for (var i = 0; i < mNames.length; i++) DropdownMenuItem(value: i, child: Text('الطريقة: ${mNames[i]}'))], onChanged: (v) { store.pm = v!; up(); }),
      DropdownButton<int>(value: store.asr, isExpanded: true, items: const [DropdownMenuItem(value: 0, child: Text('العصر: جمهور (ظل المثل)')), DropdownMenuItem(value: 1, child: Text('العصر: حنفي (ظل المثلين)'))], onChanged: (v) { store.asr = v!; up(); }),
      Text('الشروق: ${f.format(pt.sunrise.toLocal())}'),
      for (var i = 0; i < 5; i++) Row(children: [
        Expanded(child: Text('${pNames[i]}: ${f.format(ts[i].toLocal().add(Duration(minutes: store.adj[i])))}')),
        IconButton(icon: const Icon(Icons.remove), onPressed: () { store.adj[i]--; up(); }), Text('${store.adj[i]}'),
        IconButton(icon: const Icon(Icons.add), onPressed: () { store.adj[i]++; up(); })]),
      const Text('الأرقام = دقائق تقديم/تأخير عن الحساب. المدينة من الإعدادات.')]))));
  }
}

class AlarmScreen extends StatefulWidget { final T t; final int nid; const AlarmScreen(this.t, this.nid, {super.key}); @override State<AlarmScreen> createState() => _A(); }
class _A extends State<AlarmScreen> {
  @override
  void initState() { super.initState(); if (!Platform.isAndroid) playSnd(widget.t.snd, loop: true); }
  void done(bool snz, [int m = 0]) async {
    await _ap?.stop();
    if (snz) { await store.snooze(widget.t, widget.nid, m); } else { await store.np.cancel(widget.nid); }
    if (mounted) Navigator.pop(context);
  }
  @override
  Widget build(BuildContext c) => Scaffold(backgroundColor: green, body: SafeArea(child: Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
    const Icon(Icons.alarm, size: 90, color: gold),
    const SizedBox(height: 16),
    Text(widget.t.title, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.bold)),
    if (widget.t.quote.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12), child: Text(widget.t.quote, textAlign: TextAlign.center, style: const TextStyle(color: gold, fontSize: 20))),
    if (widget.t.note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(widget.t.note, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70))),
    const SizedBox(height: 32),
    Wrap(spacing: 8, children: [for (final m in [5, 10, 15]) OutlinedButton(style: OutlinedButton.styleFrom(foregroundColor: Colors.white), onPressed: () => done(true, m), child: Text('تأجيل $m د'))]),
    const SizedBox(height: 16),
    FilledButton(style: FilledButton.styleFrom(backgroundColor: gold, foregroundColor: Colors.black, minimumSize: const Size(220, 56)), onPressed: () => done(false), child: const Text('إيقاف', style: TextStyle(fontSize: 20)))])))));
}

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
