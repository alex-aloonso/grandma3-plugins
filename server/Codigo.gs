/**
 * Servidor de licencias (Google Apps Script) con ProductID.
 * Alex Alonso Del Hoyo
 *
 * HOJA: fila 1 = cabeceras. El orden de columnas da igual; el nombre se compara sin
 * mayusculas, espacios ni guiones bajos. Columnas esperadas:
 *   license | customer | productId | status | type | validFrom | validUntil | features | notes
 * "productId" va justo despues de "customer". Valores validos: ALL (vale para todos los
 * plugins), el nombre de un plugin (p. ej. TCcommanderPRO) o varios separados por coma o punto y coma (los espacios dentro de un nombre valen, p. ej. "Rhythm Builder").
 *
 * PETICIONES (las que ya hace el plugin, mas el parametro product):
 *   ?action=sync&product=TCcommanderPRO   -> tabla de licencias de ese producto
 *   ?license=CLAVE&product=TCcommanderPRO -> una licencia
 *   ?action=gclient&license=CLAVE&product=ShowCloud -> credenciales de Google de ShowCloud
 * El servidor solo responde con licencias cuyo productId sea ALL o contenga el producto
 * pedido. Con REQUIRE_PRODUCT = true, una peticion sin ?product= se rechaza.
 *
 * CREDENCIALES DE GOOGLE (ShowCloud): guardalas en
 *   Configuracion del proyecto > Propiedades del script:
 *     GOOGLE_CLIENT_ID      = ...apps.googleusercontent.com
 *     GOOGLE_CLIENT_SECRET  = GOCSPX-...
 * Solo se entregan con una licencia vigente valida para ShowCloud (o ALL).
 *
 * CATALOGO DE PLUGINS CON LICENCIA (Alonso Plugins), anadido el 2026-12-19:
 *   ?action=catalog&license=CLAVE            -> filas (firmadas) de los plugins que cubre esa licencia
 *   ?action=package&license=CLAVE&id=X&version=1.0.0.0 -> XML del plugin en base64 (solo con licencia valida)
 *   POST (solo administrador, con ADMIN_SECRET): op = list | put | remove   (lo usa tools/push_premium.py)
 *   Primera vez: ejecuta setupPremium() desde el editor (autoriza permisos, crea la hoja "Catalogo",
 *   la carpeta privada de Drive y el secreto de administrador; lo veras en Ver > Registros).
 *
 * DESPLIEGUE: Implementar > Administrar implementaciones > editar la existente > Version:
 * "Nueva version" > Implementar (asi se mantiene la misma URL /exec).
 */
const SHEET_NAME = '';          // '' = primera hoja del libro
const REQUIRE_PRODUCT = true;   // false = permite peticiones antiguas sin ?product= (sin filtrar)

// Producto que puede recibir las credenciales de Google
const GCLIENT_PRODUCT = 'ShowCloud';
// Estados que NO se consideran activos (se compara en minusculas)
const BAD_STATUS = ['revoked', 'revocada', 'revocado', 'suspended', 'suspendida', 'suspendido',
                    'blocked', 'bloqueada', 'bloqueado', 'disabled', 'inactive', 'inactiva',
                    'inactivo', 'expired', 'caducada', 'caducado', 'cancelled', 'cancelada', 'cancelado'];

const FIELDS = ['license', 'customer', 'productId', 'status', 'type', 'validFrom', 'validUntil', 'features', 'notes'];
const ALIASES = {
  license:    ['license', 'licensekey', 'key', 'licencia'],
  customer:   ['customer', 'cliente', 'titular'],
  productId:  ['productid', 'product', 'producto', 'productoid'],
  status:     ['status', 'estado'],
  type:       ['type', 'tipo'],
  validFrom:  ['validfrom', 'desde', 'fechainicio'],
  validUntil: ['validuntil', 'hasta', 'fechalimite', 'expiry', 'expirydate'],
  features:   ['features', 'funciones'],
  notes:      ['notes', 'notas']
};

