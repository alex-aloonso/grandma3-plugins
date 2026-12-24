/**
 * MA3 PROTECT - servidor de licencias v1 (Google Apps Script) - Alex Alonso Del Hoyo
 *
 * Despliegue: Implementar > Aplicacion web > Ejecutar como: yo > Acceso: cualquier persona.
 * Propiedades del script (Configuracion del proyecto > Propiedades del script):
 *   RSA_PRIVATE_KEY  clave privada RSA-2048 en PEM PKCS#8 (la genera tools/keygen.py)
 *   KID              identificador de la clave (por defecto "1")
 *   LICENSES_SHEET   nombre de la pestana de licencias (por defecto "LICENSES")
 *   GOOGLE_CLIENT_ID / GOOGLE_CLIENT_SECRET   credenciales de Google de ShowCloud (accion gclient)
 * Ejecuta setup() una vez para crear las pestanas y las columnas nuevas.
 *
 * Acciones (POST o GET):  action=activate | refresh | gclient
 *   license, product, nonce(hex 16-64), vid, pid, serial, mfr, model, label, station, os, ver
 * Respuesta (text/plain):  "OK\n<token>"  o  "ERR_<CODIGO>"
 *
 * Reglas: ver claude/diseno-licencias-usb.md (en el proyecto GrandMA3).
 *
 * AMPLIACION 2026-12-23 - CATALOGO DE PLUGINS DE PAGO (Alonso Plugins). No cambia activate, refresh ni gclient.
 *   action=catalog  (mismos parametros que refresh)  -> "OK\t<hora>\t<cliente>\t<hasta>\t<tipo>" + una fila por plugin
 *   action=package  (+ id, version)                  -> "OK\n<XML en base64>"
 *   Solo con licencia activa y vigente, USB YA vinculado a esa licencia y solo los plugins incluidos en su PRODUCT_ID.
 *   Hoja CATALOGO (columnas: id, name, category, product, version, date, ma3_min, ma3_max, size, sha256, guid,
 *   changelog, sigRaw, sigDer, fileId). Los XML estan en una carpeta PRIVADA de Drive (propiedad PREMIUM_FOLDER_ID).
 *   Administracion (tools/push_premium.py): POST JSON {secret, op: list|put|remove, ...} con ADMIN_SECRET.
 *   Primera vez: ejecuta setupCatalogo() desde el editor.
 * NUNCA borres filas de licencias: pon STATUS=REVOKED (asi el cliente recibe un token firmado de revocacion).
 */

var SPEC = 'v1';
var OFFLINE_MAX_DAYS = 180;
var MIN_KEY_LEN = 20;
var FAIL_LIMIT_PER_MIN = 40;
var FAR_FUTURE = 4102444799; // 2099-12-31
var APP_PRODUCT = 'ALONSOPLUGINS';      // Alonso Plugins: cualquier licencia valida puede registrarse (la licencia es opcional)
var CATALOG_SHEET = 'CATALOGO';
var CAT_COLS = ['id', 'name', 'category', 'product', 'version', 'date', 'ma3_min', 'ma3_max', 'size', 'sha256',
  'guid', 'changelog', 'sigRaw', 'sigDer', 'fileId'];

var LIC_COLS = ['LICENSE', 'LICENSE_ID', 'CUSTOMER', 'PRODUCT_ID', 'STATUS', 'TYPE', 'VALID_FROM', 'VALID_UNTIL',
  'FEATURES', 'MAX_USB', 'OFFLINE_DAYS', 'NOTES'];
var BIND_COLS = ['BINDING_ID', 'LICENSE_ID', 'USB_HASH', 'VID', 'PID', 'SERIAL', 'MANUFACTURER', 'PRODUCT', 'LABEL',
  'FIRST_SEEN', 'LAST_SEEN', 'LAST_STATION', 'OS', 'STATUS', 'NOTES'];
var DENY_COLS = ['VID', 'PID', 'SERIAL', 'MOTIVO'];
var EVENT_COLS = ['FECHA', 'LICENSE_ID', 'ACCION', 'RESULTADO', 'USB_HASH', 'ESTACION', 'VERSION'];

var BUILTIN_DENY = {
  '0123456789ABCDEF': 1, '1234567890ABCDEF': 1, 'ABCDEF0123456789': 1, '123456789ABC': 1, '1234567890': 1,
  '12345678': 1, '123456789': 1, 'FFFFFFFFFFFF': 1, 'FFFFFFFF': 1, 'AAAAAAAAAAAA': 1
};

/* ------------------------------------------------------------------ entrada */

