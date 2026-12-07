import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'desktop_stub.dart' if (dart.library.io) 'desktop.dart';
import 'dart:math';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:adhan/adhan.dart';
import 'package:audioplayers/audioplayers.dart';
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
const repeats = ['مرة واحدة', 'يوميًا', 'أسبوعيًا', 'أيام محددة', 'كل عدد أيام', 'هجري سنويًا', 'هجري شهريًا', 'رمضان (عدّاد)', 'كل عدد ساعات', 'أوقات متعددة', 'مرتبط بالصلاة'];
const hMonths = ['محرم', 'صفر', 'ربيع الأول', 'ربيع الآخر', 'جمادى الأولى', 'جمادى الآخرة', 'رجب', 'شعبان', 'رمضان', 'شوال', 'ذو القعدة', 'ذو الحجة'];
const wd = ['الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
HijriCalendar hj(DateTime d) => HijriCalendar.fromDate(d.add(Duration(days: store.hOff)));
String hs(DateTime d) { final h = hj(d); return '${h.hDay}/${h.hMonth}/${h.hYear} هـ'; }
String _body(T t, String? b, int o) { final s = b ?? (o == 0 ? 'حان موعد التذكير' : offsetsAll[o]!); return t.quote.isEmpty ? s : '${t.quote} • $s'; }

// مواعيد التذكير حسب نوع التكرار (rep) خلال فترة قادمة
List<(DateTime, String?)> occ(T t, DateTime from, int days) {
  final due = DateTime.fromMillisecondsSinceEpoch(t.due), out = <(DateTime, String?)>[];
  if (t.due == 0) return out;
  if (t.rep == 0) return [(due, null)];
  if (t.rep == 10) { for (var i = 0; i < days; i++) { out.add((pts(DateTime(from.year, from.month, from.day + i))[t.pr].add(Duration(minutes: t.po)), null)); } return out; }
  if (t.rep == 8 || t.rep == 9) {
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
NotificationDetails nd(bool alarm, [String snd = '', bool acts = false]) {
  final s = snd.isEmpty ? null : RawResourceAndroidNotificationSound(snd);
  final a = acts ? const [AndroidNotificationAction('done', 'تم', showsUserInterface: true), AndroidNotificationAction('snz', 'أجّل 10 د', showsUserInterface: true)] : null;
  return NotificationDetails(android: alarm
    ? AndroidNotificationDetails('alarm_$snd', 'منبهات', importance: Importance.max, priority: Priority.max, category: AndroidNotificationCategory.alarm, fullScreenIntent: true, audioAttributesUsage: AudioAttributesUsage.alarm, additionalFlags: Int32List.fromList([4]), sound: s, ongoing: true, autoCancel: false, actions: a)
    : AndroidNotificationDetails('tasks_$snd', 'تذكير المهمات', importance: Importance.max, priority: Priority.high, sound: s, actions: a));
}

class T {
  int id, due, rep, upd, cat = 0, pri = 0, n = 2, hm = 1, eh = 22, pr = 0, po = 0, ct = 0, stock = 0; String title, note, quote = '', snd = '', times = ''; List<int> offs, days = [], hd = [], dd = []; bool done, del, alarm = false, on = true, sh = false; List<String> subs = [];
  T(this.id, this.title, this.note, this.due, this.offs, this.rep, this.done, this.del, this.upd);
  Map<String, dynamic> toJson() => {'id': id, 'title': title, 'note': note, 'due': due, 'offs': offs, 'rep': rep, 'done': done, 'del': del, 'upd': upd, 'cat': cat, 'pri': pri, 'alarm': alarm, 'on': on, 'quote': quote, 'days': days, 'n': n, 'hm': hm, 'hd': hd, 'snd': snd, 'eh': eh, 'times': times, 'dd': dd, 'pr': pr, 'po': po, 'ct': ct, 'stock': stock, 'subs': subs, 'sh': sh};
  factory T.fromJson(Map<String, dynamic> j) => T(j['id'], j['title'], j['note'] ?? '', j['due'], List<int>.from(j['offs']), j['rep'], j['done'], j['del'] ?? false, j['upd'])..cat = j['cat'] ?? 0..pri = j['pri'] ?? 0..alarm = j['alarm'] ?? false..on = j['on'] ?? true..quote = j['quote'] ?? ''..days = List<int>.from(j['days'] ?? [])..n = j['n'] ?? 2..hm = j['hm'] ?? 1..hd = List<int>.from(j['hd'] ?? [])..snd = j['snd'] ?? ''..eh = j['eh'] ?? 22..times = j['times'] ?? ''..dd = List<int>.from(j['dd'] ?? [])..pr = j['pr'] ?? 0..po = j['po'] ?? 0..ct = j['ct'] ?? 0..stock = j['stock'] ?? 0..subs = List<String>.from(j['subs'] ?? [])..sh = j['sh'] ?? false;
}

class Store extends ChangeNotifier {
  List<T> tasks = []; bool syncOn = true, fb = false, dark = false, salawat = true; String? status; String city = 'الإسماعيلية'; int filter = -1, hOff = 0, pm = 0, asr = 0, sH = 1, sortMode = 0, viewMode = 0, seed = 1; double? lat, lng; bool gps = false, qon = false; int qs = 23, qe = 6; String pin = '', family = ''; List<int> adj = [0, 0, 0, 0, 0]; String prayerSnd = 'adhan_time', salawatSnd = 'salawat'; bool autoStart = false, _busy = false, _again = false;
  late SharedPreferences sp;
  final np = FlutterLocalNotificationsPlugin();

  Future<void> init() async {
    sp = await SharedPreferences.getInstance();
    syncOn = sp.getBool('sync') ?? true; dark = sp.getBool('dark') ?? false; salawat = sp.getBool('sal') ?? true; city = sp.getString('city') ?? city; hOff = sp.getInt('hoff') ?? 0; pm = sp.getInt('pm') ?? 0; asr = sp.getInt('asr') ?? 0; sH = sp.getInt('sh') ?? 1; prayerSnd = sp.getString('psnd') ?? 'adhan_time'; salawatSnd = sp.getString('ssnd') ?? 'salawat'; autoStart = sp.getBool('auto') ?? false; sortMode = sp.getInt('sort') ?? 0; viewMode = sp.getInt('view') ?? 0; gps = sp.getBool('gps') ?? false; lat = sp.getDouble('lat'); lng = sp.getDouble('lng'); qon = sp.getBool('qon') ?? false; qs = sp.getInt('qs') ?? 23; qe = sp.getInt('qe') ?? 6; pin = sp.getString('pin') ?? ''; family = sp.getString('fam') ?? '';
    final ad = (sp.getString('adj') ?? '0,0,0,0,0').split(','); if (ad.length == 5) adj = ad.map((e) => int.tryParse(e) ?? 0).toList();
    tasks = (jsonDecode(sp.getString('tasks') ?? '[]') as List).map((e) => T.fromJson(e)).toList();
    if (!(sp.getBool('seeded2') ?? false)) { tasks.addAll(templates2()); sp.setBool('seeded2', true); sp.setString('tasks', jsonEncode(tasks.map((e) => e.toJson()).toList())); }
    if (!(sp.getBool('seeded') ?? false)) { tasks.addAll(templates()); sp.setBool('seeded', true); sp.setString('tasks', jsonEncode(tasks.map((e) => e.toJson()).toList())); }
    try { await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform); fb = true; } catch (_) {}
    tzd.initializeTimeZones();
    try { tz.setLocalLocation(tz.getLocation(await FlutterTimezone.getLocalTimezone())); } catch (_) {}
    if (!kIsWeb) await np.initialize(onDidReceiveNotificationResponse: _resp, const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      windows: WindowsInitializationSettings(appName: 'ذكّرني', appUserModelId: 'com.zakker.app', guid: 'b1f0c1de-4a53-4a6e-9a1d-5a1f3d0c7e11')));
    if (isAnd) {
      final a = np.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      await a?.requestNotificationsPermission(); await a?.requestExactAlarmsPermission();
    }
    await schedule();
    Timer.periodic(const Duration(seconds: 30), (_) => _tick());
    if (isAnd) np.getNotificationAppLaunchDetails().then((d) { if (d?.didNotificationLaunchApp ?? false) Future.delayed(const Duration(seconds: 1), () => _open(d!.notificationResponse?.payload)); });
    sync();
  }

  void _save() { sp.setString('tasks', jsonEncode(tasks.map((e) => e.toJson()).toList())); notifyListeners(); }
  List<T> get live {
    final l = tasks.where((t) => !t.del).toList();
    int dk(T t) => t.due == 0 ? 1 << 60 : t.due;
    switch (sortMode) {
      case 0: l.sort((a, b) => dk(a).compareTo(dk(b))); break;
      case 1: l.sort((a, b) => (b.due == 0 ? -1 : b.due).compareTo(a.due == 0 ? -1 : a.due)); break;
      case 2: l.sort((a, b) => b.ct.compareTo(a.ct)); break;
      case 3: l.sort((a, b) => a.ct.compareTo(b.ct)); break;
      case 4: l.shuffle(Random(seed)); break;
      case 5: l.sort((a, b) => a.title.compareTo(b.title)); break;
      default: l.sort((a, b) => b.pri.compareTo(a.pri));
    }
    return l;
  }
  void saveView() { sp.setInt('sort', sortMode); sp.setInt('view', viewMode); notifyListeners(); }
  List<double> coords() => gps && lat != null ? [lat!, lng!] : cities[city]!;
  Future<bool> locate() async {
    try {
      var p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
      if (p == LocationPermission.denied || p == LocationPermission.deniedForever) return false;
      final x = await Geolocator.getCurrentPosition();
      lat = x.latitude; lng = x.longitude; gps = true; sp.setDouble('lat', lat!); sp.setDouble('lng', lng!); save2(); return true;
    } catch (_) { return false; }
  }
  int importJson(String s) {
    try {
      var n = 0;
      for (final j in jsonDecode(s) as List) { final t = T.fromJson(j); final i = tasks.indexWhere((e) => e.id == t.id); if (i < 0) { tasks.add(t); n++; } else if (t.upd > tasks[i].upd) { tasks[i] = t; n++; } }
      _save(); schedule(); sync(); return n;
    } catch (_) { return -1; }
  }
  void _resp(NotificationResponse r) {
    final x = (r.payload ?? '').split('|'); if (x.length != 2) return;
    final l = tasks.where((e) => '${e.id}' == x[0]).toList(); if (l.isEmpty) return;
    final t = l.first, nid = int.tryParse(x[1]) ?? 0;
    if (r.actionId == 'done') { np.cancel(nid); if (t.rep == 0) { t.done = true; } else { final k = dkey(DateTime.now()); if (!t.dd.contains(k)) t.dd.add(k); } upsert(t); }
    else if (r.actionId == 'snz') { snooze(t, nid, 10); }
    else if (t.alarm) { showAlarm(t, nid); }
  }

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

  bool quiet(DateTime d) => qon && (qs > qe ? d.hour >= qs || d.hour < qe : d.hour >= qs && d.hour < qe);
  void setPin(String v) { pin = v; sp.setString('pin', v); }
  void save2() { sp.setInt('pm', pm); sp.setInt('asr', asr); sp.setInt('sh', sH); sp.setString('adj', adj.join(',')); sp.setString('psnd', prayerSnd); sp.setString('ssnd', salawatSnd); sp.setBool('auto', autoStart); sp.setBool('gps', gps); sp.setBool('qon', qon); sp.setInt('qs', qs); sp.setInt('qe', qe); notifyListeners(); schedule(); }
  Future<void> setAuto(bool v) async { autoStart = v; await desktopAuto(v); save2(); }
  String _asnd(int id) => id >= 1700000000 ? salawatSnd : id < 1500000100 ? prayerSnd : '';
  void _open(String? pl) {
    final x = (pl ?? '').split('|'); if (x.length != 2) return;
    final l = tasks.where((e) => '${e.id}' == x[0]).toList(); if (l.isNotEmpty) showAlarm(l.first, int.tryParse(x[1]) ?? 0);
  }
  void fireWin(T t, int nid, String body) {
    if (t.alarm) { desktopShow(); showAlarm(t, nid); } else { np.show(nid, t.title, body, null); playSnd(t.snd); }
  }
  Future<void> snooze(T t, int nid, int m) async {
    await np.cancel(nid);
    if (isAnd) {
      await np.zonedSchedule(nid, t.title, t.quote.isEmpty ? 'تذكير مؤجّل' : t.quote, tz.TZDateTime.now(tz.local).add(Duration(minutes: m)), nd(t.alarm, t.snd, true),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle, payload: '${t.id}|$nid');
    } else { Timer(Duration(minutes: m), () => fireWin(t, nid, 'تذكير مؤجّل')); }
  }

  Future<void> _schedule() async {
    if (!isAnd) return;
    await np.cancelAll();
    for (final e in auto()) {
      if (e.$1 >= 1500000100 && quiet(e.$2)) continue;
      await np.zonedSchedule(e.$1, e.$3, e.$4, tz.TZDateTime.from(e.$2, tz.local), nd(false, _asnd(e.$1)),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle);
    }
    final now = DateTime.now(); var cnt = 0;
    for (final t in tasks.where((t) => !t.del && !t.done && t.on)) {
      final os = occ(t, now, t.rep >= 8 ? 4 : t.rep == 5 ? 400 : t.rep == 6 ? 90 : 21);
      for (var k = 0; k < os.length; k++) {
        for (var j = 0; j < t.offs.length; j++) {
          final o = t.offs[j], at = os[k].$1.subtract(Duration(minutes: o));
          if (at.isBefore(now) || (!t.alarm && quiet(at)) || ++cnt > 450) continue;
          await np.zonedSchedule((t.id % 10000) * 10000 + k * 10 + j, t.title, _body(t, os[k].$2, o), tz.TZDateTime.from(at, tz.local), nd(t.alarm, t.snd, true),
            androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle, payload: '${t.id}|${(t.id % 10000) * 10000 + k * 10 + j}');
        }
      }
    }
  }

  // مواقيت الصلاة تُحسب محليًا (تعمل أوفلاين) + أذكار الصباح والمساء
  List<(int, DateTime, String, String)> auto({bool all = false}) {
    final c = coords(), p = methods[pm].getParameters(), now = DateTime.now();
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
    if (!isWin) return;
    final n = DateTime.now(), nm = n.millisecondsSinceEpoch;
    for (final e in auto(all: true)) {
      final at = e.$2.millisecondsSinceEpoch;
      if (nm >= at && nm < at + 120000 && fired.add('a${e.$1}') && !(e.$1 >= 1500000100 && quiet(e.$2))) { np.show(e.$1, e.$3, e.$4, null); playSnd(_asnd(e.$1)); }
    }
    for (final t in tasks.where((t) => !t.del && !t.done && t.on)) {
      for (final (w, b) in occ(t, n.subtract(const Duration(days: 1)), 3)) {
        for (final o in t.offs) {
          final at = w.millisecondsSinceEpoch - o * 60000, k = '${t.id}-$o-$at';
          if (nm >= at && nm < at + 120000 && fired.add(k) && !(!t.alarm && quiet(DateTime.fromMillisecondsSinceEpoch(at)))) fireWin(t, (t.id % 10000) * 10000 + o, _body(t, b, o));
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
      if (family.isNotEmpty) {
        final g = FirebaseFirestore.instance.collection('groups/$family/tasks');
        final gr = {for (final d in (await g.get()).docs) d.id: T.fromJson(d.data())};
        for (final x in gr.values) { final i = tasks.indexWhere((t) => t.id == x.id); if (i < 0) { tasks.add(x..sh = true); } else if (x.upd > tasks[i].upd) { tasks[i] = x..sh = true; } }
        for (final t in tasks.where((t) => t.sh)) { final x = gr['${t.id}']; if (x == null || t.upd > x.upd) await g.doc('${t.id}').set(t.toJson()); }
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
    dark = d ?? dark; salawat = s ?? salawat; city = c ?? city; if (c != null) gps = false; hOff = ho ?? hOff;
    sp.setBool('dark', dark); sp.setBool('sal', salawat); sp.setString('city', city); sp.setInt('hoff', hOff); notifyListeners(); schedule();
  }
  void setSync(bool v) { syncOn = v; sp.setBool('sync', v); notifyListeners(); if (v) sync(); }
}

final store = Store();
void main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (isWin) await winInit(args);
  await store.init();
  runApp(ListenableBuilder(listenable: store, builder: (_, __) => MaterialApp(
    navigatorKey: navKey, debugShowCheckedModeBanner: false, themeMode: store.dark ? ThemeMode.dark : ThemeMode.light,
    darkTheme: ThemeData(useMaterial3: true, colorScheme: ColorScheme.fromSeed(seedColor: green, secondary: gold, brightness: Brightness.dark)),
    theme: ThemeData(useMaterial3: true, colorScheme: ColorScheme.fromSeed(seedColor: green, secondary: gold), scaffoldBackgroundColor: const Color(0xFFF7F3E8)),
    builder: (c, w) => Directionality(textDirection: ui.TextDirection.rtl, child: w!),
    home: const Gate())));
}

class Home extends StatelessWidget {
  const Home({super.key});
  @override
  Widget build(BuildContext c) => ListenableBuilder(listenable: store, builder: (c, _) {
    final l = store.live.where((t) => store.filter < 0 || t.cat == store.filter).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('﷽  ذكّرني'), backgroundColor: green, foregroundColor: Colors.white, actions: [
        IconButton(icon: const Icon(Icons.apps), onPressed: () => Navigator.push(c, MaterialPageRoute(builder: (_) => const Tools()))),
        PopupMenuButton<String>(icon: const Icon(Icons.view_quilt), onSelected: (v) {
          if (v == 's4') store.seed = Random().nextInt(1 << 30);
          if (v[0] == 'v') { store.viewMode = int.parse(v.substring(1)); } else { store.sortMode = int.parse(v.substring(1)); }
          store.saveView();
        }, itemBuilder: (_) => [for (final e in const {'v0': 'عرض: قائمة', 'v1': 'عرض: شبكة', 'v2': 'عرض: شجري (حسب الفئة)', 'v3': 'عرض: مضغوط', 's0': 'ترتيب: الأقرب موعدًا', 's1': 'ترتيب: الأبعد موعدًا', 's2': 'ترتيب: الأحدث إضافة', 's3': 'ترتيب: الأقدم إضافة', 's4': 'ترتيب: عشوائي', 's5': 'ترتيب: أبجدي', 's6': 'ترتيب: الأولوية'}.entries) PopupMenuItem(value: e.key, child: Text(e.value))]),
        IconButton(icon: const Icon(Icons.mosque), onPressed: () => showDialog(context: c, builder: (_) => const Prayers())),
        IconButton(icon: const Icon(Icons.bar_chart), onPressed: () => showDialog(context: c, builder: (_) => const Stats())),
        IconButton(icon: const Icon(Icons.sync), onPressed: store.sync),
        IconButton(icon: const Icon(Icons.settings), onPressed: () => showDialog(context: c, builder: (_) => const Settings()))]),
      floatingActionButton: FloatingActionButton.extended(backgroundColor: gold, onPressed: () => edit(c, null), icon: const Icon(Icons.add), label: const Text('مهمة جديدة')),
      body: Column(children: [quickAdd(c), SizedBox(height: 48, child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.all(6), children: [for (var i = -1; i < cats.length; i++) Padding(padding: const EdgeInsets.symmetric(horizontal: 3), child: ChoiceChip(label: Text(i < 0 ? 'الكل' : cats[i]), selected: store.filter == i, onSelected: (_) { store.filter = i; store.setPref(); }))])), Expanded(child: l.isEmpty ? const Center(child: Text('لا توجد مهام.. استعن بالله وابدأ ✨'))
        : viewBody(c, l))]),
      bottomNavigationBar: store.status == null ? null : Padding(padding: const EdgeInsets.all(8), child: Text(store.status!, textAlign: TextAlign.center)));
  });
}

void edit(BuildContext c, T? old) {
  final t = old ?? T(DateTime.now().microsecondsSinceEpoch % 1000000000, '', '', DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch, [0, 15], 0, false, false, 0)..ct = DateTime.now().millisecondsSinceEpoch;
  final title = TextEditingController(text: t.title), note = TextEditingController(text: t.note), quote = TextEditingController(text: t.quote), subs = TextEditingController(text: t.subs.map((e) => e.substring(2)).join('\n')), stock = TextEditingController(text: t.stock == 0 ? '' : '${t.stock}');
  showModalBottomSheet(context: c, isScrollControlled: true, builder: (_) => StatefulBuilder(builder: (c, set) {
    final d = DateTime.fromMillisecondsSinceEpoch(t.due);
    return Padding(padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(c).viewInsets.bottom + 16), child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      TextField(controller: title, decoration: const InputDecoration(labelText: 'المهمة')),
      TextField(controller: note, decoration: const InputDecoration(labelText: 'التفاصيل (الكمية / اسم الدواء والجرعة / ...)')),
      TextField(controller: quote, decoration: const InputDecoration(labelText: 'عبارة محفّزة (تظهر في الإشعار)')),
      const SizedBox(height: 8),
      SwitchListTile(title: const Text('بدون تاريخ (مهمة عامة)'), value: t.due == 0, onChanged: (v) => set(() => t.due = v ? 0 : DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch)),
      if (t.due != 0) Row(children: [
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
      if (t.rep == 10) Row(children: [Expanded(child: DropdownButton<int>(value: t.pr, isExpanded: true, items: [for (var i = 0; i < 5; i++) DropdownMenuItem(value: i, child: Text(pNames[i]))], onChanged: (v) => set(() => t.pr = v!))), const SizedBox(width: 8), Expanded(child: TextField(decoration: const InputDecoration(labelText: 'دقائق (سالب=قبل، موجب=بعد)'), keyboardType: const TextInputType.numberWithOptions(signed: true), controller: TextEditingController(text: '${t.po}'), onChanged: (v) => t.po = int.tryParse(v) ?? t.po))]),
      if (t.rep == 8) TextField(decoration: const InputDecoration(labelText: 'آخر ساعة في اليوم (0-23)'), keyboardType: TextInputType.number, controller: TextEditingController(text: '${t.eh}'), onChanged: (v) => t.eh = (int.tryParse(v) ?? t.eh).clamp(0, 23).toInt()),
      if (t.rep == 9) TextField(decoration: const InputDecoration(labelText: 'الأوقات (مثل 08:00, 14:30, 21:00)'), controller: TextEditingController(text: t.times), onChanged: (v) => t.times = v),
      if (t.rep == 5 || t.rep == 6) Row(children: [
        if (t.rep == 5) Expanded(child: DropdownButton<int>(value: t.hm, isExpanded: true, items: [for (var i = 1; i <= 12; i++) DropdownMenuItem(value: i, child: Text(hMonths[i - 1]))], onChanged: (v) => set(() => t.hm = v!))),
        const SizedBox(width: 8),
        Expanded(child: TextField(decoration: const InputDecoration(labelText: 'الأيام الهجرية (مثل 13,14,15)'), controller: TextEditingController(text: t.hd.join(',')), onChanged: (v) => t.hd = v.split(RegExp(r'[,،\s]+')).map(int.tryParse).whereType<int>().toList()))]),
      TextField(controller: subs, maxLines: null, decoration: const InputDecoration(labelText: 'مهام فرعية (كل مهمة في سطر)')),
      TextField(controller: stock, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'عدد الجرعات/الحبات المتبقية (اختياري)')),
      SwitchListTile(title: const Text('مشاركة مع العائلة'), value: t.sh, onChanged: (v) => set(() => t.sh = v)),
      Row(children: [
        Expanded(child: DropdownButton<int>(value: t.cat, isExpanded: true, items: [for (var i = 0; i < cats.length; i++) DropdownMenuItem(value: i, child: Text(cats[i]))], onChanged: (v) => set(() => t.cat = v!))),
        const SizedBox(width: 8),
        Expanded(child: DropdownButton<int>(value: t.pri, isExpanded: true, items: [for (var i = 0; i < 3; i++) DropdownMenuItem(value: i, child: Text(pris[i]))], onChanged: (v) => set(() => t.pri = v!)))]),
      DropdownButton<String>(value: t.snd, isExpanded: true, items: [for (final e in sounds.entries) DropdownMenuItem(value: e.key, child: Text('النغمة: ${e.value}'))], onChanged: (v) { set(() => t.snd = v!); playSnd(v!); }),
      SwitchListTile(title: const Text('منبّه بصوت وشاشة كاملة'), value: t.alarm, onChanged: (v) => set(() => t.alarm = v)),
      SwitchListTile(title: const Text('مفعّل'), value: t.on, onChanged: (v) => set(() => t.on = v)),
      FilledButton(style: FilledButton.styleFrom(backgroundColor: green), onPressed: () async {
        if (title.text.trim().isEmpty) return;
        t.title = title.text.trim(); t.note = note.text; t.quote = quote.text.trim();
        final old = {for (final e in t.subs) e.substring(2): e[0] == '1'};
        t.subs = subs.text.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).map((e) => '${old[e] == true ? 1 : 0}|$e').toList();
        t.stock = int.tryParse(stock.text) ?? 0; if (t.offs.isEmpty) t.offs = [0];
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
      if (isWin) SwitchListTile(title: const Text('التشغيل مع ويندوز (في الخلفية)'), value: store.autoStart, onChanged: (v) { store.setAuto(v); setState(() {}); }),
      SwitchListTile(title: const Text('ساعات الهدوء (بدون إشعارات عادية)'), value: store.qon, onChanged: (v) { store.qon = v; store.save2(); setState(() {}); }),
      if (store.qon) Row(children: [
        Expanded(child: DropdownButton<int>(value: store.qs, isExpanded: true, items: [for (var h = 0; h < 24; h++) DropdownMenuItem(value: h, child: Text('من $h:00'))], onChanged: (v) { store.qs = v!; store.save2(); setState(() {}); })),
        const SizedBox(width: 8),
        Expanded(child: DropdownButton<int>(value: store.qe, isExpanded: true, items: [for (var h = 0; h < 24; h++) DropdownMenuItem(value: h, child: Text('إلى $h:00'))], onChanged: (v) { store.qe = v!; store.save2(); setState(() {}); }))]),
      TextButton.icon(icon: const Icon(Icons.my_location), label: Text(store.gps ? 'الموقع: GPS (اضغط للتحديث)' : 'تحديد موقعي بالـ GPS'), onPressed: () async { final ok = await store.locate(); msg = ok ? 'تم تحديد موقعك' : 'تعذر تحديد الموقع (تأكد من الإذن)'; setState(() {}); }),
      Row(children: [Expanded(child: TextButton.icon(icon: const Icon(Icons.lock), label: Text(store.pin.isEmpty ? 'تفعيل قفل برمز PIN' : 'تغيير رمز القفل'), onPressed: () => askPin(context).then((_) => setState(() {})))),
        if (store.pin.isNotEmpty) TextButton(onPressed: () { store.setPin(''); setState(() {}); }, child: const Text('إزالة'))]),
      TextField(decoration: const InputDecoration(labelText: 'كود العائلة (للتذكيرات المشتركة)'), controller: TextEditingController(text: store.family), onChanged: (v) { store.family = v.trim(); store.sp.setString('fam', store.family); }),
      TextButton(onPressed: () { store.family = 'f${Random().nextInt(1 << 30)}${Random().nextInt(1 << 30)}'; store.sp.setString('fam', store.family); setState(() {}); }, child: const Text('إنشاء كود عائلة جديد')),
      Wrap(children: [
        TextButton.icon(icon: const Icon(Icons.upload), label: const Text('نسخ احتياطي'), onPressed: () async { await Clipboard.setData(ClipboardData(text: jsonEncode(store.tasks.map((e) => e.toJson()).toList()))); msg = 'تم نسخ التذكيرات للحافظة، الصقها في ملف أو رسالة'; setState(() {}); }),
        TextButton.icon(icon: const Icon(Icons.download), label: const Text('استيراد'), onPressed: () async { final d = await Clipboard.getData('text/plain'); final n = store.importJson(d?.text ?? ''); msg = n < 0 ? 'الحافظة لا تحتوي نسخة صالحة' : 'تم استيراد $n تذكير'; setState(() {}); })]),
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
      if (t.rep != 0) Text('🔥 سلسلتك: ${streak(t)} يوم  •  التزام آخر 7 أيام: ${week(t)}%', style: const TextStyle(fontWeight: FontWeight.bold)),
      for (final e in nx) Text('• ${DateFormat('EEE d MMM yyyy – hh:mm a').format(e.$1)}   |   ${hs(e.$1)}'),
      for (var i = 0; i < t.subs.length; i++) CheckboxListTile(dense: true, controlAffinity: ListTileControlAffinity.leading, value: t.subs[i][0] == '1', title: Text(t.subs[i].substring(2)), onChanged: (v) { t.subs[i] = '${v! ? 1 : 0}|${t.subs[i].substring(2)}'; store.upsert(t); set(() {}); }),
      if (t.stock > 0) Text(t.stock <= 3 ? '⚠️ باقي ${t.stock} فقط — جهّز التجديد' : 'المتبقي: ${t.stock}', style: TextStyle(color: t.stock <= 3 ? Colors.red : null)),
      if (t.rep != 0) Wrap(spacing: 3, children: [for (final k in lastDays(t)) Tooltip(message: k.$1, child: Icon(k.$2 ? Icons.check_circle : Icons.cancel, size: 18, color: k.$2 ? green : Colors.red.shade300))]),
      SwitchListTile(title: const Text('مفعّل'), value: t.on, onChanged: (v) { t.on = v; store.upsert(t); set(() {}); }),
      Wrap(spacing: 8, children: [
        FilledButton.icon(icon: const Icon(Icons.edit), label: const Text('تعديل'), onPressed: () { Navigator.pop(c); edit(ctx, t); }),
        if (t.rep != 0) FilledButton.icon(icon: const Icon(Icons.local_fire_department), label: Text(t.dd.contains(dkey(DateTime.now())) ? 'إلغاء تم اليوم' : 'تم اليوم'), onPressed: () { final k = dkey(DateTime.now()); if (t.dd.contains(k)) { t.dd.remove(k); if (t.stock > 0) t.stock++; } else { t.dd.add(k); if (t.stock > 0) t.stock--; } store.upsert(t); set(() {}); }),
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
    final k = store.coords(), p = methods[store.pm].getParameters();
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
      Text('اتجاه القبلة: ${qibla(k).toStringAsFixed(0)}° من الشمال مع عقارب الساعة'),
      const Text('الأرقام = دقائق تقديم/تأخير عن الحساب. المدينة من الإعدادات.')]))));
  }
}

class AlarmScreen extends StatefulWidget { final T t; final int nid; const AlarmScreen(this.t, this.nid, {super.key}); @override State<AlarmScreen> createState() => _A(); }
class _A extends State<AlarmScreen> {
  @override
  void initState() { super.initState(); if (!isAnd) playSnd(widget.t.snd, loop: true); }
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

List<DateTime> pts(DateTime d) {
  final k = store.coords(), p = methods[store.pm].getParameters();
  if (store.asr == 1) p.madhab = Madhab.hanafi;
  final pt = PrayerTimes(Coordinates(k[0], k[1]), DateComponents.from(d), p), l = [pt.fajr, pt.dhuhr, pt.asr, pt.maghrib, pt.isha];
  return [for (var i = 0; i < 5; i++) l[i].toLocal().add(Duration(minutes: store.adj[i]))];
}
int dkey(DateTime d) => DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/ 86400000;
Set<int> expDays(T t, int back) => occ(t, DateTime.now().subtract(Duration(days: back)), back + 1).map((e) => dkey(e.$1)).toSet();
int streak(T t) {
  if (t.dd.isEmpty || t.rep == 0) return 0;
  final ex = expDays(t, 90), dn = t.dd.toSet(), today = dkey(DateTime.now());
  var n = 0;
  for (var k = today; k > today - 90; k--) {
    if (!ex.contains(k)) continue;
    if (dn.contains(k)) { n++; } else if (k != today) { break; }
  }
  return n;
}
int week(T t) {
  final ex = expDays(t, 6), dn = t.dd.toSet();
  return ex.isEmpty ? 0 : ex.where(dn.contains).length * 100 ~/ ex.length;
}
String when(T t) => t.due == 0 ? 'بدون موعد' : DateFormat('EEE d MMM – hh:mm a').format(DateTime.fromMillisecondsSinceEpoch(t.due));
Widget tile(BuildContext c, T t, {bool compact = false}) => ListTile(dense: compact,
  leading: Switch(value: t.on, activeColor: green, onChanged: (v) { t.on = v; store.upsert(t); }),
  title: Text(t.title, style: TextStyle(color: priColors[t.pri], decoration: t.done ? TextDecoration.lineThrough : null)),
  subtitle: Text('${when(t)}  •  ${t.due == 0 ? '' : '${repeats[t.rep]}  •  '}${cats[t.cat]}${t.alarm ? '  ⏰' : ''}${streak(t) > 0 ? '  🔥${streak(t)}' : ''}'),
  onTap: () => detail(c, t), trailing: const Icon(Icons.chevron_left));
Widget gridCard(BuildContext c, T t) => Card(child: InkWell(onTap: () => detail(c, t), child: Padding(padding: const EdgeInsets.all(10), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
  Row(children: [Expanded(child: Text(cats[t.cat], style: const TextStyle(color: gold, fontSize: 12))), Switch(value: t.on, onChanged: (v) { t.on = v; store.upsert(t); })]),
  Expanded(child: Text(t.title, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.bold, color: priColors[t.pri]))),
  Text(when(t), style: const TextStyle(fontSize: 12)), if (streak(t) > 0) Text('🔥 ${streak(t)} يوم')]))));
