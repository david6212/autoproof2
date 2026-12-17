/// What the lights on a dashboard mean, and what a service replaces.
///
/// General knowledge in plain words, never a reading of somebody's car: the
/// app cannot see a dashboard. Colours and first steps follow the guidance of
/// National Highways and the RAC (UK), whose meaning is shared by the ISO
/// 2575 symbols every maker uses. **No service intervals here**, for the
/// reason in `CarDue.nextService`.
library;

enum Drive {
  petrol,
  diesel,
  hybrid,
  electric;

  /// From the registry's `sug_delek_nm`. Null when it says something else, and
  /// then nothing is filtered out.
  static Drive? fromRegistry(String? raw) {
    final s = (raw ?? '').trim();
    if (s.isEmpty) return null;
    final electric = s.contains('חשמל');
    final petrol = s.contains('בנזין');
    final diesel = s.contains('דיזל') || s.contains('סולר');
    if (s.contains('היבריד') || electric && (petrol || diesel)) return hybrid;
    if (electric) return Drive.electric;
    if (diesel) return Drive.diesel;
    return petrol ? Drive.petrol : null;
  }

  String get label => switch (this) {
        petrol => 'בנזין',
        diesel => 'דיזל',
        hybrid => 'היברידי',
        electric => 'חשמלי',
      };
}

enum LightLevel { stop, check, info }

enum LightGlyph {
  oil,
  temperature,
  brake,
  battery,
  steering,
  evFault,
  seatbelt,
  door,
  engine,
  abs,
  stability,
  tyre,
  airbag,
  fuel,
  particulate,
  adblue,
  glow,
  lowPower,
  highBeam,
  lowBeam,
  fog,
  cruise,
  ready,
}

const _burns = {Drive.petrol, Drive.diesel, Drive.hybrid};

class DashboardLight {
  const DashboardLight(this.glyph, this.level, this.name, this.meaning,
      this.action,
      {this.only});

  final LightGlyph glyph;
  final LightLevel level;
  final String name;
  final String meaning;
  final String action;

  /// The kinds of car that have it. Null is every car.
  final Set<Drive>? only;

  bool appliesTo(Drive? d) => d == null || only == null || only!.contains(d);
}