var CODE_VERSION = 'MA3PROTECT-ALONSO 0.6.6 (catalog+package+admin)';
function doGet(e) {
  var p = (e && e.parameter) || {};
  // abrir la URL /exec en el navegador (sin parametros) dice que version del codigo esta publicada
  if (!p.action) return respond_(CODE_VERSION);
  return respond_(handle_(p));
}
function doPost(e) {
  // administracion del catalogo: cuerpo JSON (text/plain) con ADMIN_SECRET; el resto, formulario como siempre
  var raw = e && e.postData && e.postData.contents;
  if (raw && String(raw).replace(/^\s+/, '').charAt(0) === '{') return admin_(String(raw));
  return respond_(handle_((e && e.parameter) || {}));
}

function respond_(text) {
  return ContentService.createTextOutput(text).setMimeType(ContentService.MimeType.TEXT);
}

function handle_(p) {
  try {
    var action = String(p.action || '');
    if (action !== 'activate' && action !== 'refresh' && action !== 'gclient' && action !== 'catalog' && action !== 'package') return 'ERR_BADREQUEST';
    return process_(action, p);
  } catch (err) {
    try { log_('', 'EXCEPTION', String(err).substring(0, 200), '', '', ''); } catch (e2) {}
    return 'ERR_SERVER';
  }
}

/* --------------------------------------------------------------- utilidades */

function nowSec_() { return Math.floor(new Date().getTime() / 1000); }

function props_() { return PropertiesService.getScriptProperties(); }

function norm_(s) { return String(s === null || s === undefined ? '' : s).replace(/^\s+|\s+$/g, ''); }

function colKey_(s) { return norm_(s).toUpperCase().replace(/\s+/g, '_'); }

function stamp_(sec) { return Utilities.formatDate(new Date(sec * 1000), 'UTC', 'yyyy-MM-dd HH:mm:ss'); }

function toHex_(bytes) {
  var h = '';
  for (var i = 0; i < bytes.length; i++) {
    var b = bytes[i] & 255;
    h += (b < 16 ? '0' : '') + b.toString(16);
  }
  return h;
}

function sha256hex_(s) {
  return toHex_(Utilities.computeDigest(Utilities.DigestAlgorithm.SHA_256, s, Utilities.Charset.UTF_8));
}

function b64url_(dataOrBytes) {
  return Utilities.base64EncodeWebSafe(dataOrBytes).replace(/=+$/, '');
}

/** Lee una hoja: {sheet, idx: {COLUMNA: indice0}, rows: [[...]]} (sin cabecera). */
function table_(name) {
  var sh = SpreadsheetApp.getActiveSpreadsheet().getSheetByName(name);
  if (!sh) throw new Error('Falta la pestana ' + name);
  var vals = sh.getDataRange().getValues();
  var idx = {};
  var head = vals.length ? vals[0] : [];
  for (var c = 0; c < head.length; c++) idx[colKey_(head[c])] = c;
  return { sheet: sh, idx: idx, rows: vals.slice(1) };
}

function licSheetName_() { return props_().getProperty('LICENSES_SHEET') || 'LICENSES'; }

function toEpoch_(v, endOfDay) {
  if (v === '' || v === null || v === undefined) return null;
  var y, m, d;
  if (Object.prototype.toString.call(v) === '[object Date]') {
    var s = Utilities.formatDate(v, Session.getScriptTimeZone(), 'yyyy/MM/dd').split('/');
    y = +s[0]; m = +s[1]; d = +s[2];
  } else {
    var mt = String(v).match(/^\s*(\d{4})[\/\-.](\d{1,2})[\/\-.](\d{1,2})/);
    if (!mt) return null;
    y = +mt[1]; m = +mt[2]; d = +mt[3];
  }
  return Math.floor(Date.UTC(y, m - 1, d) / 1000) + (endOfDay ? 86399 : 0);
}

/* ---------------------------------------------------------- identidad USB v1 */

function evaluateIdentity_(vid, pid, serial) {
  vid = norm_(vid).toUpperCase(); pid = norm_(pid).toUpperCase(); serial = norm_(serial).toUpperCase();
  var r = { ok: false, vid: vid, pid: pid, serial: serial };
  function fail(code) { r.code = code; return r; }
  if (!/^[0-9A-F]{4}$/.test(vid)) return fail('no_vid');
  if (!/^[0-9A-F]{4}$/.test(pid)) return fail('no_pid');
  if (serial === '') return fail('no_serial');
  if (serial.indexOf('&') >= 0) return fail('serial_win');
  if (/[^A-Za-z0-9\-_.]/.test(serial)) return fail('serial_chars');
  if (serial.replace(/^0+/, '').length < 6) return fail('serial_corto');
  if (new Array(serial.length + 1).join(serial.charAt(0)) === serial) return fail('serial_igual');
  if (BUILTIN_DENY[serial]) return fail('serial_deny');
  r.ok = true;
  r.canon = vid + '|' + pid + '|' + serial;
  r.ghash = sha256hex_(SPEC + '|' + r.canon);
  return r;
}