Widget viewBody(BuildContext c, List<T> l) {
  if (store.viewMode == 1) return GridView.count(crossAxisCount: MediaQuery.of(c).size.width > 700 ? 4 : 2, padding: const EdgeInsets.all(8), childAspectRatio: 1.1, children: [for (final t in l) gridCard(c, t)]);
  if (store.viewMode == 2) return ListView(children: [for (var i = 0; i < cats.length; i++) if (l.any((t) => t.cat == i)) ExpansionTile(initiallyExpanded: true, leading: const Icon(Icons.folder_outlined), title: Text('${cats[i]} (${l.where((t) => t.cat == i).length})'), children: [for (final t in l.where((t) => t.cat == i)) tile(c, t)])]);
  return ListView(padding: const EdgeInsets.all(12), children: [for (final t in l) store.viewMode == 3 ? tile(c, t, compact: true) : Card(child: tile(c, t))]);
}
List<T> templates2() => [
  tp(13, 'سورة الكهف والصلاة على النبي (الجمعة)', 'اقرأ سورة الكهف وأكثر من الصلاة على النبي ﷺ يوم الجمعة', 'نورٌ لك ما بين الجمعتين ✨', 8, 0, 3, days: [5]),
  tp(14, 'ساعة الإجابة (الجمعة)', 'اجتهد بالدعاء قبل المغرب فهي من أرجى ساعات الإجابة', 'ساعة لا يُردّ فيها دعاء 🤲', 16, 30, 3, days: [5]),
];