function doGet(e) {
  try {
    const p = (e && e.parameter) || {};
    // --- catalogo de plugins de licencia (Alonso Plugins) ---
    const act0 = String(p.action || '');
    if (act0 === 'catalog') return catalog_(p);
    if (act0 === 'package') return package_(p);
    const product = String(p.product || '').trim();
    if (REQUIRE_PRODUCT && product === '') {
      return out_({ success: false, error: 'Missing product' });
    }
    const rows = readLicenses_();

    if (String(p.action || '') === 'sync') {
      const list = rows.filter(r => product === '' || productMatches_(r.productId, product));
      return out_({
        success: true,
        count: list.length,
        serverTime: Utilities.formatDate(new Date(), 'UTC', "yyyy-MM-dd'T'HH:mm:ss'Z'"),
        licenses: list
      });
    }

    if (String(p.action || '') === 'gclient') {
      return gclient_(p, rows);
    }

    const key = String(p.license || '').trim();
    if (key === '') return out_({ success: false, error: 'Missing license' });
    const row = rows.find(r => String(r.license).trim() === key);
    if (!row) return out_({ success: false, error: 'License not found' });
    if (product !== '' && !productMatches_(row.productId, product)) {
      return out_({ success: false, error: 'License not valid for this product',
                    message: 'This license is not valid for ' + product + ' (ProductID: ' + row.productId + ')' });
    }
    return out_(Object.assign({ success: true }, row));
  } catch (err) {
    return out_({ success: false, error: String(err) });
  }
}

// Entrega client_id / client_secret de Google solo con una licencia valida de ShowCloud.
// No distingue en la respuesta entre "no existe", "otro producto" o "caducada".
function gclient_(p, rows) {
  const fail = () => out_({ ok: false, success: false, error: 'Not authorized' });
  const key = String(p.license || '').trim();
  const product = String(p.product || '').trim();
  if (key === '') return fail();
  if (product.toUpperCase().replace(/[^A-Z0-9]/g, '') !== GCLIENT_PRODUCT.toUpperCase().replace(/[^A-Z0-9]/g, '')) return fail();

  const row = rows.find(r => String(r.license).trim() === key);
  if (!row) return fail();
  if (!productMatches_(row.productId, GCLIENT_PRODUCT)) return fail();
  if (BAD_STATUS.indexOf(String(row.status || '').toLowerCase()) !== -1) return fail();

  const today = Utilities.formatDate(new Date(), 'UTC', 'yyyy-MM-dd');
  if (row.validFrom && row.validFrom > today) return fail();
  if (row.validUntil && row.validUntil < today) return fail();

  const props = PropertiesService.getScriptProperties();
  const id = props.getProperty('GOOGLE_CLIENT_ID');
  const secret = props.getProperty('GOOGLE_CLIENT_SECRET');
  if (!id || !secret) return out_({ ok: false, success: false, error: 'Server not configured' });

  return out_({ ok: true, success: true, client_id: id, client_secret: secret });
}

// ProductID del cliente: ALL, o una lista separada por COMA o PUNTO Y COMA que contenga el producto.
// Los espacios forman parte del nombre ("Rhythm Builder"); se compara sin mayusculas,
// espacios ni signos ("Rhythm Builder" = "RHYTHM_BUILDER" = "rhythmbuilder").
function productMatches_(productId, product) {
  const norm = s => String(s).toUpperCase().replace(/[^A-Z0-9]/g, '');
  const wanted = norm(product);
  const tokens = String(productId || '').split(/[,;]+/).map(norm).filter(Boolean);
  return tokens.some(t => t === 'ALL' || t === wanted);
}

function readLicenses_() {
  const ss = SpreadsheetApp.getActiveSpreadsheet();
  const sheet = SHEET_NAME ? ss.getSheetByName(SHEET_NAME) : ss.getSheets()[0];
  const values = sheet.getDataRange().getValues();
  if (values.length < 2) return [];
  const norm = s => String(s).toLowerCase().replace(/[^a-z0-9]/g, '');
  const headers = values[0].map(norm);
  const col = {};
  FIELDS.forEach(f => {
    col[f] = headers.findIndex(h => ALIASES[f].indexOf(h) !== -1);
  });
  if (col.license < 0) throw new Error('Column "license" not found');
  const tz = ss.getSpreadsheetTimeZone();
  const result = [];
  for (let i = 1; i < values.length; i++) {
    const row = values[i];
    const obj = {};
    FIELDS.forEach(f => {
      let v = col[f] >= 0 ? row[col[f]] : '';
      if (v instanceof Date) v = Utilities.formatDate(v, tz, 'yyyy-MM-dd');
      obj[f] = (v === null || v === undefined) ? '' : String(v).trim();
    });
    if (obj.license !== '') result.push(obj);
  }
  return result;
}

function out_(obj) {
  return ContentService.createTextOutput(JSON.stringify(obj)).setMimeType(ContentService.MimeType.JSON);
}

