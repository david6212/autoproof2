import 'package:flutter/material.dart';

/// How soon the driver has to act on a light.
enum LightUrgency {
  /// Stop where it is safe and do not drive on.
  stop,

  /// Fine to keep driving carefully; get it seen soon.
  soon,

  /// Information: a system is on, or a reminder.
  info,
}

extension LightUrgencyX on LightUrgency {
  String get heading => switch (this) {
        LightUrgency.stop => 'עצרו בהקדם במקום בטוח',
        LightUrgency.soon => 'אפשר להמשיך בזהירות, ולבדוק בקרוב',
        LightUrgency.info => 'מידע בלבד',
      };
}

/// The colour a light is usually shown in. Red and amber follow the
/// ISO 2575 convention most makers use; green and blue mean a system is on.
enum LightColor { red, amber, green, blue }

/// One dashboard light: what it means and what to do.
///
/// **Generic on purpose.** The meanings follow ISO 2575, the standard most
/// makers draw their symbols from, and the advice is the conservative common
/// ground. The icon is our own drawing, not the maker's symbol, and the
/// screen says so: the owner's manual for the car in front of them is the
/// authority, and every entry sends them there for anything specific.
class WarningLight {
  const WarningLight({
    required this.id,
    required this.name,
    required this.color,
    required this.urgency,
    required this.meaning,
    required this.whatToDo,
    this.icon,
    this.badge,
  });

  final String id;
  final String name;
  final LightColor color;
  final LightUrgency urgency;
  final String meaning;
  final String whatToDo;

  /// Either an icon, or short text for lights that are lettered on the
  /// dashboard too (ABS, ESC).
  final IconData? icon;
  final String? badge;
}