function denied_(id) {
  var t = table_('USB_DENYLIST');
  for (var i = 0; i < t.rows.length; i++) {
    var r = t.rows[i];
    var v = pad4_(r[t.idx.VID]), p = pad4_(r[t.idx.PID]), s = norm_(r[t.idx.SERIAL]).toUpperCase();
    if (v === '' && p === '' && s === '') continue;
    if ((v === '' || v === id.vid) && (p === '' || p === id.pid) && (s === '' || s === id.serial)) return true;
  }
  return false;
}

/* ------------------------------------------------------------------ licencias */

function findLicense_(key, byLid) {
  var t = table_(licSheetName_());
  var want = norm_(key).toUpperCase();
  if (want.length < (byLid ? 3 : MIN_KEY_LEN)) return null;
  var col = byLid ? t.idx.LICENSE_ID : t.idx.LICENSE;
  for (var i = 0; i < t.rows.length; i++) {
    var r = t.rows[i];
    if (norm_(r[col]).toUpperCase() === want) {
      var lic = {
        t: t, rowNo: i + 2, row: r,
        customer: norm_(r[t.idx.CUSTOMER]),
        status: norm_(r[t.idx.STATUS]).toUpperCase(),
        prods: norm_(r[t.idx.PRODUCT_ID]).toUpperCase().split(/[,;]/).map(norm_).filter(function (x) { return x; }),
        feat: norm_(r[t.idx.FEATURES]).replace(/[\r\n]+/g, ' ') || 'ALL',
        nbf: toEpoch_(r[t.idx.VALID_FROM], false) || 0,
        exp: toEpoch_(r[t.idx.VALID_UNTIL], true) || FAR_FUTURE,
        max: parseInt(r[t.idx.MAX_USB], 10),
        offline: parseInt(r[t.idx.OFFLINE_DAYS], 10),
        lid: norm_(r[t.idx.LICENSE_ID])
      };
      if (!(lic.max >= 1)) lic.max = 1;
      if (!(lic.offline >= 1)) lic.offline = OFFLINE_MAX_DAYS;
      if (lic.offline > OFFLINE_MAX_DAYS) lic.offline = OFFLINE_MAX_DAYS;
      if (!lic.lid) {
        var n = (parseInt(props_().getProperty('LID_COUNTER'), 10) || 0) + 1;
        props_().setProperty('LID_COUNTER', String(n));
        lic.lid = 'L-' + ('000000' + n).slice(-6);
        t.sheet.getRange(lic.rowNo, t.idx.LICENSE_ID + 1).setValue(lic.lid);
      }
      return lic;
    }
  }
  return null;
}

function isActive_(lic) { return lic.status === 'ACTIVE' || lic.status === 'VALID'; }

/* ------------------------------------------------------------------- bindings */

function activeBindings_(lid) {
  var t = table_('USB_BINDINGS');
  var out = [];
  for (var i = 0; i < t.rows.length; i++) {
    var r = t.rows[i];
    if (norm_(r[t.idx.LICENSE_ID]) === lid && norm_(r[t.idx.STATUS]).toUpperCase() === 'ACTIVE') {
      out.push({ t: t, rowNo: i + 2, hash: norm_(r[t.idx.USB_HASH]), station: norm_(r[t.idx.LAST_STATION]),
        vid: norm_(r[t.idx.VID]), pid: norm_(r[t.idx.PID]), serial: norm_(r[t.idx.SERIAL]) });
    }
  }
  return out;
}

function boundElsewhere_(ghash, lid) {
  var t = table_('USB_BINDINGS');
  for (var i = 0; i < t.rows.length; i++) {
    var r = t.rows[i];
    if (norm_(r[t.idx.USB_HASH]) === ghash && norm_(r[t.idx.STATUS]).toUpperCase() === 'ACTIVE' &&
        norm_(r[t.idx.LICENSE_ID]) !== lid) return true;
  }
  return false;
}