double qibla(List<double> k) {
  final p1 = k[0] * pi / 180, p2 = 21.4225 * pi / 180, dl = (39.8262 - k[1]) * pi / 180;
  return (atan2(sin(dl), cos(p1) * tan(p2) - sin(p1) * cos(dl)) * 180 / pi + 360) % 360;
}

class Tools extends StatelessWidget {
  const Tools({super.key});
  @override
  Widget build(BuildContext c) => DefaultTabController(length: 4, child: Scaffold(
    appBar: AppBar(title: const Text('أدواتي'), backgroundColor: green, foregroundColor: Colors.white,
      bottom: const TabBar(labelColor: Colors.white, unselectedLabelColor: Colors.white70, indicatorColor: gold, tabs: [Tab(text: 'السبحة'), Tab(text: 'الماء'), Tab(text: 'الورد'), Tab(text: 'التقويم')])),
    body: const TabBarView(children: [TasbihTab(), WaterTab(), QuranTab(), CalTab()])));
}

class TasbihTab extends StatefulWidget { const TasbihTab({super.key}); @override State<TasbihTab> createState() => _TT(); }
class _TT extends State<TasbihTab> {
  static const az = ['سبحان الله', 'الحمد لله', 'الله أكبر', 'لا إله إلا الله', 'أستغفر الله', 'اللهم صلِّ وسلِّم على نبينا محمد'];
  int i = 0, tg = 33;
  @override
  Widget build(BuildContext c) {
    final n = store.sp.getInt('tas$i') ?? 0;
    return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
      DropdownButton<int>(value: i, items: [for (var k = 0; k < az.length; k++) DropdownMenuItem(value: k, child: Text(az[k]))], onChanged: (v) => setState(() => i = v!)),
      Wrap(spacing: 6, children: [for (final g in [33, 99, 100, 1000]) ChoiceChip(label: Text('$g'), selected: tg == g, onSelected: (_) => setState(() => tg = g))]),
      const SizedBox(height: 16),
      Material(color: green, shape: const CircleBorder(), child: InkWell(customBorder: const CircleBorder(), onTap: () {
        store.sp.setInt('tas$i', n + 1); (n + 1) % tg == 0 ? HapticFeedback.heavyImpact() : HapticFeedback.lightImpact(); setState(() {});
      }, child: SizedBox(width: 200, height: 200, child: Center(child: Text('$n', style: const TextStyle(color: Colors.white, fontSize: 52, fontWeight: FontWeight.bold)))))),
      Text('الدورات المكتملة: ${n ~/ tg}'),
      TextButton(onPressed: () => setState(() => store.sp.setInt('tas$i', 0)), child: const Text('تصفير'))]));
  }
}