const dashboardLights = <DashboardLight>[
  DashboardLight(
      LightGlyph.oil,
      LightLevel.stop,
      'לחץ שמן מנוע',
      'לחץ השמן במנוע נמוך מדי. השמן הוא מה שמונע שחיקה של חלקי המנוע.',
      'עצרו במקום בטוח וכבו את המנוע. אל תמשיכו לנסוע, והזמינו גרירה או '
          'התייעצו עם מוסך.',
      only: _burns),
  DashboardLight(
      LightGlyph.temperature,
      LightLevel.stop,
      'חום מנוע או נוזל קירור',
      'המערכת מתחממת מדי, או שחסר נוזל קירור.',
      'עצרו במקום בטוח וכבו את המנוע. אל תפתחו את מכסה נוזל הקירור כשהוא חם, '
          'הנוזל עלול להתיז ולגרום לכוויות.'),
  DashboardLight(
      LightGlyph.brake,
      LightLevel.stop,
      'בלמים',
      'בלם החניה משולב, או שיש תקלה או חוסר נוזל במערכת הבלמים.',
      'בדקו שבלם החניה משוחרר. אם הנורה נשארת, עצרו במקום בטוח ואל תמשיכו '
          'לנסוע.'),
  DashboardLight(
      LightGlyph.battery,
      LightLevel.stop,
      'טעינת הסוללה',
      'הסוללה הקטנה (12 וולט) לא נטענת, והרכב עלול לכבות במהלך הנסיעה.',
      'כבו צרכנים שלא צריך, עצרו במקום בטוח והתייעצו עם מוסך או שירותי דרך.'),
  DashboardLight(
      LightGlyph.steering,
      LightLevel.stop,
      'הגה כוח',
      'יש תקלה בעזר להיגוי, וההגה עלול להיות כבד.',
      'אדום: עצרו במקום בטוח. כתום: סעו בזהירות למוסך.'),
  DashboardLight(
      LightGlyph.evFault,
      LightLevel.stop,
      'מערכת החשמל של הרכב',
      'יש תקלה במערכת ההנעה החשמלית או בסוללה הגדולה.',
      'עצרו במקום בטוח, כבו את הרכב ופנו לשירות של היצרן. אל תיגעו בכבלים '
          'כתומים. אם יש עשן או ריח, התרחקו והתקשרו 102.',
      only: {Drive.electric, Drive.hybrid}),
  DashboardLight(
      LightGlyph.seatbelt,
      LightLevel.stop,
      'חגורת בטיחות',
      'מישהו ברכב לא חגור.',
      'חגרו לפני שממשיכים.'),
  DashboardLight(LightGlyph.door, LightLevel.stop, 'דלת פתוחה',
      'דלת, תא מטען או מכסה מנוע לא סגורים עד הסוף.', 'עצרו במקום בטוח וסגרו.'),
  DashboardLight(
      LightGlyph.engine,
      LightLevel.check,
      'בדיקת מנוע',
      'מחשב המנוע זיהה תקלה. הסיבות רבות, מחיישן פשוט ועד בעיה במנוע.',
      'דולקת קבוע: קבעו בדיקה במוסך בהקדם. מהבהבת: האטו, הימנעו מהאצה וגשו '
          'למוסך הקרוב.',
      only: _burns),
  DashboardLight(
      LightGlyph.abs,
      LightLevel.check,
      'ABS',
      'המערכת שמונעת נעילת גלגלים בבלימה לא פעילה. הבלמים הרגילים עובדים.',
      'סעו בזהירות, שמרו מרחק וקבעו בדיקה. אם גם נורת הבלמים דולקת, עצרו.'),
  DashboardLight(
      LightGlyph.stability,
      LightLevel.check,
      'בקרת יציבות (ESP)',
      'מהבהבת: המערכת עובדת עכשיו כי הכביש חלק. קבועה: היא כבויה או תקולה.',
      'מהבהבת: האטו. קבועה: בדקו שלא כיביתם אותה בכפתור, ואם לא, קבעו בדיקה.'),
  DashboardLight(
      LightGlyph.tyre,
      LightLevel.check,
      'לחץ אוויר בצמיגים',
      'באחד הצמיגים הלחץ נמוך.',
      'האטו, בדקו את הצמיגים ומלאו אוויר לפי המדבקה שבדרך כלל נמצאת במשקוף '
          'דלת הנהג. אם הנורה חוזרת, ייתכן שיש תקר.'),
  DashboardLight(
      LightGlyph.airbag,
      LightLevel.check,
      'כריות אוויר',
      'יש תקלה במערכת כריות האוויר, וייתכן שהן לא ייפתחו בתאונה. ברכבים '
          'מסוימים הנורה אדומה.',
      'קבעו בדיקה במוסך בהקדם.'),
  DashboardLight(LightGlyph.fuel, LightLevel.check, 'דלק נמוך',
      'המכל קרוב לסיום.', 'תדלקו בהקדם.',
      only: _burns),
  DashboardLight(
      LightGlyph.particulate,
      LightLevel.check,
      'מסנן חלקיקים (DPF)',
      'המסנן שלוכד פיח מתמלא וצריך להתנקות בנסיעה רציפה.',
      'בדקו בספר הרכב איזו נסיעה נדרשת לניקוי. אם הנורה לא כבית, גשו למוסך.',
      only: {Drive.diesel}),
  DashboardLight(
      LightGlyph.adblue,
      LightLevel.check,
      'נוזל AdBlue',
      'הנוזל שמנקה את גזי הפליטה עומד להיגמר.',
      'מלאו לפני שהוא נגמר. ברכבים רבים המנוע לא יותנע בלי הנוזל.',
      only: {Drive.diesel}),
  DashboardLight(
      LightGlyph.glow,
      LightLevel.check,
      'חימום לפני התנעה',
      'מנוע דיזל קר מתחמם לפני ההתנעה.',
      'חכו שהנורה תכבה ואז התניעו. אם היא מהבהבת בנסיעה, קבעו בדיקה.',
      only: {Drive.diesel}),
  DashboardLight(
      LightGlyph.lowPower,
      LightLevel.check,
      'הספק מוגבל',
      'הרכב הגביל את הכוח, לרוב כי הסוללה חלשה, קרה או חמה מדי.',
      'סעו בנחת לעמדת טעינה. אם הסוללה טעונה והנורה נשארת, קבעו בדיקה.',
      only: {Drive.electric, Drive.hybrid}),
  DashboardLight(LightGlyph.highBeam, LightLevel.info, 'אור גבוה',
      'האור הגבוה דולק. הנורה כחולה.', 'עברו לאור נמוך כשיש רכב מולכם.'),
  DashboardLight(LightGlyph.lowBeam, LightLevel.info, 'אורות דולקים',
      'אורות הנסיעה דולקים.', 'אין מה לעשות.'),
  DashboardLight(LightGlyph.fog, LightLevel.info, 'פנסי ערפל',
      'פנסי הערפל דולקים. הקדמי ירוק והאחורי כתום.', 'כבו כשאין ערפל.'),
  DashboardLight(LightGlyph.cruise, LightLevel.info, 'בקרת שיוט',
      'הרכב שומר על המהירות שבחרתם.', 'לחיצה על הבלם מבטלת.'),
  DashboardLight(LightGlyph.ready, LightLevel.info, 'READY',
      'הרכב מוכן לנסיעה, גם כשלא שומעים מנוע.',
      'כבו את הרכב לפני שיוצאים ממנו.',
      only: {Drive.electric, Drive.hybrid}),
];