/** Google Sheets convierte en numero lo que parece un numero ('0781' -> 781) y el USB deja de coincidir.
 *  El apostrofo obliga a guardarlo como texto (no forma parte del valor al leerlo). */
function txt_(v) { return "'" + v; }

function pad4_(v) { v = norm_(v).toUpperCase(); return v ? ('0000' + v).slice(-Math.max(4, v.length)) : v; }

/** Identidad VID|PID|SERIAL de una vinculacion. Si la hoja perdio ceros a la izquierda se recuperan
 *  comprobandolos contra USB_HASH, que si se guarda intacto. */
function bindingCanon_(b) {
  var vid = pad4_(b.vid), pid = pad4_(b.pid), serial = norm_(b.serial).toUpperCase();
  for (var z = 0, s = serial; z <= 32; z++, s = '0' + s) {
    var canon = vid + '|' + pid + '|' + s;
    if (sha256hex_(SPEC + '|' + canon) === b.hash) return canon;
  }
  return vid + '|' + pid + '|' + serial;
}

function rowFor_(cols, obj) { return cols.map(function (c) { return obj[c] === undefined ? '' : obj[c]; }); }

/* ---------------------------------------------------------------------- token */

/** Reconstruye el PEM aunque se haya pegado en una sola linea, con espacios o con \n literales. */
function normPem_(pem) {
  var s = String(pem).replace(/\\n/g, '\n');
  var m = s.match(/-----BEGIN ([A-Z ]+)-----([\s\S]*?)-----END \1-----/);
  if (!m) throw new Error('RSA_PRIVATE_KEY no tiene formato PEM (faltan las lineas BEGIN/END)');
  if (m[1] !== 'PRIVATE KEY') throw new Error('RSA_PRIVATE_KEY debe ser PKCS#8 (BEGIN PRIVATE KEY), no ' + m[1]);
  var body = m[2].replace(/[^A-Za-z0-9+\/=]/g, '');
  if (body.length < 1000) throw new Error('RSA_PRIVATE_KEY incompleta (' + body.length + ' caracteres de clave)');
  return '-----BEGIN PRIVATE KEY-----\n' + body.match(/.{1,64}/g).join('\n') + '\n-----END PRIVATE KEY-----\n';
}

function buildToken_(lic, st, usbHashes, nonce, iat) {
  var kid = props_().getProperty('KID') || '1';
  var pem = props_().getProperty('RSA_PRIVATE_KEY');
  if (!pem) throw new Error('Falta RSA_PRIVATE_KEY');
  var rck = Math.min(iat + lic.offline * 86400, lic.exp);
  var payload = ['MA3L1', 'kid=' + kid, 'lid=' + lic.lid, 'st=' + st, 'prod=' + lic.prods.join(','),
    'feat=' + lic.feat, 'nbf=' + lic.nbf, 'exp=' + lic.exp, 'iat=' + iat, 'rck=' + rck, 'max=' + lic.max,
    'usb=' + usbHashes.join(','), 'nonce=' + nonce,
    'cust=' + String(lic.customer || '').replace(/[\u0000-\u001f\u007f]+/g, ' ').replace(/^\s+|\s+$/g, '').substring(0, 60)].join('\n');
  var sig = Utilities.computeRsaSha256Signature(payload, normPem_(pem));
  return b64url_(payload) + '.' + b64url_(sig);
}

/* ---------------------------------------------------------------------- flujo */

function throttleKey_() { return 'fails:' + Math.floor(nowSec_() / 60); }

function tooManyFails_() {
  var v = CacheService.getScriptCache().get(throttleKey_());
  return (parseInt(v, 10) || 0) >= FAIL_LIMIT_PER_MIN;
}

function addFail_() {
  var c = CacheService.getScriptCache();
  var k = throttleKey_();
  c.put(k, String((parseInt(c.get(k), 10) || 0) + 1), 120);
}

function log_(lid, action, result, ghash, station, ver) {
  var sh = SpreadsheetApp.getActiveSpreadsheet().getSheetByName('EVENTS');
  if (!sh) return;
  sh.appendRow([stamp_(nowSec_()), lid, action, result, ghash, station, ver]);
}

function clip_(s, n) { return norm_(s).replace(/[\r\n\t]+/g, ' ').substring(0, n); }