class WaterTab extends StatefulWidget { const WaterTab({super.key}); @override State<WaterTab> createState() => _WT(); }
class _WT extends State<WaterTab> {
  String get key => 'w${dkey(DateTime.now())}';
  @override
  Widget build(BuildContext c) {
    final n = store.sp.getInt(key) ?? 0, g = store.sp.getInt('wgoal') ?? 8;
    void goal(int v) => setState(() => store.sp.setInt('wgoal', v < 1 ? 1 : v));
    return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
      const Icon(Icons.water_drop, size: 64, color: Colors.blue),
      Text('$n / $g كوب  (${n * 250} مل)', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
      Padding(padding: const EdgeInsets.all(16), child: LinearProgressIndicator(value: (n / g).clamp(0, 1).toDouble(), minHeight: 12, color: Colors.blue)),
      Wrap(spacing: 8, children: [
        FilledButton.icon(icon: const Icon(Icons.add), label: const Text('شربت كوب'), onPressed: () => setState(() => store.sp.setInt(key, n + 1))),
        OutlinedButton(onPressed: n > 0 ? () => setState(() => store.sp.setInt(key, n - 1)) : null, child: const Text('تراجع'))]),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [const Text('الهدف اليومي (أكواب):'), IconButton(icon: const Icon(Icons.remove), onPressed: () => goal(g - 1)), Text('$g'), IconButton(icon: const Icon(Icons.add), onPressed: () => goal(g + 1))]),
      if (n >= g) const Text('ما شاء الله، حققت هدفك 💧')]));
  }
}

