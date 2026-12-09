// The early sellers list: the form under the hero on bonnetcheck.web.app.
//
// A marketplace opens with sellers, not buyers — a buyer who finds three
// listings does not come back. So before the app is opened to buyers, the
// page asks the people who are about to sell to leave a name and a number,
// and David gets a count of how many would actually come.
//
// What it promises, and what keeps each promise:
// - **No plate.** The plate check above may have just run, and its answer
//   fills in the make, model and year — but the plate itself is never part
//   of what is sent. The Firestore rules refuse any field not on the list.
// - **One message, then gone.** The consent box says so; the operator
//   deletes the list after the launch message.
// - **Nothing kept in the browser.** No storage, no cookies, no URL change —
//   same as plate-check.js.
//
// It writes through Firestore's REST endpoint rather than the SDK: one POST,
// no 300 KB library on the landing page. `createdAt` is set by the server
// (REQUEST_TIME), which is what the rule checks.
//
// Its own file because the site's CSP refuses inline scripts.
(function () {
  'use strict';

  var PROJECT = 'autoproof-8d827';
  // The web app's public Firebase key — the same one /app/ ships. It
  // identifies the project; the rules are what guard the data.
  var KEY = 'AIzaSyDKQTCzMEh2eCXq_iW7dAm1vvbOVUkQsAY';
  var ENDPOINT = 'https://firestore.googleapis.com/v1/projects/' + PROJECT +
    '/databases/(default)/documents:commit?key=' + KEY;
  var DOC_PREFIX = 'projects/' + PROJECT + '/databases/(default)/documents/waitlist/';

  // Must match firestore.rules `waitlistShape` exactly.
  var AREAS = ['צפון', 'חיפה והקריות', 'השרון', 'מרכז', 'תל אביב והסביבה',
    'ירושלים והסביבה', 'שפלה', 'דרום'];
  var WHEN = ['now', 'soon', 'later'];

  var section = document.getElementById('join');
  var form = document.getElementById('join-form');
  if (!section || !form) return;
  var f = {
    name: document.getElementById('j-name'),
    phone: document.getElementById('j-phone'),
    area: document.getElementById('j-area'),
    car: document.getElementById('j-car'),
    year: document.getElementById('j-year'),
    price: document.getElementById('j-price'),
    consent: document.getElementById('j-consent'),
  };
  var err = document.getElementById('join-err');
  var send = document.getElementById('join-send');
  var done = document.getElementById('join-done');
  var source = 'page';

  AREAS.forEach(function (a) {
    var o = document.createElement('option');
    o.value = a;
    o.textContent = a;
    f.area.appendChild(o);
  });

  // Called by plate-check.js's "זה הרכב שלכם?" card, with what the registry
  // said about the car. The plate is not passed, so it cannot be sent.
  document.addEventListener('bc:join', function (e) {
    var d = (e && e.detail) || {};
    if (d.car && !f.car.value) f.car.value = String(d.car).slice(0, 60);
    if (d.year && !f.year.value) f.year.value = String(d.year);
    source = 'check';
    section.scrollIntoView({ block: 'start', behavior: 'smooth' });
    setTimeout(function () { f.name.focus({ preventScroll: true }); }, 450);
  });

  // 050-1234567, 0501234567, +972 50 123 4567, 972501234567 → 0501234567.
  function phoneOf(s) {
    var d = String(s).replace(/\D/g, '');
    if (d.indexOf('972') === 0) d = '0' + d.slice(3);
    return d;
  }
  function intOf(s) {
    var d = String(s).replace(/[^\d]/g, '');
    return d ? parseInt(d, 10) : null;
  }
  function whenOf() {
    var r = form.querySelector('input[name="j-when"]:checked');
    return r ? r.value : null;
  }

  function setError(msg, field) {
    err.textContent = msg || '';
    err.hidden = !msg;
    if (field) field.focus();
  }

  // Firestore's REST value encoding.
  function str(v) { return { stringValue: v }; }
  function int(v) { return { integerValue: String(v) }; }

  function randomId() {
    var abc = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
    var bytes = new Uint8Array(20);
    crypto.getRandomValues(bytes);
    var id = '';
    for (var i = 0; i < bytes.length; i++) id += abc[bytes[i] % abc.length];
    return id;
  }

  var busy = false;
  form.addEventListener('submit', function (e) {
    e.preventDefault();
    if (busy) return;

    var name = f.name.value.trim().replace(/\s+/g, ' ');
    var phone = phoneOf(f.phone.value);
    var area = f.area.value;
    var when = whenOf();
    var car = f.car.value.trim().replace(/\s+/g, ' ');
    var year = intOf(f.year.value);
    var price = intOf(f.price.value);
    var thisYear = new Date().getFullYear();

    if (name.length < 2) return setError('איך לפנות אליכם? כתבו שם, לפחות שתי אותיות', f.name);
    if (name.length > 40) return setError('השם ארוך מדי — עד 40 תווים', f.name);
    if (!/^05\d{8}$/.test(phone)) return setError('מספר נייד ישראלי, למשל 050-1234567', f.phone);
    if (AREAS.indexOf(area) < 0) return setError('בחרו אזור', f.area);
    if (WHEN.indexOf(when) < 0) return setError('מתי אתם מתכננים למכור?', form.querySelector('input[name="j-when"]'));
    if (car.length > 60) return setError('יצרן ודגם — עד 60 תווים', f.car);
    if (year !== null && (year < 1950 || year > thisYear + 1)) return setError('שנת ייצור לא תקינה', f.year);
    if (price !== null && (price < 1000 || price > 5000000)) return setError('מחיר בשקלים, בין 1,000 ל-5,000,000', f.price);
    if (!f.consent.checked) return setError('כדי שנוכל להודיע לכם, צריך לסמן את ההסכמה', f.consent);
    setError(null);

    var fields = {
      name: str(name),
      phone: str(phone),
      area: str(area),
      when: str(when),
      source: str(source),
      consent: { booleanValue: true },
    };
    if (car) fields.car = str(car);
    if (year !== null) fields.year = int(year);
    if (price !== null) fields.price = int(price);

    var body = {
      writes: [{
        update: { name: DOC_PREFIX + randomId(), fields: fields },
        currentDocument: { exists: false },
        updateTransforms: [{ fieldPath: 'createdAt', setToServerValue: 'REQUEST_TIME' }],
      }],
    };

    busy = true;
    send.disabled = true;
    send.textContent = 'שולחים…';
    fetch(ENDPOINT, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(body),
    }).then(function (r) {
      if (!r.ok) throw new Error('http ' + r.status);
      form.hidden = true;
      done.hidden = false;
      done.focus();
    }).catch(function () {
      setError('ההרשמה לא נשלחה — אולי בעיית חיבור. נסו שוב בעוד רגע.');
    }).finally(function () {
      busy = false;
      send.disabled = false;
      send.textContent = 'הצטרפו לרשימה';
    });
  });
})();