function process_(action, p) {
  var key = norm_(p.license).toUpperCase();
  var product = norm_(p.product).toUpperCase();
  var nonce = norm_(p.nonce).toLowerCase();
  var station = clip_(p.station, 40), ver = clip_(p.ver, 20);
  // Sin clave (consola que funciona con la copia del token del USB): SOLO renovar, identificando la
  // licencia por su LICENSE_ID. Exige un USB ya vinculado (nunca crea vinculaciones).
  var lid = norm_(p.lid).toUpperCase();
  var byLid = key === '' && action === 'refresh' && /^L-[0-9]{1,12}$/.test(lid);
  if (!/^[A-Z0-9_.\-]{1,40}$/.test(product) || !/^[0-9a-f]{16,64}$/.test(nonce) || (key === '' && !byLid)) return 'ERR_BADREQUEST';
  if (tooManyFails_()) return 'ERR_BUSY';

  var lic = byLid ? findLicense_(lid, true) : findLicense_(key);
  if (!lic) { addFail_(); log_('', action, 'NOTFOUND', '', station, ver); return 'ERR_NOTFOUND'; }

  var now = nowSec_();

  if (!isActive_(lic)) {
    log_(lic.lid, action, 'INACTIVE', '', station, ver);
    if (action === 'refresh') return 'OK\n' + buildToken_(lic, 'REVOKED', [], nonce, now); // revocacion firmada
    return 'ERR_INACTIVE';
  }
  if (now > lic.exp) { log_(lic.lid, action, 'EXPIRED', '', station, ver); return 'ERR_EXPIRED'; }
  if (now < lic.nbf) { log_(lic.lid, action, 'NOTYET', '', station, ver); return 'ERR_INACTIVE'; }
  // Alonso Plugins no es un producto de la licencia: cualquier licencia valida puede usarlo (nunca para gclient)
  var appOk = product === APP_PRODUCT && action !== 'gclient';
  if (!appOk && lic.prods.indexOf('ALL') < 0 && lic.prods.indexOf(product) < 0) {
    log_(lic.lid, action, 'PRODUCT', '', station, ver); return 'ERR_PRODUCT';
  }

  var id = evaluateIdentity_(p.vid, p.pid, p.serial);
  if (!id.ok || denied_(id)) { log_(lic.lid, action, 'USBINVALID', '', station, ver); return 'ERR_USBINVALID'; }

  var lock = LockService.getScriptLock();
  lock.waitLock(20000);
  try {
    var bindings = activeBindings_(lic.lid);
    var mine = null;
    for (var i = 0; i < bindings.length; i++) if (bindings[i].hash === id.ghash) mine = bindings[i];

    if (action === 'gclient') {
      // credenciales de Google de ShowCloud: solo con licencia valida y un USB YA vinculado a ella
      if (!mine) { log_(lic.lid, action, 'GCLIENT_NOUSB', id.ghash, station, ver); return 'ERR_NOUSB'; }
      var gid = props_().getProperty('GOOGLE_CLIENT_ID'), gsec = props_().getProperty('GOOGLE_CLIENT_SECRET');
      if (!gid || !gsec) { log_(lic.lid, action, 'GCLIENT_SINCONFIG', id.ghash, station, ver); return 'ERR_SERVER'; }
      log_(lic.lid, action, 'OK', id.ghash, station, ver);
      return JSON.stringify({ ok: true, client_id: gid, client_secret: gsec });
    }

    if (action === 'catalog' || action === 'package') {
      // catalogo de plugins de pago: licencia valida + USB ya vinculado (nunca crea vinculaciones)
      if (!mine) { log_(lic.lid, action, 'NOUSB', id.ghash, station, ver); return 'ERR_NOUSB'; }
      var res;
      try { res = action === 'catalog' ? catalogText_(lic, now) : packageText_(lic, p); }
      catch (ex) { log_(lic.lid, action, 'SERVERERR', id.ghash, station, ver); console.error(String(ex)); return 'ERR_SERVER'; }
      log_(lic.lid, action, res.indexOf('OK') === 0 ? 'OK' : res.replace(/\s+/g, ' ').substring(0, 30), id.ghash, station, ver);
      return res;
    }

    if (mine) {
      var t = mine.t;
      t.sheet.getRange(mine.rowNo, t.idx.LAST_SEEN + 1).setValue(stamp_(now));
      t.sheet.getRange(mine.rowNo, t.idx.LAST_STATION + 1).setValue(station);
      // repara filas antiguas en las que la hoja convirtio estos datos a numero
      t.sheet.getRange(mine.rowNo, t.idx.VID + 1).setValue(txt_(id.vid));
      t.sheet.getRange(mine.rowNo, t.idx.PID + 1).setValue(txt_(id.pid));
      t.sheet.getRange(mine.rowNo, t.idx.SERIAL + 1).setValue(txt_(id.serial));
      if (mine.station !== '' && mine.station !== station) log_(lic.lid, action, 'STATION_CHANGE', id.ghash, station, ver);
    } else if (action === 'refresh') {
      // el USB ya no esta vinculado a esta licencia (dado de baja): el plugin debe dejar de funcionar
      log_(lic.lid, action, 'NOUSB', id.ghash, station, ver);
      return 'ERR_NOUSB';
    } else if (action === 'activate') {
      if (boundElsewhere_(id.ghash, lic.lid)) {
        log_(lic.lid, action, 'USBINUSE', id.ghash, station, ver);
        return 'ERR_USBINUSE';
      }
      if (bindings.length >= lic.max) {
        log_(lic.lid, action, 'USBLIMIT', id.ghash, station, ver);
        return 'ERR_USBLIMIT';
      }
      var bt = table_('USB_BINDINGS');
      var obj = {
        BINDING_ID: 'B-' + sha256hex_(lic.lid + '|' + id.ghash).substring(0, 10), LICENSE_ID: lic.lid, USB_HASH: id.ghash,
        VID: txt_(id.vid), PID: txt_(id.pid), SERIAL: txt_(id.serial), MANUFACTURER: clip_(p.mfr, 60), PRODUCT: clip_(p.model, 80),
        LABEL: clip_(p.label, 60), FIRST_SEEN: stamp_(now), LAST_SEEN: stamp_(now), LAST_STATION: station,
        OS: clip_(p.os, 20), STATUS: 'ACTIVE', NOTES: ''
      };
      bt.sheet.appendRow(rowFor_(BIND_COLS, obj));
      bindings = activeBindings_(lic.lid);
    }
    // el token lleva TODOS los USB activos de la licencia (salados con el LICENSE_ID)
    var hashes = bindings.map(function (b) {
      // el USB de esta peticion usa sus datos tal como llegan, no lo que haya en la hoja
      var canon = b.hash === id.ghash ? id.canon : bindingCanon_(b);
      return sha256hex_(SPEC + '|' + lic.lid + '|' + canon);
    });
    log_(lic.lid, action, mine ? 'OK' : (action === 'activate' ? 'BOUND' : 'OK_UNBOUND'), id.ghash, station, ver);
    return 'OK\n' + buildToken_(lic, 'OK', hashes, nonce, now);
  } finally {
    lock.releaseLock();
  }
}