class QuranTab extends StatefulWidget { const QuranTab({super.key}); @override State<QuranTab> createState() => _QT(); }
class _QT extends State<QuranTab> {
  @override
  Widget build(BuildContext c) {
    final p = store.sp.getInt('qpage') ?? 0, g = store.sp.getInt('qgoal') ?? 5, left = 604 - p;
    void setPage(int v) => setState(() => store.sp.setInt('qpage', v.clamp(0, 604).toInt()));
    void setGoal(int v) => setState(() => store.sp.setInt('qgoal', v < 1 ? 1 : v));
    return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
      const Icon(Icons.menu_book, size: 64, color: green),
      Text('الصفحة $p من 604', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
      Padding(padding: const EdgeInsets.all(16), child: LinearProgressIndicator(value: p / 604, minHeight: 12, color: green)),
      Text(left <= 0 ? 'ما شاء الله، ختمت المصحف 🤍' : 'باقي $left صفحة • ختمة بعد حوالي ${(left / g).ceil()} يوم بوردك'),
      const SizedBox(height: 8),
      Wrap(spacing: 8, children: [
        FilledButton.icon(icon: const Icon(Icons.check), label: Text('قرأت وردي (+$g)'), onPressed: () => setPage(p + g)),
        OutlinedButton(onPressed: () => setPage(p + 1), child: const Text('+1 صفحة')),
        OutlinedButton(onPressed: () => setPage(p - 1), child: const Text('-1')),
        TextButton(onPressed: () => setPage(0), child: const Text('ختمة جديدة'))]),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [const Text('وردك اليومي (صفحات):'), IconButton(icon: const Icon(Icons.remove), onPressed: () => setGoal(g - 1)), Text('$g'), IconButton(icon: const Icon(Icons.add), onPressed: () => setGoal(g + 1))])]));
  }
}