const warningLights = <WarningLight>[
  // ---- stop -------------------------------------------------------------
  WarningLight(
    id: 'oil_pressure',
    name: 'לחץ שמן מנוע',
    icon: Icons.oil_barrel_outlined,
    color: LightColor.red,
    urgency: LightUrgency.stop,
    meaning: 'לחץ השמן במנוע נמוך מדי. נסיעה כך עלולה להרוס את המנוע.',
    whatToDo: 'עצרו במקום בטוח וכבו את המנוע. בדקו את מפלס השמן. '
        'אם המפלס תקין והנורה לא כבתה, אל תמשיכו לנסוע והזמינו גרירה.',
  ),
  WarningLight(
    id: 'coolant_temp',
    name: 'טמפרטורת מנוע גבוהה',
    icon: Icons.thermostat,
    color: LightColor.red,
    urgency: LightUrgency.stop,
    meaning: 'המנוע מתחמם יותר מדי.',
    whatToDo: 'עצרו במקום בטוח וכבו את המנוע. '
        'אל תפתחו את מכסה הרדיאטור או את מיכל נוזל הקירור כשהמנוע חם. '
        'אחרי שהתקרר, בדקו את מפלס נוזל הקירור ופנו למוסך.',
  ),
  WarningLight(
    id: 'brake_system',
    name: 'מערכת בלמים',
    badge: '(!)',
    color: LightColor.red,
    urgency: LightUrgency.stop,
    meaning: 'בלם היד משוך, או שיש בעיה במערכת הבלמים, למשל מפלס נמוך של נוזל בלמים.',
    whatToDo: 'ודאו שבלם היד שוחרר. אם הנורה נשארת דולקת, עצרו במקום בטוח, '
        'אל תמשיכו לנסוע ופנו למוסך או לגרירה.',
  ),
  WarningLight(
    id: 'battery_charge',
    name: 'מערכת טעינה',
    icon: Icons.battery_alert_outlined,
    color: LightColor.red,
    urgency: LightUrgency.stop,
    meaning: 'המצבר לא נטען בזמן הנסיעה. הרכב נוסע על המצבר בלבד ועלול להיעצר.',
    whatToDo: 'כבו צרכנים שאינם הכרחיים, כמו מיזוג ורדיו. '
        'סעו ישירות למוסך קרוב, או עצרו והזמינו עזרה אם הדרך ארוכה.',
  ),
  WarningLight(
    id: 'master_warning',
    name: 'אזהרה כללית',
    icon: Icons.warning_amber_rounded,
    color: LightColor.red,
    urgency: LightUrgency.stop,
    meaning: 'מערכת ברכב מדווחת על תקלה. ברכבים היברידיים וחשמליים היא '
        'יכולה להתייחס גם למערכת ההנעה.',
    whatToDo: 'קראו את ההודעה שמופיעה בצג. אם ההודעה מורה לעצור, '
        'עצרו במקום בטוח. אם אין הודעה, פנו לספר הרכב.',
  ),
  WarningLight(
    id: 'door_open',
    name: 'דלת, מכסה מנוע או תא מטען פתוחים',
    icon: Icons.sensor_door_outlined,
    color: LightColor.red,
    urgency: LightUrgency.stop,
    meaning: 'אחת הדלתות, מכסה המנוע או תא המטען לא סגורים עד הסוף.',
    whatToDo: 'עצרו במקום בטוח וסגרו היטב.',
  ),
  // ---- soon -------------------------------------------------------------
  WarningLight(
    id: 'check_engine',
    name: 'תקלת מנוע (Check Engine)',
    icon: Icons.settings_suggest_outlined,
    color: LightColor.amber,
    urgency: LightUrgency.soon,
    meaning: 'מחשב המנוע זיהה תקלה במנוע או במערכת הפליטה.',
    whatToDo: 'דולקת קבוע: פנו למוסך לאבחון בקרוב. '
        'מהבהבת: האטו, הימנעו מהאצות חזקות ופנו למוסך מיד, '
        'כי זה עלול לפגוע בממיר הקטליטי.',
  ),
  WarningLight(
    id: 'airbag',
    name: 'כריות אוויר',
    icon: Icons.airline_seat_recline_normal,
    color: LightColor.red,
    urgency: LightUrgency.soon,
    meaning: 'יש תקלה במערכת כריות האוויר, וייתכן שהן לא ייפתחו בתאונה.',
    whatToDo: 'אפשר לנסוע, אבל פנו למוסך בהקדם.',
  ),
  WarningLight(
    id: 'power_steering',
    name: 'הגה כוח',
    icon: Icons.album_outlined,
    color: LightColor.amber,
    urgency: LightUrgency.soon,
    meaning: 'יש תקלה בסיוע ההגה, וההגה עלול להיות כבד.',
    whatToDo: 'נהגו בזהירות ובמהירות נמוכה ופנו למוסך. '
        'אם ההגה כבד מאוד, עצרו והזמינו עזרה.',
  ),
  WarningLight(
    id: 'abs',
    name: 'ABS',
    badge: 'ABS',
    color: LightColor.amber,
    urgency: LightUrgency.soon,
    meaning: 'מערכת מניעת נעילת הגלגלים לא פועלת. הבלמים עצמם ממשיכים לעבוד.',
    whatToDo: 'שמרו מרחק גדול יותר, במיוחד בכביש רטוב, ופנו למוסך בקרוב. '
        'אם גם נורת מערכת הבלמים דולקת, עצרו ואל תמשיכו.',
  ),
  WarningLight(
    id: 'tpms',
    name: 'לחץ אוויר בצמיגים',
    icon: Icons.tire_repair,
    color: LightColor.amber,
    urgency: LightUrgency.soon,
    meaning: 'לחץ האוויר באחד הצמיגים או יותר נמוך.',
    whatToDo: 'בדקו את לחץ האוויר בתחנת הדלק הקרובה, לפי המדבקה במשקוף הדלת. '
        'אם הנורה מהבהבת בהתנעה ואז נשארת דולקת, יש תקלה במערכת עצמה.',
  ),
  WarningLight(
    id: 'esc',
    name: 'בקרת יציבות',
    badge: 'ESC',
    color: LightColor.amber,
    urgency: LightUrgency.soon,
    meaning: 'מהבהבת בנסיעה: המערכת פועלת עכשיו כי יש החלקה. '
        'דולקת קבוע: המערכת כבויה או שיש בה תקלה.',
    whatToDo: 'כשהיא מהבהבת, האטו. אם היא דולקת קבוע ולא כיביתם אותה, '
        'פנו למוסך בקרוב.',
  ),
  WarningLight(
    id: 'brake_pads',
    name: 'בלאי רפידות בלמים',
    icon: Icons.radio_button_checked,
    color: LightColor.amber,
    urgency: LightUrgency.soon,
    meaning: 'רפידות הבלמים שחוקות.',
    whatToDo: 'קבעו תור להחלפה בקרוב.',
  ),
  WarningLight(
    id: 'glow_plug',
    name: 'מצתי להט (דיזל)',
    icon: Icons.local_fire_department_outlined,
    color: LightColor.amber,
    urgency: LightUrgency.soon,
    meaning: 'בהתנעה: המנוע מתחמם לפני ההתנעה. מהבהבת בנסיעה: תקלה במנוע.',
    whatToDo: 'בהתנעה, חכו שהנורה תכבה ורק אז התניעו. '
        'אם היא מהבהבת בנסיעה, פנו למוסך.',
  ),
  WarningLight(
    id: 'dpf',
    name: 'מסנן חלקיקים (DPF)',
    badge: 'DPF',
    color: LightColor.amber,
    urgency: LightUrgency.soon,
    meaning: 'מסנן החלקיקים ברכב דיזל מתמלא ולא הספיק לנקות את עצמו.',
    whatToDo: 'ספר הרכב מסביר איך לאפשר למסנן להתנקות, בדרך כלל בנסיעה רציפה. '
        'אם הנורה לא כבה, פנו למוסך.',
  ),
  WarningLight(
    id: 'adblue',
    name: 'AdBlue',
    badge: 'AdBlue',
    color: LightColor.amber,
    urgency: LightUrgency.soon,
    meaning: 'מפלס נוזל AdBlue נמוך, או שיש תקלה במערכת.',
    whatToDo: 'מלאו AdBlue בהקדם. ברכבים רבים, כשהמיכל מתרוקן, '
        'אי אפשר להתניע שוב עד שממלאים.',
  ),
  WarningLight(
    id: 'reduced_power',
    name: 'הספק מוגבל',
    icon: Icons.slow_motion_video,
    color: LightColor.amber,
    urgency: LightUrgency.soon,
    meaning: 'ברכב חשמלי או היברידי: ההספק הוגבל, למשל בגלל סוללה חלשה או חמה.',
    whatToDo: 'הטעינו את הרכב, או פנו למוסך אם הנורה לא כבה.',
  ),
  WarningLight(
    id: 'low_fuel',
    name: 'דלק נמוך',
    icon: Icons.local_gas_station_outlined,
    color: LightColor.amber,
    urgency: LightUrgency.soon,
    meaning: 'נשאר מעט דלק במיכל.',
    whatToDo: 'תדלקו בתחנה הקרובה.',
  ),
  WarningLight(
    id: 'lamp_failure',
    name: 'תקלת נורה חיצונית',
    icon: Icons.lightbulb_outline,
    color: LightColor.amber,
    urgency: LightUrgency.soon,
    meaning: 'אחת הנורות החיצוניות של הרכב לא דולקת.',
    whatToDo: 'בדקו איזו נורה כבתה והחליפו אותה.',
  ),
  WarningLight(
    id: 'washer_fluid',
    name: 'נוזל שמשות נמוך',
    icon: Icons.water_drop_outlined,
    color: LightColor.amber,
    urgency: LightUrgency.info,
    meaning: 'מיכל נוזל השמשות כמעט ריק.',
    whatToDo: 'מלאו נוזל שמשות.',
  ),
  WarningLight(
    id: 'service_due',
    name: 'הגיע מועד טיפול',
    icon: Icons.build_outlined,
    color: LightColor.amber,
    urgency: LightUrgency.info,
    meaning: 'הרכב מזכיר שהגיע מועד הטיפול התקופתי.',
    whatToDo: 'קבעו תור לטיפול. אחרי הטיפול המוסך מאפס את התזכורת.',
  ),
  WarningLight(
    id: 'rear_fog',
    name: 'פנס ערפל אחורי',
    icon: Icons.cloud,
    color: LightColor.amber,
    urgency: LightUrgency.info,
    meaning: 'פנס הערפל האחורי דולק.',
    whatToDo: 'כבו אותו כשאין ערפל, כי הוא מסנוור את מי שנוסע מאחוריכם.',
  ),
  // ---- info -------------------------------------------------------------
  WarningLight(
    id: 'seatbelt',
    name: 'חגורת בטיחות',
    icon: Icons.airline_seat_recline_extra,
    color: LightColor.red,
    urgency: LightUrgency.info,
    meaning: 'אחד הנוסעים לא חגור.',
    whatToDo: 'חגרו את כל הנוסעים.',
  ),
  WarningLight(
    id: 'ready',
    name: 'READY',
    badge: 'READY',
    color: LightColor.green,
    urgency: LightUrgency.info,
    meaning: 'ברכב היברידי או חשמלי: הרכב מוכן לנסיעה, גם אם המנוע שקט.',
    whatToDo: 'אין צורך לעשות דבר.',
  ),
  WarningLight(
    id: 'high_beam',
    name: 'אור גבוה',
    icon: Icons.highlight,
    color: LightColor.blue,
    urgency: LightUrgency.info,
    meaning: 'האור הגבוה דולק.',
    whatToDo: 'עברו לאור נמוך כשמתקרב רכב ממול או כשנוסעים אחרי רכב.',
  ),
  WarningLight(
    id: 'low_beam',
    name: 'אור נמוך',
    icon: Icons.light_mode_outlined,
    color: LightColor.green,
    urgency: LightUrgency.info,
    meaning: 'פנסי האור הנמוך דולקים.',
    whatToDo: 'אין צורך לעשות דבר.',
  ),
  WarningLight(
    id: 'turn_signals',
    name: 'איתות',
    icon: Icons.compare_arrows,
    color: LightColor.green,
    urgency: LightUrgency.info,
    meaning: 'האיתות פועל. אם הוא מהבהב מהר מהרגיל, אחת מנורות האיתות שרופה.',
    whatToDo: 'אם ההבהוב מהיר, בדקו את נורות האיתות.',
  ),
  WarningLight(
    id: 'cruise',
    name: 'בקרת שיוט',
    icon: Icons.speed,
    color: LightColor.green,
    urgency: LightUrgency.info,
    meaning: 'בקרת השיוט פועלת.',
    whatToDo: 'אין צורך לעשות דבר.',
  ),
  WarningLight(
    id: 'front_fog',
    name: 'פנסי ערפל קדמיים',
    icon: Icons.cloud_outlined,
    color: LightColor.green,
    urgency: LightUrgency.info,
    meaning: 'פנסי הערפל הקדמיים דולקים.',
    whatToDo: 'כבו אותם כשאין ערפל.',
  ),
  WarningLight(
    id: 'eco',
    name: 'מצב חסכוני (ECO)',
    icon: Icons.eco_outlined,
    color: LightColor.green,
    urgency: LightUrgency.info,
    meaning: 'מצב הנהיגה החסכוני פועל.',
    whatToDo: 'אין צורך לעשות דבר.',
  ),
];