class ServicePart {
  const ServicePart(this.name, this.what, {this.only});
  final String name;
  final String what;
  final Set<Drive>? only;

  bool appliesTo(Drive? d) => d == null || only == null || only!.contains(d);
}

const serviceParts = <ServicePart>[
  ServicePart('שמן מנוע ומסנן שמן',
      'השמן משמן ומקרר את המנוע ומתלכלך עם הזמן. המסנן מחזיק את הלכלוך.',
      only: _burns),
  ServicePart('מסנן אוויר', 'מנקה את האוויר שנכנס למנוע.', only: _burns),
  ServicePart('מסנן מזגן', 'מנקה את האוויר שאתם נושמים ברכב.'),
  ServicePart('מסנן דלק', 'עוצר לכלוך לפני שהוא מגיע למנוע.', only: _burns),
  ServicePart('מצתים (פלאגים)',
      'מציתים את הדלק במנוע. מצת שחוק גורם לגמגום ולצריכת דלק גבוהה.',
      only: {Drive.petrol, Drive.hybrid}),
  ServicePart('רצועת תזמון',
      'מסנכרנת בין חלקי המנוע. אם היא נקרעת, המנוע עלול להינזק קשות. בחלק '
          'מהמנועים יש שרשרת במקום רצועה. בספר הרכב כתוב מה יש אצלכם.',
      only: _burns),
  ServicePart('נוזל קירור', 'שומר על חום תקין ומגן מפני חלודה.'),
  ServicePart('נוזל בלמים',
      'מעביר את הלחיצה מהדוושה לגלגלים. הוא סופג לחות עם הזמן, ולכן מחליפים '
          'אותו גם אם נסעתם מעט.'),
  ServicePart('רפידות וצלחות בלם',
      'נשחקות בכל בלימה. חריקה או רעידה בבלימה הן סיבה לבדוק.'),
  ServicePart('צמיגים', 'בודקים לחץ, שחיקה וגיל, ומחליפים ביניהם מקומות.'),
  ServicePart('סוללת 12 וולט',
      'מפעילה את האורות ואת המחשבים, ובמנוע רגיל גם את ההתנעה. יש אותה גם '
          'ברכב חשמלי.'),
];

/// Owner's manuals the maker publishes online. Each address was opened and
/// checked on 17/12/2026. Short because those are the ones that answered.
const _manuals = {
  'קיה': 'https://ownersmanual.kia.com',
  'יונדאי': 'https://ownersmanual.hyundai.com',
};

Uri? manualFor(String? make) {
  for (final e in _manuals.entries) {
    if ((make ?? '').contains(e.key)) return Uri.parse(e.value);
  }
  return null;
}