class CalTab extends StatefulWidget { const CalTab({super.key}); @override State<CalTab> createState() => _CT(); }
class _CT extends State<CalTab> {
  int off = 0;
  @override
  Widget build(BuildContext c) {
    final now = DateTime.now(), m = DateTime(now.year, now.month + off, 1), dim = DateUtils.getDaysInMonth(m.year, m.month), by = <int, Set<String>>{};
    for (final t in store.tasks.where((t) => !t.del && !t.done && t.on)) {
      for (final e in occ(t, m, dim)) { if (e.$1.year == m.year && e.$1.month == m.month) by.putIfAbsent(e.$1.day, () => {}).add(t.title); }
    }
    final h = hj(DateTime(m.year, m.month, 15));
    return Column(children: [
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        IconButton(icon: const Icon(Icons.chevron_right), onPressed: () => setState(() => off--)),
        Text('${DateFormat('MMMM yyyy').format(m)}  •  ${hMonths[h.hMonth - 1]} ${h.hYear} هـ', style: const TextStyle(fontWeight: FontWeight.bold)),
        IconButton(icon: const Icon(Icons.chevron_left), onPressed: () => setState(() => off++))]),
      Row(children: [for (final x in const ['ح', 'ن', 'ث', 'ر', 'خ', 'ج', 'س']) Expanded(child: Center(child: Text(x)))]),
      Expanded(child: GridView.count(crossAxisCount: 7, children: [
        for (var i = 0; i < m.weekday % 7; i++) const SizedBox(),
        for (var d = 1; d <= dim; d++) InkWell(
          onTap: by[d] == null ? null : () => showDialog(context: c, builder: (_) => AlertDialog(title: Text('$d ${DateFormat('MMMM').format(m)}'), content: Text(by[d]!.join('\n')))),
          child: Container(margin: const EdgeInsets.all(2),
            decoration: BoxDecoration(border: Border.all(color: (m.year == now.year && m.month == now.month && d == now.day) ? gold : Colors.black12, width: 2), borderRadius: BorderRadius.circular(8)),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Text('$d', style: const TextStyle(fontWeight: FontWeight.bold)),
              Text('${hj(DateTime(m.year, m.month, d)).hDay}', style: const TextStyle(fontSize: 11, color: gold)),
              if (by[d] != null) const Icon(Icons.circle, size: 6, color: green)])))]))]);
  }
}

