// The plate check on the landing page.
//
// A visitor types a plate and gets a real answer from the Ministry of
// Transport's open datasets without installing or signing up for anything.
// That answer is the strongest case the site can make for itself, so it is
// made on the first screen rather than described further down.
//
// Rules this file keeps (the same ones the app keeps):
// - The plate is never put in the address, never stored, never sent anywhere
//   but the registry query. The page says so beside the field.
// - Registry text is written with textContent, never innerHTML: it is data
//   from an outside source.
// - A dataset that did not answer is said to have not answered. It is never
//   shown as "nothing found".
// - Wording describes what the registry records, not the car's condition or
//   its owner.
//
// Its own file because the site's CSP refuses inline scripts.
(function () {
  'use strict';

  // data.gov.il refuses browser requests (CORS, since 18/08/2026); the
  // Worker passes the query through and nothing else. Same endpoint the web
  // app uses — see ApiConstants.govProxyHost.
  var API = 'https://sweet-breeze-97b0.davidmalede.workers.dev/api/3/action/datastore_search';
  var VEHICLES = '053cea08-09bc-40ec-8f7a-156f0677aff3';
  var HISTORY = '56063a99-8a3e-4ff4-912e-5966c0279bad';
  var RECALLS = '36bf1404-0be4-49d2-82dc-2f1ead4a8b93';
  var OFFROAD = '851ecab1-0622-4dbe-a6c7-f950cf82abf9';

  var SOURCE_NOTE = 'המידע נשאב ממאגר ממשלתי פתוח (data.gov.il), מאגרי משרד התחבורה. ' +
    'ייתכן שהוא חסר או שאינו מעודכן לרגע זה, והוא אינו ייעוץ משפטי ואינו אישור רשמי. ' +
    'במקרה של סתירה מול פרסום רשמי של המדינה — הפרסום הרשמי גובר.';

  var form = document.getElementById('plate-form');
  if (!form) return;
  var input = document.getElementById('plate-in');
  var go = document.getElementById('plate-go');
  var err = document.getElementById('plate-err');
  var out = document.getElementById('result');
  var hero = form.closest('.hero');

  // ---------- plate formatting (same grouping as PlateFormatter) ----------
  // 7 digits print 12-345-67; 8 digits print 123-45-678.
  function digitsOf(s) { return String(s).replace(/\D/g, '').slice(0, 8); }
  function grouped(d) {
    if (d.length === 8) return d.slice(0, 3) + '-' + d.slice(3, 5) + '-' + d.slice(5);
    var o = '';
    for (var i = 0; i < d.length; i++) {
      if (i === 2 || i === 5) o += '-';
      o += d.charAt(i);
    }
    return o;
  }
  input.addEventListener('input', function () {
    var d = digitsOf(input.value);
    input.value = grouped(d);
    setError(null);
  });

  function setError(msg) {
    if (msg) {
      err.textContent = msg;
      err.hidden = false;
      form.classList.add('plate--bad');
    } else {
      err.hidden = true;
      err.textContent = '';
      form.classList.remove('plate--bad');
    }
  }

  // ---------- small DOM helpers ----------
  function el(tag, cls, text) {
    var n = document.createElement(tag);
    if (cls) n.className = cls;
    if (text != null) n.textContent = text;
    return n;
  }
  var ICONS = {
    test: '<path d="M8 3h8M9 3v4l-4 9a3 3 0 0 0 2.7 4.3h8.6A3 3 0 0 0 19 16l-4-9V3" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/>',
    license: '<rect x="3" y="5" width="18" height="14" rx="2" fill="none" stroke="currentColor" stroke-width="2"/><path d="M7 10h6M7 14h10" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>',
    km: '<path d="M4 16a8 8 0 1 1 16 0" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"/><path d="M12 16l4-5" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>',
    road: '<path d="M7 21 10 3M17 21 14 3M12 6v2M12 11v2M12 16v2" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>',
    owner: '<circle cx="12" cy="8" r="4" fill="none" stroke="currentColor" stroke-width="2"/><path d="M4 21a8 8 0 0 1 16 0" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>',
    recall: '<path d="M12 3 2 20h20L12 3z" fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round"/><path d="M12 10v4M12 17v.5" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>',
    frame: '<path d="M4 7h16M4 17h16M7 4v16M17 4v16" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>',
    off: '<circle cx="12" cy="12" r="9" fill="none" stroke="currentColor" stroke-width="2"/><path d="M6 6l12 12" stroke="currentColor" stroke-width="2"/>'
  };
  function icon(name) {
    // Fixed markup from the table above — no registry text goes through here.
    var s = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
    s.setAttribute('viewBox', '0 0 24 24');
    s.setAttribute('aria-hidden', 'true');
    s.innerHTML = ICONS[name];
    return s;
  }

  // ---------- registry ----------
  function ask(resource, field, plate, limit) {
    var filters = {};
    filters[field] = Number(plate);
    var url = API + '?resource_id=' + resource +
      '&filters=' + encodeURIComponent(JSON.stringify(filters)) +
      '&limit=' + (limit || 5);
    var ctrl = typeof AbortController === 'function' ? new AbortController() : null;
    var timer = ctrl ? setTimeout(function () { ctrl.abort(); }, 15000) : null;
    return fetch(url, ctrl ? { signal: ctrl.signal } : undefined)
      .then(function (r) { if (!r.ok) throw new Error('http ' + r.status); return r.json(); })
      .then(function (j) {
        if (!j || j.success !== true) throw new Error('registry');
        var recs = (j.result && j.result.records) || [];
        return recs.filter(function (x) { return String(x[field]) === plate; });
      })
      .finally(function () { if (timer) clearTimeout(timer); });
  }

  // Each answer is kept as {ok, rows}: ok=false means "did not answer".
  function settle(p, step) {
    return p.then(function (rows) { mark(step, true); return { ok: true, rows: rows }; },
                  function () { mark(step, false); return { ok: false, rows: [] }; });
  }

  // ---------- progress ----------
  var STEPS = [
    ['reg', 'מרשם הרכבים'],
    ['hist', 'הטסט האחרון והקילומטראז\''],
    ['rec', 'ריקולים פתוחים'],
    ['off', 'רכבים שירדו מהכביש']
  ];
  function showSteps() {
    out.textContent = '';
    var ul = el('ul', 'steps');
    STEPS.forEach(function (s) {
      var li = el('li', null, s[1]);
      li.setAttribute('data-step', s[0]);
      ul.appendChild(li);
    });
    out.appendChild(ul);
    out.hidden = false;
  }
  function mark(step, ok) {
    var li = out.querySelector('[data-step="' + step + '"]');
    if (li) li.className = ok ? 'done' : 'skip';
  }

  // ---------- formatting registry values ----------
  function date(s) {
    var m = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(s || ''));
    return m ? m[3] + '/' + m[2] + '/' + m[1] : '';
  }
  function dayValue(s) {
    var m = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(s || ''));
    return m ? new Date(+m[1], +m[2] - 1, +m[3]) : null;
  }
  function onRoad(s) {
    var m = /^(\d{4})-(\d{1,2})/.exec(String(s || ''));
    return m ? Number(m[2]) + '/' + m[1] : '';
  }
  function km(n) { return Number(n).toLocaleString('en-US') + ' ק"מ'; }
  function clean(s) { return String(s == null ? '' : s).trim(); }

  // ---------- rendering ----------
  function fact(list, i, ico, label, value, note, warn) {
    var li = el('li', 'fact' + (warn ? ' fact--warn' : ''));
    li.style.setProperty('--i', i);
    var box = el('span', 'fact__ico');
    box.appendChild(icon(ico));
    li.appendChild(box);
    var t = el('span');
    t.appendChild(el('span', 'fact__k', label));
    t.appendChild(el('span', 'fact__v', value));
    if (note) t.appendChild(el('span', 'fact__n', note));
    li.appendChild(t);
    list.appendChild(li);
  }

  function render(plate, base, hist, rec, off) {
    var v = base;
    var h = hist.rows[0];
    var gone = off.rows[0];

    var card = el('article', 'rc');
    var head = el('div', 'rc__head');
    var titles = el('div');
    titles.appendChild(el('span', 'rc__kicker', 'מה רשום במרשם על הרכב הזה'));
    var name = [clean(v.tozeret_nm), clean(v.kinuy_mishari) || clean(v.degem_nm)]
      .filter(Boolean).join(' ');
    var year = clean(v.shnat_yitzur);
    titles.appendChild(el('h2', 'rc__title', name + (year ? ' · ' + year : '')));
    var sub = [clean(v.tzeva_rechev), clean(v.sug_delek_nm)].filter(Boolean).join(' · ');
    if (sub) titles.appendChild(el('p', 'rc__sub', sub));
    head.appendChild(titles);
    head.appendChild(el('span', 'rc__plate', grouped(plate)));
    card.appendChild(head);

    var list = el('ul', 'facts');
    var i = 0;

    var test = date(v.mivchan_acharon_dt);
    fact(list, i++, 'test', 'טסט אחרון', test || 'לא רשום במאגר');

    var exp = dayValue(v.tokef_dt);
    if (exp) {
      var valid = exp >= new Date(new Date().toDateString());
      fact(list, i++, 'license', 'רישיון הרכב', (valid ? 'בתוקף עד ' : 'פג ב-') + date(v.tokef_dt),
        null, !valid);
    }

    // The four answers the odometer dataset can give (see _OdometerCard).
    var kmValue, kmNote = null;
    if (!hist.ok) {
      kmValue = 'לא הצלחנו לקבל כרגע';
    } else if (!h) {
      kmValue = 'אין קריאה במאגר';
      kmNote = 'המאגר הציבורי לא כולל קריאת מד אוץ לרכב הזה';
    } else if (Number(h.kilometer_test_aharon) > 0) {
      kmValue = km(h.kilometer_test_aharon);
    } else {
      kmValue = 'טרם נרשמה קריאה';
      kmNote = 'הרכב טרם עבר טסט';
    }
    fact(list, i++, 'km', 'קילומטראז\' בטסט האחרון', kmValue, kmNote);

    var road = onRoad(v.moed_aliya_lakvish);
    if (road) fact(list, i++, 'road', 'עלה לכביש', road);

    if (clean(v.baalut)) fact(list, i++, 'owner', 'סוג בעלות נוכחי', clean(v.baalut));

    if (!rec.ok) {
      fact(list, i++, 'recall', 'ריקולים פתוחים', 'לא הצלחנו לבדוק כרגע');
    } else if (rec.rows.length === 0) {
      fact(list, i++, 'recall', 'ריקולים פתוחים', 'אין ריקול פתוח במאגר');
    } else {
      var what = rec.rows.map(function (r) { return clean(r.SUG_TAKALA) || clean(r.TEUR_TAKALA); })
        .filter(Boolean).slice(0, 2).join(' · ');
      fact(list, i++, 'recall', 'ריקולים פתוחים',
        rec.rows.length === 1 ? 'ריקול פתוח אחד' : rec.rows.length + ' ריקולים פתוחים',
        (what ? what + ' — ' : '') + 'כדאי לבדוק מול היבואן אם בוצע', true);
    }

    if (hist.ok && h) {
      var changed = h.shinui_mivne_ind === 1 || h.shinui_mivne_ind === '1';
      fact(list, i++, 'frame', 'שינוי מבנה', changed ? 'דווח שינוי מבנה למשרד התחבורה' : 'לא דווח שינוי מבנה',
        null, changed);
    }

    if (gone) {
      fact(list, i++, 'off', 'מאגר הרכבים שירדו מהכביש',
        'הרכב רשום במאגר' + (date(gone.bitul_dt) ? ' · ' + date(gone.bitul_dt) : ''), null, true);
    } else if (!off.ok) {
      fact(list, i++, 'off', 'מאגר הרכבים שירדו מהכביש', 'לא הצלחנו לבדוק כרגע');
    }

    card.appendChild(list);
    card.appendChild(el('p', 'rc__src', SOURCE_NOTE));

    // What to do with it: one path for a buyer, one for an owner. The
    // second is the reason the check is on this page — an owner who has just
    // seen their car's record laid out is one step from a listing that
    // shows it.
    var next = el('div', 'next');
    next.appendChild(nextCard('קונים את הרכב?',
      'באפליקציה: מודעות קודמות של אותו רכב, השוואה מול רכבים אחרים, ומכוני בדיקה מורשים לפי מרחק.',
      'להמשך הבדיקה', false));
    // Before launch the owner's path is the early sellers list (join.js).
    // It is handed what the registry said — make, model, year — and never
    // the plate, so the plate cannot end up in what that form sends.
    var own = nextCard('זה הרכב שלכם?',
      'מתכננים למכור? הצטרפו לרשימת המוכרים הראשונים. ביום שהאפליקציה תיפתח לקונים נשלח לכם הודעה, והמודעה שלכם תהיה שם לפני כולם.',
      'הצטרפו לרשימת המוכרים', true, function () {
        document.dispatchEvent(new CustomEvent('bc:join', {
          detail: { car: name, year: year || null },
        }));
      });
    var keep = el('a', 'next__alt', 'או שמרו את הרכב באפליקציה ועקבו אחרי טיפולים');
    keep.href = '/app/';
    own.appendChild(keep);
    next.appendChild(own);
    card.appendChild(next);

    var again = el('button', 'rc__again', 'בדיקת רכב אחר');
    again.type = 'button';
    again.addEventListener('click', function () {
      reset();
      input.value = '';
      input.focus();
      form.scrollIntoView({ block: 'center', behavior: 'smooth' });
    });
    card.appendChild(again);

    out.textContent = '';
    out.appendChild(card);
  }

  function nextCard(title, body, cta, own, onTap) {
    var c = el('div', 'next__c' + (own ? ' next__c--own' : ''));
    c.appendChild(el('h3', null, title));
    c.appendChild(el('p', null, body));
    var a;
    if (onTap) {
      a = el('button', 'btn btn--sm btn--go', cta);
      a.type = 'button';
      a.addEventListener('click', onTap);
    } else {
      a = el('a', 'btn btn--sm btn--go', cta);
      a.href = '/app/';
    }
    c.appendChild(a);
    return c;
  }

  function miss(title, body) {
    out.textContent = '';
    var box = el('div', 'miss');
    box.appendChild(el('h3', null, title));
    box.appendChild(el('p', null, body));
    out.appendChild(box);
    out.hidden = false;
  }

  function reset() {
    out.hidden = true;
    out.textContent = '';
    if (hero) hero.classList.remove('has-result');
  }

  // ---------- the check ----------
  var busy = false;
  form.addEventListener('submit', function (e) {
    e.preventDefault();
    if (busy) return;
    var plate = digitsOf(input.value);
    if (plate.length < 7) {
      setError('מספר רישוי חייב להיות 7 או 8 ספרות');
      input.focus();
      return;
    }
    setError(null);
    reset();
    busy = true;
    go.disabled = true;
    go.textContent = 'בודקים…';
    showSteps();

    var reg = settle(ask(VEHICLES, 'mispar_rechev', plate, 5), 'reg');
    var hist = settle(ask(HISTORY, 'mispar_rechev', plate, 5), 'hist');
    var rec = settle(ask(RECALLS, 'MISPAR_RECHEV', plate, 20), 'rec');
    var off = settle(ask(OFFROAD, 'mispar_rechev', plate, 5), 'off');

    Promise.all([reg, hist, rec, off]).then(function (a) {
      var r = a[0], h = a[1], c = a[2], o = a[3];
      // A scrapped car is not in the active registry; the off-road record
      // carries the same fields, so it stands in as the base.
      var base = r.rows[0] || o.rows[0];
      if (!base) {
        if (!r.ok) {
          miss('לא הצלחנו להגיע למרשם', 'שירות הנתונים של משרד התחבורה לא ענה כרגע. נסו שוב בעוד רגע.');
        } else {
          miss('המספר לא נמצא במרשם', 'לא מצאנו רכב עם המספר ' + grouped(plate) +
            ' במאגר הרכבים הפעילים ולא ברכבים שירדו מהכביש. כדאי לבדוק שוב את הספרות.');
        }
        return;
      }
      // Keep the progress list on screen for a beat, so the reader sees
      // what was checked before the answer replaces it.
      setTimeout(function () {
        if (hero) hero.classList.add('has-result');
        render(plate, base, h, c, o);
        out.scrollIntoView({ block: 'start', behavior: 'smooth' });
      }, 350);
    }).finally(function () {
      busy = false;
      go.disabled = false;
      go.textContent = 'בדקו את הרכב';
    });
  });
})();