// ===================================================================================
//  CATALOGO DE PLUGINS CON LICENCIA
// ===================================================================================
const CATALOG_SHEET = 'Catalogo';
// Orden de columnas de la hoja "Catalogo". Las 14 primeras son las que viajan al plugin (firmadas); fileId no.
const CAT_COLS = ['id', 'name', 'category', 'product', 'version', 'date', 'ma3_min', 'ma3_max', 'size', 'sha256',
                  'guid', 'changelog', 'sigRaw', 'sigDer', 'fileId'];

// Ejecutar UNA vez desde el editor de Apps Script.
function setupPremium() {
  const ss = SpreadsheetApp.getActiveSpreadsheet();
  let sh = ss.getSheetByName(CATALOG_SHEET);
  if (!sh) sh = ss.insertSheet(CATALOG_SHEET, ss.getNumSheets());
  sh.getRange(1, 1, 1, CAT_COLS.length).setNumberFormat('@').setValues([CAT_COLS]);
  sh.setFrozenRows(1);
  const props = PropertiesService.getScriptProperties();
  if (!props.getProperty('PREMIUM_FOLDER_ID')) {
    const f = DriveApp.createFolder('AlonsoPlugins_Licencia (privada)');
    props.setProperty('PREMIUM_FOLDER_ID', f.getId());
  }
  if (!props.getProperty('ADMIN_SECRET')) {
    props.setProperty('ADMIN_SECRET', Utilities.getUuid() + Utilities.getUuid().replace(/-/g, ''));
  }
  Logger.log('Hoja "' + CATALOG_SHEET + '" y carpeta privada listas.');
  Logger.log('ADMIN_SECRET (guardalo en ~/.plugin-updater/admin_secret.txt de tu PC y en ningun otro sitio):');
  Logger.log(props.getProperty('ADMIN_SECRET'));
}

function txt_(s) { return ContentService.createTextOutput(s); }
function json_(o) { return ContentService.createTextOutput(JSON.stringify(o)).setMimeType(ContentService.MimeType.JSON); }
function oneLine_(s) { return String(s === undefined || s === null ? '' : s).replace(/[\t\r\n]+/g, ' ').trim(); }

// Fecha a yyyy-MM-dd (acepta 2026-12-31, 2026/12/31 y 31/12/2026)
function normDate_(s) {
  s = String(s || '').trim();
  let m = s.match(/^(\d{4})\D+(\d{1,2})\D+(\d{1,2})/);
  if (m) return m[1] + '-' + ('0' + m[2]).slice(-2) + '-' + ('0' + m[3]).slice(-2);
  m = s.match(/^(\d{1,2})[\/.\-](\d{1,2})[\/.\-](\d{4})$/);
  if (m) return m[3] + '-' + ('0' + m[2]).slice(-2) + '-' + ('0' + m[1]).slice(-2);
  return '';
}

// Misma regla que los plugins: estado ACTIVE o VALID, dentro de fechas y con validUntil informado.
function checkLicense_(key) {
  key = String(key || '').trim();
  if (key === '') return { err: 'NOLICENSE' };
  const row = readLicenses_().find(r => String(r.license).trim() === key);
  if (!row) return { err: 'INVALID' };
  const st = String(row.status || '').trim().toUpperCase();
  if (st !== 'ACTIVE' && st !== 'VALID') return { err: 'INVALID' };
  const today = Utilities.formatDate(new Date(), 'UTC', 'yyyy-MM-dd');
  const from = normDate_(row.validFrom), until = normDate_(row.validUntil);
  if (from && from > today) return { err: 'INVALID' };
  if (!until) return { err: 'INVALID' };
  if (until < today) return { err: 'EXPIRED' };
  return { row: row, until: until };
}

function catalogSheet_() {
  const sh = SpreadsheetApp.getActiveSpreadsheet().getSheetByName(CATALOG_SHEET);
  if (!sh) throw new Error('Falta la hoja "' + CATALOG_SHEET + '": ejecuta setupPremium()');
  return sh;
}

// Devuelve [{id, ..., fileId, _row}] leyendo el texto tal cual se ve (sin conversiones de numeros ni fechas)
function readCatalog_() {
  const sh = catalogSheet_();
  const vals = sh.getDataRange().getDisplayValues();
  const out = [];
  for (let i = 1; i < vals.length; i++) {
    if (String(vals[i][0]).trim() === '') continue;
    const o = { _row: i + 1 };
    CAT_COLS.forEach((c, j) => { o[c] = String(vals[i][j] === undefined ? '' : vals[i][j]); });
    out.push(o);
  }
  return out;
}