/* --------------------------------------------------------------- administracion */

function ensureSheet_(name, cols) {
  var ss = SpreadsheetApp.getActiveSpreadsheet();
  var sh = ss.getSheetByName(name);
  if (!sh) sh = ss.insertSheet(name);
  var lastCol = sh.getLastColumn();
  var head = lastCol > 0 ? sh.getRange(1, 1, 1, lastCol).getValues()[0] : [];
  var have = {};
  head.forEach(function (h) { have[colKey_(h)] = true; });
  cols.forEach(function (c) {
    if (!have[c]) { head.push(c); sh.getRange(1, head.length).setValue(c); have[c] = true; }
  });
  return sh;
}

/** Crea las pestanas y anade las columnas nuevas (MAX_USB, OFFLINE_DAYS, LICENSE_ID) sin tocar tus datos. */
function setup() {
  ensureSheet_(licSheetName_(), LIC_COLS);
  ensureSheet_('USB_BINDINGS', BIND_COLS);
  ensureSheet_('USB_DENYLIST', DENY_COLS);
  ensureSheet_('EVENTS', EVENT_COLS);
}

/** Clave nueva de 25 caracteres (125 bits) en grupos de 5. */
function newKey_() {
  var alpha = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  var hex = (Utilities.getUuid() + Utilities.getUuid() + Utilities.getUuid()).replace(/-/g, '');
  var out = '';
  for (var i = 0; i < 25; i++) out += alpha.charAt(parseInt(hex.substr(i * 2, 2), 16) & 31);
  return out.match(/.{5}/g).join('-');
}

function nuevaClave() {
  SpreadsheetApp.getUi().alert('Clave nueva (copiala a la columna LICENSE):\n\n' + newKey_());
}

/** Lista las licencias cuya clave es demasiado corta para activarse (hay que regenerarlas). */
function auditarClaves() {
  var t = table_(licSheetName_());
  var weak = [];
  t.rows.forEach(function (r, i) {
    var k = norm_(r[t.idx.LICENSE]);
    if (k !== '' && k.length < MIN_KEY_LEN) weak.push('fila ' + (i + 2) + ': ' + k);
  });
  SpreadsheetApp.getUi().alert(weak.length ? 'Claves debiles (no activan):\n' + weak.join('\n') : 'Todas las claves son validas.');
}