bool get isAnd => !kIsWeb && Platform.isAndroid;
bool get isWin => !kIsWeb && Platform.isWindows;

Future<void> askPin(BuildContext c) { final ctl = TextEditingController(); return showDialog(context: c, builder: (d) => AlertDialog(title: const Text('رمز القفل (4 أرقام أو أكثر)'), content: TextField(controller: ctl, obscureText: true, keyboardType: TextInputType.number, autofocus: true),
  actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')), FilledButton(onPressed: () { if (ctl.text.length >= 4) { store.setPin(ctl.text); Navigator.pop(d); } }, child: const Text('حفظ'))])); }

class Gate extends StatefulWidget { const Gate({super.key}); @override State<Gate> createState() => _G(); }
class _G extends State<Gate> {
  bool ok = store.pin.isEmpty;
  @override
  Widget build(BuildContext c) => ok ? const Home() : Scaffold(backgroundColor: green, body: Center(child: SizedBox(width: 260, child: Column(mainAxisSize: MainAxisSize.min, children: [
    const Icon(Icons.lock, size: 64, color: gold), const SizedBox(height: 16),
    TextField(obscureText: true, autofocus: true, textAlign: TextAlign.center, keyboardType: TextInputType.number, style: const TextStyle(color: Colors.white, fontSize: 24),
      decoration: const InputDecoration(hintText: 'أدخل رمز القفل', hintStyle: TextStyle(color: Colors.white54)), onChanged: (v) { if (v == store.pin) setState(() => ok = true); })]))));
}

List<(String, bool)> lastDays(T t) {
  final today = dkey(DateTime.now()), ex = expDays(t, 13).where((k) => k < today || t.dd.contains(k)).toList()..sort();
  return [for (final k in ex) (DateFormat('d/M').format(DateTime.fromMillisecondsSinceEpoch(k * 86400000, isUtc: true)), t.dd.contains(k))];
}

final qc = TextEditingController();
Widget quickAdd(BuildContext c) => Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 0), child: TextField(controller: qc, textInputAction: TextInputAction.done,
  decoration: const InputDecoration(prefixIcon: Icon(Icons.bolt, color: gold), hintText: 'إضافة سريعة: ذكّرني بكره 5 العصر أروح الدكتور', border: OutlineInputBorder(), isDense: true),
  onSubmitted: (v) { final t = parseQuick(v); if (t == null) return; store.upsert(t); qc.clear(); ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text('تمت الإضافة: ${t.title} — ${when(t)}'))); }));