function catalog_(p) {
  const c = checkLicense_(p.license);
  if (c.err) return txt_('ERR\t' + c.err);
  const now = Utilities.formatDate(new Date(), 'UTC', "yyyy-MM-dd'T'HH:mm:ss'Z'");
  const lines = ['OK\t' + now + '\t' + oneLine_(c.row.customer) + '\t' + c.until + '\t' + oneLine_(c.row.type)];
  readCatalog_().forEach(r => {
    if (!productMatches_(c.row.productId, r.product)) return;
    lines.push(CAT_COLS.slice(0, 14).map(k => oneLine_(r[k])).join('\t'));
  });
  return txt_(lines.join('\n'));
}

function package_(p) {
  const c = checkLicense_(p.license);
  if (c.err) return txt_('ERR\t' + c.err);
  const id = String(p.id || ''), ver = String(p.version || '');
  if (!/^[A-Za-z0-9_\-]+$/.test(id) || !/^\d+(\.\d+){3}$/.test(ver)) return txt_('ERR\tBADREQUEST');
  const r = readCatalog_().find(x => x.id === id && x.version === ver);
  if (!r || !productMatches_(c.row.productId, r.product)) return txt_('ERR\tNOTFOUND');
  const bytes = DriveApp.getFileById(r.fileId).getBlob().getBytes();
  return txt_('OK\n' + Utilities.base64Encode(bytes));
}

// ---- administracion (solo con ADMIN_SECRET): la usa tools/push_premium.py ----
function doPost(e) {
  try {
    const body = JSON.parse((e && e.postData && e.postData.contents) || '{}');
    const props = PropertiesService.getScriptProperties();
    const secret = props.getProperty('ADMIN_SECRET');
    if (!secret || String(body.secret || '') !== secret) return json_({ ok: false, error: 'Not authorized' });
    const sh = catalogSheet_();
    const cat = readCatalog_();

    if (body.op === 'list') {
      return json_({ ok: true, items: cat.map(r => ({
        id: r.id, version: r.version, sha256: r.sha256, product: r.product,
        row: CAT_COLS.slice(0, 14).map(k => oneLine_(r[k])).join('\t') })) });
    }

    if (body.op === 'put') {
      const row = (body.row || []).map(oneLine_);
      if (row.length !== 14) return json_({ ok: false, error: 'La fila debe tener 14 columnas' });
      if (!/^[A-Za-z0-9_\-]+$/.test(row[0]) || !/^\d+(\.\d+){3}$/.test(row[4]) || !/^[0-9a-f]{64}$/.test(row[9])) {
        return json_({ ok: false, error: 'id, version o sha256 invalidos' });
      }
      const existing = cat.find(r => r.id === row[0] && r.version === row[4]);
      let fileId;
      if (existing) {
        if (existing.sha256 !== row[9]) return json_({ ok: false, error: 'Esa version ya esta publicada con otro contenido: sube el numero de version' });
        fileId = existing.fileId;
      } else {
        if (!body.xmlB64) return json_({ ok: false, error: 'Falta el XML' });
        const bytes = Utilities.base64Decode(body.xmlB64);
        const hex = Utilities.computeDigest(Utilities.DigestAlgorithm.SHA_256, bytes)
          .map(b => ('0' + (b & 0xff).toString(16)).slice(-2)).join('');
        if (hex !== row[9]) return json_({ ok: false, error: 'El SHA-256 del XML no coincide con la fila' });
        const folder = DriveApp.getFolderById(props.getProperty('PREMIUM_FOLDER_ID'));
        fileId = folder.createFile(Utilities.newBlob(bytes, 'application/xml', row[0] + '-' + row[4] + '.xml')).getId();
      }
      const values = row.concat([fileId]);
      if (existing) {
        sh.getRange(existing._row, 1, 1, CAT_COLS.length).setNumberFormat('@').setValues([values]);
        return json_({ ok: true, status: 'updated' });
      }
      const next = sh.getLastRow() + 1;
      sh.getRange(next, 1, 1, CAT_COLS.length).setNumberFormat('@').setValues([values]);
      return json_({ ok: true, status: 'added' });
    }

    if (body.op === 'remove') {
      const r = cat.find(x => x.id === String(body.id) && x.version === String(body.version));
      if (!r) return json_({ ok: false, error: 'No existe esa version' });
      try { DriveApp.getFileById(r.fileId).setTrashed(true); } catch (err) { /* ya no estaba */ }
      sh.deleteRow(r._row);
      return json_({ ok: true, status: 'removed' });
    }
    return json_({ ok: false, error: 'op desconocida' });
  } catch (err) {
    return json_({ ok: false, error: String(err) });
  }
}