function onOpen() {
  SpreadsheetApp.getUi().createMenu('MA3 Licencias')
    .addItem('Configurar hojas', 'setup')
    .addItem('Nueva clave', 'nuevaClave')
    .addItem('Auditar claves', 'auditarClaves')
    .addToUi();
}

/* ------------------------------------------------------- catalogo de plugins de pago */

function normProd_(x) { return String(x === null || x === undefined ? '' : x).toUpperCase().replace(/[^A-Z0-9]/g, ''); }

/** El plugin de pago (product) esta incluido en el PRODUCT_ID de la licencia (ALL o su nombre). */
function covers_(lic, product) {
  var want = normProd_(product);
  if (want === '') return false;
  for (var i = 0; i < lic.prods.length; i++) {
    var t = normProd_(lic.prods[i]);
    if (t === 'ALL' || t === want) return true;
  }
  return false;
}

function oneLine_(s) { return String(s === undefined || s === null ? '' : s).replace(/[\t\r\n]+/g, ' ').replace(/^\s+|\s+$/g, ''); }

function catalogSheet_() {
  var ss = SpreadsheetApp.getActiveSpreadsheet();
  var sh = ss.getSheetByName(CATALOG_SHEET) || ss.getSheetByName('Catalogo');
  if (!sh) throw new Error('Falta la pestana ' + CATALOG_SHEET + ': ejecuta setupCatalogo()');
  ensureHeader_(sh);
  return sh;
}

/** Si la pestana esta vacia (o sin cabecera), escribe la fila 1 con los nombres de las columnas. */
function ensureHeader_(sh) {
  if (String(sh.getRange(1, 1).getDisplayValue()).trim().toLowerCase() === 'id') return;
  if (sh.getLastRow() > 0 && String(sh.getRange(1, 1).getDisplayValue()).trim() !== '') {
    sh.insertRowBefore(1);   // hay datos sin cabecera: se coloca la cabecera encima
  }
  sh.getRange(1, 1, 1, CAT_COLS.length).setNumberFormat('@').setValues([CAT_COLS]);
}

/** Filas del catalogo como texto tal cual se ve (sin conversiones de numeros ni fechas). */
function readCatalog_() {
  var sh = catalogSheet_();
  var vals = sh.getDataRange().getDisplayValues();
  var out = [];
  for (var i = 1; i < vals.length; i++) {
    if (norm_(vals[i][0]) === '') continue;
    var o = { _row: i + 1 };
    for (var j = 0; j < CAT_COLS.length; j++) o[CAT_COLS[j]] = String(vals[i][j] === undefined ? '' : vals[i][j]);
    out.push(o);
  }
  return out;
}

function catalogText_(lic, now) {
  var until = lic.exp >= FAR_FUTURE ? '2099-12-31' : stamp_(lic.exp).substring(0, 10);
  var type = '';
  try { type = oneLine_(lic.row[lic.t.idx.TYPE]); } catch (e) {}
  var lines = ['OK\t' + new Date(now * 1000).toISOString().replace(/\.\d+Z$/, 'Z') + '\t' + oneLine_(lic.customer) + '\t' + until + '\t' + type];
  readCatalog_().forEach(function (r) {
    if (!covers_(lic, r.product)) return;
    lines.push(CAT_COLS.slice(0, 14).map(function (k) { return oneLine_(r[k]); }).join('\t'));
  });
  return lines.join('\n');
}

function packageText_(lic, p) {
  var id = norm_(p.id), ver = norm_(p.version);
  if (!/^[A-Za-z0-9_\-]+$/.test(id) || !/^\d+(\.\d+){3}$/.test(ver)) return 'ERR_BADREQUEST';
  var rows = readCatalog_();
  var r = null;
  for (var i = 0; i < rows.length; i++) if (rows[i].id === id && rows[i].version === ver) r = rows[i];
  if (!r || !covers_(lic, r.product)) return 'ERR_NOTFOUND';
  var bytes = DriveApp.getFileById(r.fileId).getBlob().getBytes();
  return 'OK\n' + Utilities.base64Encode(bytes);
}

/* ------------------------------------------------ administracion (tools/push_premium.py) */

function json_(o) { return ContentService.createTextOutput(JSON.stringify(o)).setMimeType(ContentService.MimeType.JSON); }