T? parseQuick(String s) {
  const dg = '٠١٢٣٤٥٦٧٨٩';
  var x = s.split('').map((ch) => dg.contains(ch) ? '${dg.indexOf(ch)}' : ch).join().replaceAll(RegExp('[\u064B-\u0652]'), '');
  x = x.replaceFirst(RegExp(r'^\s*(ذكرني|فكرني|ذكريني)\s*(ب|بـ)?\s*'), '');
  final now = DateTime.now(); var day = DateTime(now.year, now.month, now.day); var hasDay = false;
  for (final e in const {'بعد بكره': 2, 'بعد بكرة': 2, 'بكره': 1, 'بكرة': 1, 'غدا': 1, 'النهارده': 0, 'النهاردة': 0, 'اليوم': 0}.entries) {
    if (x.contains(e.key)) { day = day.add(Duration(days: e.value)); x = x.replaceFirst(e.key, ' '); hasDay = true; break; }
  }
  if (!hasDay) {
    for (var i = 0; i < 7; i++) {
      if (x.contains(wd[i])) { var dl = (i + 1 - day.weekday + 7) % 7; if (dl == 0) dl = 7; day = day.add(Duration(days: dl)); x = x.replaceFirst(wd[i], ' '); hasDay = true; break; }
    }
  }
  final m = RegExp(r'(?:الساعة\s*)?(\d{1,2})(?::(\d{2}))?\s*(الفجر|الصبح|صباحا|الظهر|العصر|المغرب|مساء|بليل|الليل)?').firstMatch(x);
  int? hh, mi;
  if (m != null && (m.group(0)!.contains('الساعة') || m.group(2) != null || (m.group(3) ?? '').isNotEmpty)) {
    var h = int.parse(m.group(1)!); mi = int.tryParse(m.group(2) ?? '') ?? 0; final p = m.group(3) ?? '';
    if (const ['العصر', 'المغرب', 'مساء', 'بليل', 'الليل'].contains(p) && h < 12) h += 12;
    if (p == 'الظهر' && h < 6) h += 12;
    hh = h; x = x.replaceFirst(m.group(0)!, ' ');
  }
  final title = x.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (title.isEmpty) return null;
  final due = (!hasDay && hh == null) ? 0 : DateTime(day.year, day.month, day.day, hh ?? 9, mi ?? 0).millisecondsSinceEpoch;
  return T(DateTime.now().microsecondsSinceEpoch % 1000000000, title, '', due, [0, 15], 0, false, false, 0)..ct = DateTime.now().millisecondsSinceEpoch;
}