function admin_(raw) {
  try {
    var body = JSON.parse(raw);
    var props = props_();
    var secret = props.getProperty('ADMIN_SECRET');
    if (!secret || String(body.secret || '') !== secret) return json_({ ok: false, error: 'Not authorized' });
    var lock = LockService.getScriptLock();
    lock.waitLock(20000);
    try {
      var sh = catalogSheet_();
      var cat = readCatalog_();

      if (body.op === 'list') {
        return json_({ ok: true, items: cat.map(function (r) {
          return { id: r.id, version: r.version, sha256: r.sha256, product: r.product,
            row: CAT_COLS.slice(0, 14).map(function (k) { return oneLine_(r[k]); }).join('\t') };
        }) });
      }

      if (body.op === 'put') {
        var row = (body.row || []).map(oneLine_);
        if (row.length !== 14) return json_({ ok: false, error: 'La fila debe tener 14 columnas' });
        if (!/^[A-Za-z0-9_\-]+$/.test(row[0]) || !/^\d+(\.\d+){3}$/.test(row[4]) || !/^[0-9a-f]{64}$/.test(row[9])) {
          return json_({ ok: false, error: 'id, version o sha256 invalidos' });
        }
        var existing = null;
        for (var i = 0; i < cat.length; i++) if (cat[i].id === row[0] && cat[i].version === row[4]) existing = cat[i];
        var fileId;
        if (existing) {
          if (existing.sha256 !== row[9]) return json_({ ok: false, error: 'Esa version ya esta publicada con otro contenido: sube el numero de version' });
          fileId = existing.fileId;
        } else {
          if (!body.xmlB64) return json_({ ok: false, error: 'Falta el XML' });
          var bytes = Utilities.base64Decode(body.xmlB64);
          var hex = toHex_(Utilities.computeDigest(Utilities.DigestAlgorithm.SHA_256, bytes));
          if (hex !== row[9]) return json_({ ok: false, error: 'El SHA-256 del XML no coincide con la fila' });
          var fid = props.getProperty('PREMIUM_FOLDER_ID');
          if (!fid) return json_({ ok: false, error: 'Falta la carpeta privada: ejecuta setupCatalogo()' });
          fileId = DriveApp.getFolderById(fid).createFile(Utilities.newBlob(bytes, 'application/xml', row[0] + '-' + row[4] + '.xml')).getId();
        }
        var values = row.concat([fileId]);
        if (existing) {
          sh.getRange(existing._row, 1, 1, CAT_COLS.length).setNumberFormat('@').setValues([values]);
          return json_({ ok: true, status: 'updated' });
        }
        var next = Math.max(2, sh.getLastRow() + 1);
        sh.getRange(next, 1, 1, CAT_COLS.length).setNumberFormat('@').setValues([values]);
        return json_({ ok: true, status: 'added' });
      }

      if (body.op === 'remove') {
        var rr = null;
        for (var k = 0; k < cat.length; k++) if (cat[k].id === String(body.id) && cat[k].version === String(body.version)) rr = cat[k];
        if (!rr) return json_({ ok: false, error: 'No existe esa version' });
        try { DriveApp.getFileById(rr.fileId).setTrashed(true); } catch (e1) { /* ya no estaba */ }
        sh.deleteRow(rr._row);
        return json_({ ok: true, status: 'removed' });
      }
      return json_({ ok: false, error: 'op desconocida' });
    } finally {
      lock.releaseLock();
    }
  } catch (err) {
    return json_({ ok: false, error: String(err) });
  }
}

/** Ejecutar UNA vez desde el editor: carpeta privada de Drive y ADMIN_SECRET. No toca la hoja ni las licencias. */
function setupCatalogo() {
  var props = props_();
  if (!props.getProperty('PREMIUM_FOLDER_ID')) {
    var it = DriveApp.getFoldersByName('AlonsoPlugins_Licencia (privada)');
    var f = it.hasNext() ? it.next() : DriveApp.createFolder('AlonsoPlugins_Licencia (privada)');
    props.setProperty('PREMIUM_FOLDER_ID', f.getId());
  }
  if (!props.getProperty('ADMIN_SECRET')) {
    props.setProperty('ADMIN_SECRET', Utilities.getUuid() + Utilities.getUuid().replace(/-/g, ''));
  }
  var sh = catalogSheet_();
  Logger.log('Catalogo: pestana "' + sh.getName() + '", ' + (readCatalog_().length) + ' version(es).');
  Logger.log('Carpeta privada de Drive lista.');
  Logger.log('ADMIN_SECRET (guardalo en ~/.plugin-updater/admin_secret.txt de tu PC y en ningun otro sitio):');
  Logger.log(props.getProperty('ADMIN_SECRET'));
}
