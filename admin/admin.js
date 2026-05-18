const ADMIN_CONFIG = window.PARA_ADMIN_CONFIG || {};
const SUPABASE_URL =
  ADMIN_CONFIG.SUPABASE_URL || 'https://luezvymnwssxofecdfrm.supabase.co';
const SUPABASE_ANON =
  ADMIN_CONFIG.SUPABASE_ANON ||
  'sb_publishable_zB56e07yslC0VK1MiS9Z0g_BHHkjEbM';
const MAPBOX_TOKEN = ADMIN_CONFIG.MAPBOX_TOKEN || ADMIN_CONFIG.MAPBOX_ACCESS_TOKEN || '';
const GOOGLE_MAPS_KEY = ADMIN_CONFIG.GOOGLE_MAPS_API_KEY || ADMIN_CONFIG.GOOGLE_MAPS_KEY || '';
const PLACES_PROXY_URL = ADMIN_CONFIG.PLACES_PROXY_URL || '/api/places';
const LEGACY_ADMIN_EMAILS = ADMIN_CONFIG.ADMIN_EMAILS || [];
const ADMIN_ROLES = normalizeAdminRoles(ADMIN_CONFIG.ADMIN_ROLES || {
  superadmin: ADMIN_CONFIG.SUPERADMIN_EMAILS || LEGACY_ADMIN_EMAILS,
  admin: ADMIN_CONFIG.ADMIN_EMAILS || [],
  operator: ADMIN_CONFIG.OPERATOR_EMAILS || [],
  support: ADMIN_CONFIG.SUPPORT_EMAILS || [],
});

const { createClient } = supabase;
const sb = createClient(SUPABASE_URL, SUPABASE_ANON);

const ROUTE_TYPE_NAMES = {
  1: 'Jeepney',
  2: 'E-Jeepney',
  3: 'Bus',
  4: 'UV Express',
  5: 'Train',
  6: 'Tricycle',
  1500: 'Tricycle',
};
const REPORT_STATUS_KEY = 'para_admin_report_status';
const REPORT_NOTES_KEY  = 'para_admin_report_notes';

const ROLE_LABELS = {
  superadmin: 'Superadmin',
  admin: 'Admin',
  operator: 'Operator',
  support: 'Support',
};

const ROLE_PERMISSIONS = {
  superadmin: [
    'dashboard:view', 'analytics:view',
    'audit:view',
    'routes:view', 'routes:write', 'routes:delete',
    'reports:view', 'reports:write',
    'users:view', 'users:write',
    'fares:view', 'fares:write',
    'notifications:view', 'notifications:send',
    'bulk:write',
  ],
  admin: [
    'dashboard:view', 'analytics:view',
    'audit:view',
    'routes:view', 'routes:write', 'routes:delete',
    'reports:view', 'reports:write',
    'users:view', 'users:write',
    'fares:view', 'fares:write',
    'notifications:view', 'notifications:send',
    'bulk:write',
  ],
  operator: [
    'dashboard:view', 'analytics:view',
    'routes:view', 'routes:write',
    'reports:view', 'reports:write',
    'fares:view', 'fares:write',
  ],
  support: [
    'dashboard:view', 'analytics:view',
    'reports:view', 'reports:write',
  ],
};

const VIEW_PERMISSIONS = {
  dashboard: 'dashboard:view',
  routebuilder: 'routes:write',
  routes: 'routes:view',
  reports: 'reports:view',
  users: 'users:view',
  fares: 'fares:view',
  notifications: 'notifications:view',
  analytics: 'analytics:view',
  audit: 'audit:view',
  bulkupload: 'bulk:write',
};

let currentAdmin = null;
let currentUser = null;

function normalizeAdminRoles(config) {
  const roles = { superadmin: [], admin: [], operator: [], support: [] };
  Object.keys(roles).forEach((role) => {
    const value = config?.[role];
    roles[role] = (Array.isArray(value) ? value : String(value || '').split(','))
      .map((email) => String(email || '').trim().toLowerCase())
      .filter(Boolean);
  });
  return roles;
}

function roleForEmail(email) {
  const normalized = String(email || '').trim().toLowerCase();
  return Object.entries(ADMIN_ROLES).find(([, emails]) => emails.includes(normalized))?.[0] || null;
}

function validAdminRole(role) {
  const normalized = String(role || '').trim().toLowerCase();
  return Object.prototype.hasOwnProperty.call(ROLE_PERMISSIONS, normalized) ? normalized : null;
}

async function resolveAdminRole(user) {
  const email = String(user?.email || '').trim().toLowerCase();
  if (!email) return null;
  const configured = roleForEmail(email);
  if (configured) return configured;
  const appRole = validAdminRole(user?.app_metadata?.role);
  if (appRole) return appRole;
  try {
    const { data, error } = await sb
      .from('admin_roles')
      .select('role')
      .eq('email', email)
      .maybeSingle();
    if (error) throw error;
    return data?.role || null;
  } catch (e) {
    console.warn('admin_roles lookup unavailable:', e.message);
    return null;
  }
}

function permissionsForRole(role) {
  return new Set(ROLE_PERMISSIONS[role] || []);
}

function can(permission) {
  return !!currentAdmin?.permissions?.has(permission);
}

function requirePermission(permission, action = 'perform this action') {
  if (can(permission)) return true;
  alert(`Your ${ROLE_LABELS[currentAdmin?.role] || 'current'} role cannot ${action}.`);
  return false;
}

function canView(view) {
  const permission = VIEW_PERMISSIONS[view];
  return !permission || can(permission);
}

function firstAllowedView() {
  return Object.keys(titles).find((view) => canView(view)) || 'dashboard';
}

const $ = (id) => document.getElementById(id);
const $$ = (sel) => Array.from(document.querySelectorAll(sel));

function esc(str) {
  return String(str ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

function jsArg(value) {
  return JSON.stringify(String(value ?? '')).replace(/"/g, '&quot;');
}

function fmtDate(iso) {
  if (!iso) return 'N/A';
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return 'N/A';
  return d.toLocaleDateString() + ' ' + d.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
}

function fmtNum(n) {
  return new Intl.NumberFormat().format(n || 0);
}

function routeTypeName(t) {
  return ROUTE_TYPE_NAMES[t] || (t != null ? 'Type ' + t : 'Unknown');
}

function routeTypeBadge(t) {
  if (Number(t) === 1 || Number(t) === 2) return '<span class="badge badge-blue">Jeepney</span>';
  if (Number(t) === 3) return '<span class="badge badge-green">Bus</span>';
  if (Number(t) === 4) return '<span class="badge badge-purple">UV Express</span>';
  if (Number(t) === 5) return '<span class="badge badge-orange">Train</span>';
  if (Number(t) === 6 || Number(t) === 1500) return '<span class="badge badge-purple">Tricycle</span>';
  return '<span class="badge badge-gray">' + esc(routeTypeName(t)) + '</span>';
}

function routeTypeMatches(rowType, filterValue) {
  if (!filterValue) return true;
  if (filterValue === 'tricycle') return Number(rowType) === 6 || Number(rowType) === 1500;
  return String(rowType) === filterValue;
}

function parseMaybeJsonArray(value) {
  if (Array.isArray(value)) return value;
  if (value == null || value === '') return [];
  if (typeof value === 'string') {
    try {
      const parsed = JSON.parse(value);
      return Array.isArray(parsed) ? parsed : [];
    } catch (_) {
      if (value.startsWith('{') && value.endsWith('}')) {
        return value
          .slice(1, -1)
          .split(',')
          .map((item) => item.replace(/^"|"$/g, '').trim())
          .filter(Boolean);
      }
      return [];
    }
  }
  return [];
}

function savedRouteLabel(row) {
  const origin = row.origin_name || row.originName || 'Origin';
  const destination = row.destination_name || row.destinationName || 'Destination';
  return `${origin} -> ${destination}`;
}

function savedRouteRouteIds(row) {
  return parseMaybeJsonArray(row.legs)
    .map((leg) => leg?.routeId || leg?.route_id)
    .filter(Boolean);
}

function commuteRouteIds(row) {
  return parseMaybeJsonArray(row.route_ids).filter(Boolean);
}

function commutePairLabel(row) {
  const origin = row.origin_name || row.originName || 'Origin';
  const destination = row.destination_name || row.destinationName || 'Destination';
  return `${origin} -> ${destination}`;
}

function getReportPriority(signal) {
  const cat = (signal.category || '').toLowerCase();
  if (/safety|danger|accident|emergency|harass/.test(cat)) return 'urgent';
  if (/wrong|missing|fare|incorrect|fraud/.test(cat)) return 'high';
  if (signal.sentiment === 'negative') return 'medium';
  return 'low';
}

function priorityBadge(p) {
  if (p === 'urgent') return '<span class="badge badge-red">! Urgent</span>';
  if (p === 'high')   return '<span class="badge badge-orange">↑ High</span>';
  if (p === 'medium') return '<span class="badge badge-blue">– Medium</span>';
  return '<span class="badge badge-green">↓ Low</span>';
}

function statusBadge(status) {
  if (status === 'resolved') return '<span class="badge badge-green">Resolved</span>';
  if (status === 'reviewing') return '<span class="badge badge-orange">Reviewing</span>';
  return '<span class="badge badge-red">Open</span>';
}

function _trapFocus(modalEl) {
  const focusable = modalEl.querySelectorAll('input:not([disabled]), select:not([disabled]), textarea:not([disabled]), button:not([disabled]), [tabindex]:not([tabindex="-1"])');
  const first = focusable[0];
  const last = focusable[focusable.length - 1];
  if (first) first.focus();
  const handler = (e) => {
    if (e.key !== 'Tab') return;
    if (e.shiftKey ? document.activeElement === first : document.activeElement === last) {
      e.preventDefault();
      (e.shiftKey ? last : first)?.focus();
    }
  };
  modalEl.addEventListener('keydown', handler);
  modalEl._removeFocusTrap = () => modalEl.removeEventListener('keydown', handler);
}

let _toastTimer = null;
function showToast(message, type = 'info') {
  const el = document.getElementById('app-toast');
  if (!el) return;
  clearTimeout(_toastTimer);
  el.textContent = message;
  el.className = type === 'error' ? 'error visible' : type === 'success' ? 'success visible' : 'visible';
  _toastTimer = setTimeout(() => { el.className = el.className.replace(' visible', '').replace('visible', ''); }, 4000);
}

function showNotice(id, text, type = 'error') {
  const el = $(id);
  if (!el) return;
  el.className = 'notice ' + type;
  el.textContent = text;
  el.style.display = text ? 'block' : 'none';
}

function tableEmpty(colspan, text) {
  return '<tr><td colspan="' + colspan + '" style="text-align:center;color:var(--muted);padding:32px">' + esc(text) + '</td></tr>';
}

function noAccessTable(colspan, text = 'Your role can view this page, but cannot change these records.') {
  return tableEmpty(colspan, text);
}

function confirmTyped(message, expected) {
  const value = prompt(`${message}\n\nType ${expected} to confirm.`);
  return value === expected;
}

async function writeAudit(action, targetType, targetId, metadata = {}) {
  try {
    await sb.from('admin_audit_logs').insert({
      actor_id: currentUser?.id || null,
      actor_email: currentAdmin?.email || currentUser?.email || null,
      actor_role: currentAdmin?.role || null,
      action,
      target_type: targetType,
      target_id: String(targetId ?? ''),
      metadata,
      created_at: new Date().toISOString(),
    });
  } catch (e) {
    console.warn('Audit log unavailable:', e.message);
  }
}

async function fetchAll(query) {
  const rows = [];
  let start = 0;
  while (true) {
    const { data, error } = await query.range(start, start + 999);
    if (error) throw error;
    if (data?.length) rows.push(...data);
    if (!data || data.length < 1000) break;
    start += 1000;
  }
  return rows;
}

async function selectAll(table, columns = '*', mutate = (q) => q) {
  return fetchAll(mutate(sb.from(table).select(columns)));
}

async function optionalSelectAll(table, columns = '*', mutate = (q) => q) {
  try {
    return await selectAll(table, columns, mutate);
  } catch (e) {
    console.warn('Optional table unavailable:', table, e.message);
    return [];
  }
}

async function selectRows(table, columns = '*', mutate = (q) => q) {
  const { data, error } = await mutate(sb.from(table).select(columns));
  if (error) throw error;
  return data || [];
}

async function optionalSelectRows(table, columns = '*', mutate = (q) => q) {
  try {
    return await selectRows(table, columns, mutate);
  } catch (e) {
    console.warn('Optional table unavailable:', table, e.message);
    return [];
  }
}

async function safeCount(table) {
  try {
    const { count, error } = await sb.from(table).select('*', { count: 'exact', head: true });
    if (error) throw error;
    return count || 0;
  } catch (e) {
    console.warn('Count unavailable:', table, e.message);
    return 0;
  }
}

let coreCache = null;
let coreCacheTime = 0;
let corePromise = null;
let fareSchemaAvailable = true;

const CORE_ROUTE_COLUMNS = 'route_id,route_short_name,route_long_name,route_type,base_fare,fare_per_km,min_km';
const CORE_ROUTE_COLUMNS_NO_FARES = 'route_id,route_short_name,route_long_name,route_type';
const FARE_ROUTE_COLUMNS = 'route_id,route_short_name,route_long_name,route_type,base_fare,fare_per_km,min_km';
const ROUTE_MANAGEMENT_COLUMNS = 'route_id,route_short_name,route_long_name,route_desc,route_type,route_color,agency_id';

function isMissingFareColumnError(error) {
  return /base_fare|fare_per_km|min_km|column .* does not exist/i.test(String(error?.message || error || ''));
}

function clearCoreCache() {
  coreCache = null;
  coreCacheTime = 0;
  corePromise = null;
}

async function selectCoreRoutes() {
  try {
    const rows = await selectAll('routes', CORE_ROUTE_COLUMNS, (q) => q.order('route_id'));
    fareSchemaAvailable = true;
    return rows;
  } catch (e) {
    if (!isMissingFareColumnError(e)) throw e;
    fareSchemaAvailable = false;
    console.warn('Fare columns are not installed yet. Apply admin/supabase/migrations/008_route_fare_columns.sql.', e.message);
    return selectAll('routes', CORE_ROUTE_COLUMNS_NO_FARES, (q) => q.order('route_id'));
  }
}

async function selectSavedRoutesForAnalytics() {
  try {
    return await selectRows(
      'saved_routes',
      'origin_name,destination_name,legs,saved_at',
      (q) => q.order('saved_at', { ascending: false }).limit(1000),
    );
  } catch (e) {
    console.warn('Saved route legs unavailable, using origin/destination fallback:', e.message);
    return optionalSelectRows(
      'saved_routes',
      'origin_name,destination_name,saved_at',
      (q) => q.order('saved_at', { ascending: false }).limit(1000),
    );
  }
}

async function selectCommuteAnalyticsForAdmin() {
  const attempts = [
    {
      columns: 'created_at,started_at,completed_at,origin_name,destination_name,route_ids,estimated_duration_minutes,duration_minutes',
      order: 'completed_at',
    },
    {
      columns: 'created_at,started_at,completed_at,origin_name,destination_name,route_ids,estimated_duration_minutes,duration_minutes',
      order: 'created_at',
    },
    {
      columns: 'created_at,started_at,completed_at,estimated_duration_minutes,duration_minutes',
      order: 'created_at',
    },
    {
      columns: 'created_at,estimated_duration_minutes,duration_minutes',
      order: 'created_at',
    },
  ];

  for (const attempt of attempts) {
    try {
      return await selectRows(
        'commute_analytics',
        attempt.columns,
        (q) => q.order(attempt.order, { ascending: false }).limit(1000),
      );
    } catch (e) {
      console.warn('Commute analytics query fallback:', e.message);
    }
  }

  return [];
}

async function getCoreData(force = false) {
  const now = Date.now();
  if (!force && coreCache && now - coreCacheTime < 30000) return coreCache;
  if (!force && corePromise) return corePromise;

  corePromise = Promise.all([
    selectCoreRoutes(),
    optionalSelectAll('trips', 'trip_id,route_id,direction_id,shape_id'),
    optionalSelectAll('stops', 'stop_id'),
    optionalSelectAll('stop_times', 'trip_id,stop_id'),
    safeCount('shapes'),
    selectSavedRoutesForAnalytics(),
    loadReportSignals(true),
    selectCommuteAnalyticsForAdmin(),
  ]).then(([routes, trips, stops, stopTimes, shapeCount, savedRoutes, reportSignals, commuteAnalytics]) => {
    coreCache = { routes, trips, stops, stopTimes, shapeCount, savedRoutes, savedCount: savedRoutes.length, reportSignals, commuteAnalytics };
    coreCacheTime = Date.now();
    corePromise = null;
    return coreCache;
  }).catch((e) => {
    corePromise = null;
    throw e;
  });

  return corePromise;
}

function computeHealth(routes, trips, stopTimes) {
  const routeIdsWithTrips = new Set(trips.map((t) => t.route_id).filter(Boolean));
  const tripIdsWithStops = new Set(stopTimes.map((s) => s.trip_id).filter(Boolean));
  const missingFares = fareSchemaAvailable
    ? routes.filter((r) => r.base_fare == null || r.fare_per_km == null || r.min_km == null).length
    : 0;
  const routesNoTrips = routes.filter((r) => !routeIdsWithTrips.has(r.route_id)).length;
  const tripsNoStops = trips.filter((t) => !tripIdsWithStops.has(t.trip_id)).length;
  return {
    healthyRoutes: Math.max(0, routes.length - missingFares - routesNoTrips),
    missingFares,
    routesNoTrips,
    tripsNoStops,
  };
}

function countBy(rows, getter) {
  return rows.reduce((acc, row) => {
    const key = getter(row) || 'Unknown';
    acc[key] = (acc[key] || 0) + 1;
    return acc;
  }, {});
}

function chartDataFromCounts(counts, fallbackLabel = 'No data') {
  const labels = Object.keys(counts);
  if (!labels.length) return { labels: [fallbackLabel], data: [1], empty: true };
  return { labels, data: labels.map((l) => counts[l]), empty: false };
}

const charts = {};
function renderChart(key, canvasId, config) {
  if (!window.Chart) return;
  const canvas = $(canvasId);
  if (!canvas) return;
  if (charts[key]) charts[key].destroy();
  charts[key] = new Chart(canvas, config);
}

function baseChartOptions(extra = {}) {
  return {
    responsive: true,
    maintainAspectRatio: false,
    plugins: {
      legend: {
        position: 'bottom',
        labels: { boxWidth: 12, padding: 12, font: { size: 11 } },
      },
    },
    ...extra,
  };
}

function renderDoughnut(key, canvasId, labels, data, colors) {
  renderChart(key, canvasId, {
    type: 'doughnut',
    data: { labels, datasets: [{ data, backgroundColor: colors, borderColor: '#fff', borderWidth: 2 }] },
    options: baseChartOptions({ cutout: '62%' }),
  });
}

function renderBar(key, canvasId, labels, data, colors) {
  renderChart(key, canvasId, {
    type: 'bar',
    data: { labels, datasets: [{ data, backgroundColor: colors, borderRadius: 6 }] },
    options: baseChartOptions({ plugins: { legend: { display: false } }, scales: { y: { beginAtZero: true } } }),
  });
}

function travelMinutes(row) {
  const estimate = Number(row.estimated_duration_minutes);
  const actual = Number(row.duration_minutes);
  if (Number.isFinite(actual) && actual > 0) return actual;
  if (Number.isFinite(estimate) && estimate > 0) return estimate;
  return null;
}

function average(values) {
  if (!values.length) return 0;
  return values.reduce((sum, n) => sum + n, 0) / values.length;
}

function renderTravelTimeAnalytics(rows = []) {
  const valid = rows
    .map((row) => ({
      minutes: travelMinutes(row),
      date: new Date(row.completed_at || row.created_at || row.started_at),
    }))
    .filter((row) => row.minutes != null && !Number.isNaN(row.date.getTime()));

  const byDay = {};
  valid.forEach((row) => {
    const key = row.date.toISOString().slice(0, 10);
    (byDay[key] ||= []).push(row.minutes);
  });
  const dayLabels = Object.keys(byDay).sort().slice(-14);
  renderBar(
    'travelDaily',
    'chart-travel-daily',
    dayLabels.length ? dayLabels : ['No data'],
    dayLabels.length ? dayLabels.map((day) => Math.round(average(byDay[day]))) : [0],
    '#3B82F6',
  );

  const byHour = {};
  valid.forEach((row) => {
    const hour = row.date.getHours().toString().padStart(2, '0') + ':00';
    (byHour[hour] ||= []).push(row.minutes);
  });
  const hourLabels = Array.from({ length: 24 }, (_, h) =>
    h.toString().padStart(2, '0') + ':00',
  );
  const populatedHours = hourLabels.filter((hour) => byHour[hour]?.length);
  renderBar(
    'travelHourly',
    'chart-travel-hourly',
    populatedHours.length ? populatedHours : ['No data'],
    populatedHours.length
      ? populatedHours.map((hour) => Math.round(average(byHour[hour])))
      : [0],
    '#D97706',
  );
}

function renderCommuteVolumeAnalytics(rows = []) {
  const byDay = {};
  rows.forEach((row) => {
    const d = new Date(row.completed_at || row.created_at || row.started_at);
    if (Number.isNaN(d.getTime())) return;
    const key = d.toISOString().slice(0, 10);
    byDay[key] = (byDay[key] || 0) + 1;
  });
  const labels = Object.keys(byDay).sort().slice(-14);
  renderBar(
    'commuteVolumeDaily',
    'chart-commutes-daily',
    labels.length ? labels : ['No data'],
    labels.length ? labels.map((day) => byDay[day]) : [0],
    '#8B5CF6',
  );
}

function estimateErrorMinutes(row) {
  const estimate = Number(row.estimated_duration_minutes);
  const actual = Number(row.duration_minutes);
  if (!Number.isFinite(estimate) || estimate <= 0) return null;
  if (!Number.isFinite(actual) || actual <= 0) return null;
  return actual - estimate;
}

function renderRouteCountTable(targetId, counts, emptyText, actionLabel = 'Find Route') {
  const rows = Object.entries(counts)
    .sort((a, b) => b[1] - a[1])
    .slice(0, 12)
    .map(([route, count]) => `<tr>
      <td class="mono">${esc(route)}</td>
      <td>${fmtNum(count)}</td>
      <td>${can('routes:view') ? `<button class="action-btn" aria-label="${esc(actionLabel)} route ${esc(route)}" onclick="openRouteFromReport(${jsArg(route)})">${esc(actionLabel)}</button>` : '<span class="muted">No access</span>'}</td>
    </tr>`)
    .join('');
  $(targetId).innerHTML = `<table>
    <thead><tr><th>Route</th><th>Count</th><th>Action</th></tr></thead>
    <tbody>${rows || tableEmpty(3, emptyText)}</tbody>
  </table>`;
}

function renderTopUsedRoutes(rows = [], savedRoutes = []) {
  const counts = {};
  rows.forEach((row) => {
    commuteRouteIds(row).forEach((routeId) => {
      counts[routeId] = (counts[routeId] || 0) + 1;
    });
  });
  savedRoutes.forEach((row) => {
    savedRouteRouteIds(row).forEach((routeId) => {
      counts[routeId] = (counts[routeId] || 0) + 1;
    });
  });
  renderRouteCountTable(
    'analytics-used-routes-table',
    counts,
    'No commute or saved-route route IDs yet',
  );
}

function renderTopCommutePairs(rows = []) {
  const counts = countBy(
    rows.filter((row) => row.origin_name || row.destination_name),
    commutePairLabel,
  );
  const rowsHtml = Object.entries(counts)
    .sort((a, b) => b[1] - a[1])
    .slice(0, 12)
    .map(([pair, count]) => `<tr><td>${esc(pair)}</td><td>${fmtNum(count)}</td></tr>`)
    .join('');
  $('analytics-od-table').innerHTML = `<table>
    <thead><tr><th>Origin to Destination</th><th>Completed</th></tr></thead>
    <tbody>${rowsHtml || tableEmpty(2, 'No origin-destination analytics yet')}</tbody>
  </table>`;
}

async function checkSession() {
  const { data: { session } } = await sb.auth.getSession();
  if (session) {
    const role = await resolveAdminRole(session.user);
    if (role) showApp(session.user, role);
  }
}

let loginAttempts = 0;
let loginLockedUntil = 0;

$('login-btn').addEventListener('click', async () => {
  const now = Date.now();
  if (now < loginLockedUntil) {
    const secs = Math.ceil((loginLockedUntil - now) / 1000);
    showNotice('login-error', `Too many failed attempts. Try again in ${secs}s.`);
    return;
  }
  const email = $('login-email').value.trim();
  const password = $('login-password').value;
  showNotice('login-error', '');
  if (!email || !password) {
    showNotice('login-error', 'Please fill in both fields.');
    return;
  }
  const { data, error } = await sb.auth.signInWithPassword({ email, password });
  if (error) {
    loginAttempts++;
    if (loginAttempts >= 5) {
      loginLockedUntil = Date.now() + 60_000;
      loginAttempts = 0;
      showNotice('login-error', 'Too many failed attempts. Locked for 60 seconds.');
    } else {
      showNotice('login-error', error.message);
    }
    return;
  }
  loginAttempts = 0;
  const role = await resolveAdminRole(data.user);
  if (!role) {
    await sb.auth.signOut();
    showNotice('login-error', 'Access denied. This account is not in the admin allowlist.');
    return;
  }
  showApp(data.user, role);
});

$('login-password').addEventListener('keydown', (e) => {
  if (e.key === 'Enter') $('login-btn').click();
});

$('signout-btn').addEventListener('click', async () => {
  await sb.auth.signOut();
  currentAdmin = null;
  currentUser = null;
  $('app-shell').style.display = 'none';
  $('login-screen').style.display = 'flex';
});

function showApp(user, resolvedRole = null) {
  const role = resolvedRole || roleForEmail(user.email);
  if (!role) return;
  currentUser = user;
  currentAdmin = {
    email: user.email || '',
    role,
    permissions: permissionsForRole(role),
  };
  $('login-screen').style.display = 'none';
  $('app-shell').style.display = 'flex';
  const email = user.email || '';
  $('user-email-display').textContent = `${email} - ${ROLE_LABELS[role] || role}`;
  $('user-avatar').textContent = email[0]?.toUpperCase() || 'A';
  applyRoleAccess();
  goToView(firstAllowedView());
}

const titles = {
  dashboard: ['Dashboard', 'System overview and action queue'],
  routebuilder: ['Route Builder', 'Draw routes, stops, shapes, and return routes'],
  routes: ['Routes', 'Edit and inspect GTFS route rows'],
  reports: ['Reports', 'User reports, commute feedback, and route issues'],
  users: ['Users', 'Create, edit, and delete user accounts'],
  fares: ['Fares', 'Fare configuration and sample calculations'],
  notifications: ['Notifications', 'Send push notifications to app users'],
  analytics: ['Analytics', 'Data quality, usage, and feedback metrics'],
  audit: ['Audit Logs', 'Admin actions and security trail'],
  bulkupload: ['Bulk Import', 'Batch insert or update transit data'],
};

const _viewInitialized = {};
const viewLoaders = {
  dashboard: loadDashboard,
  routebuilder: initRouteBuilder,
  routes: loadRouteSelection,
  reports: loadReports,
  users: loadUsers,
  fares: loadFares,
  notifications: loadNotifications,
  analytics: () => { if (!_viewInitialized.analytics) { _viewInitialized.analytics = true; loadAnalytics(); } },
  audit: loadAuditLogs,
};

function applyRoleAccess() {
  $$('.nav-item[data-view]').forEach((item) => {
    item.style.display = canView(item.dataset.view) ? '' : 'none';
  });
  $$('[data-goto]').forEach((item) => {
    item.style.display = canView(item.dataset.goto) ? '' : 'none';
  });

  const createUser = $('user-create-btn');
  if (createUser) createUser.style.display = can('users:write') ? '' : 'none';
  const notifCreate = $('notif-create-btn');
  if (notifCreate) notifCreate.style.display = can('notifications:send') ? '' : 'none';
  ['bulk-edit-fares-btn', 'bulk-save-fares-btn', 'bulk-cancel-fares-btn'].forEach((id) => {
    const el = $(id);
    if (el) el.disabled = !can('fares:write');
  });
}

function goToView(view) {
  if (!canView(view)) {
    const fallback = firstAllowedView();
    if (fallback && fallback !== view) return goToView(fallback);
    return;
  }
  const nav = document.querySelector(`.nav-item[data-view="${view}"]`);
  if (!nav) return;
  const viewEl = $('view-' + view);
  if (!viewEl) return;
  $$('.nav-item[data-view]').forEach((n) => n.classList.remove('active'));
  nav.classList.add('active');
  $$('.view').forEach((v) => v.classList.remove('active'));
  viewEl.classList.add('active');
  const [title, subtitle] = titles[view] || [view, ''];
  $('page-title').textContent = title;
  $('page-subtitle').textContent = subtitle;
  viewLoaders[view]?.();
  closeSidebar();
}

$$('.nav-item[data-view]').forEach((item) => item.addEventListener('click', () => goToView(item.dataset.view)));
$$('[data-goto]').forEach((btn) => btn.addEventListener('click', () => goToView(btn.dataset.goto)));

function closeSidebar() {
  document.querySelector('aside').classList.remove('open');
  $('sidebar-overlay').classList.remove('open');
}

$('hamburger-btn').addEventListener('click', () => {
  const isOpen = document.querySelector('aside').classList.toggle('open');
  $('sidebar-overlay').classList.toggle('open', isOpen);
});
$('sidebar-overlay').addEventListener('click', closeSidebar);

function dashboardWindowStart() {
  const value = $('dashboard-window-filter')?.value || '7';
  if (value === 'all') return null;
  const days = parseInt(value, 10) || 7;
  const start = new Date();
  start.setHours(0, 0, 0, 0);
  start.setDate(start.getDate() - Math.max(0, days - 1));
  return start;
}

function filterByWindow(rows, dateGetter) {
  const start = dashboardWindowStart();
  if (!start) return rows;
  return rows.filter((row) => {
    const date = new Date(dateGetter(row) || 0);
    return !Number.isNaN(date.getTime()) && date >= start;
  });
}

function computeQualityScore(routes, trips, stopTimes, health) {
  if (!routes.length) return 0;
  const issueWeight =
    (health.missingFares * 2) +
    (health.routesNoTrips * 3) +
    Math.min(health.tripsNoStops, routes.length * 2);
  return Math.max(0, Math.min(100, Math.round(100 - (issueWeight / Math.max(1, routes.length * 4)) * 100)));
}

function renderDashboardBrokenRoutes(reportSignals, routes, trips, stopTimes) {
  const routeScores = {};
  const health = computeHealth(routes, trips, stopTimes);
  const routeIdsWithTrips = new Set(trips.map((t) => t.route_id).filter(Boolean));
  const tripIdsWithStops = new Set(stopTimes.map((s) => s.trip_id).filter(Boolean));
  const tripIdsByRoute = trips.reduce((acc, t) => {
    (acc[t.route_id] ||= []).push(t.trip_id);
    return acc;
  }, {});

  routes.forEach((route) => {
    const issues = [];
    if (fareSchemaAvailable && (route.base_fare == null || route.fare_per_km == null || route.min_km == null)) issues.push('missing fare');
    if (!routeIdsWithTrips.has(route.route_id)) issues.push('no trips');
    const tripIds = tripIdsByRoute[route.route_id] || [];
    if (tripIds.length && !tripIds.some((id) => tripIdsWithStops.has(id))) issues.push('no stops');
    if (issues.length) routeScores[route.route_id] = { route: route.route_id, count: issues.length, issues };
  });

  reportSignals
    .filter((r) => r.status !== 'resolved' && r.route && r.sentiment !== 'positive')
    .forEach((r) => {
      const key = r.route;
      routeScores[key] ||= { route: key, count: 0, issues: [] };
      routeScores[key].count += 1;
      routeScores[key].issues.push(r.category || 'report');
    });

  const rows = Object.values(routeScores)
    .sort((a, b) => b.count - a.count)
    .slice(0, 8)
    .map((row) => `<tr><td class="mono">${esc(row.route)}</td><td>${fmtNum(row.count)}</td><td>${esc([...new Set(row.issues)].slice(0, 3).join(', '))}</td></tr>`)
    .join('');

  $('dashboard-broken-routes-table').innerHTML = `<table>
    <thead><tr><th>Route</th><th>Signals</th><th>Why</th></tr></thead>
    <tbody>${rows || tableEmpty(3, 'No route issues in this window')}</tbody>
  </table>`;
}

function renderDashboardSavedRoutes(savedRoutes) {
  const counts = countBy(savedRoutes, (row) => {
    const routeIds = savedRouteRouteIds(row);
    return routeIds.length ? routeIds.join(' -> ') : savedRouteLabel(row);
  });
  const rows = Object.entries(counts)
    .sort((a, b) => b[1] - a[1])
    .slice(0, 8)
    .map(([route, count]) => `<tr><td class="mono">${esc(route)}</td><td>${fmtNum(count)}</td></tr>`)
    .join('');

  $('dashboard-used-routes-table').innerHTML = `<table>
    <thead><tr><th>Saved Trip</th><th>Saves</th></tr></thead>
    <tbody>${rows || tableEmpty(2, 'No saved-route rows available')}</tbody>
  </table>`;
}

function renderDashboardUnresolvedTrend(reportSignals) {
  const days = {};
  reportSignals
    .filter((r) => r.status !== 'resolved')
    .forEach((r) => {
      const d = new Date(r.created_at || Date.now());
      if (Number.isNaN(d.getTime())) return;
      const key = d.toISOString().slice(0, 10);
      days[key] = (days[key] || 0) + 1;
    });
  const labels = Object.keys(days).sort();
  renderBar(
    'dashUnresolved',
    'dash-chart-unresolved',
    labels.length ? labels : ['No open reports'],
    labels.length ? labels.map((day) => days[day]) : [0],
    '#EF4444',
  );
}

async function loadDashboard() {
  $('dashboard-routes-table').innerHTML = '<div class="table-loading">Loading...</div>';
  $('dashboard-action-list').innerHTML = '<div class="table-loading">Loading...</div>';
  if ($('dashboard-broken-routes-table')) $('dashboard-broken-routes-table').innerHTML = '<div class="table-loading">Loading...</div>';
  if ($('dashboard-used-routes-table')) $('dashboard-used-routes-table').innerHTML = '<div class="table-loading">Loading...</div>';
  try {
    const { routes, trips, stops, stopTimes, savedRoutes, reportSignals } = await getCoreData();
    const windowedReports = filterByWindow(reportSignals, (r) => r.created_at);
    const health = computeHealth(routes, trips, stopTimes);
    const openReports = windowedReports.filter((r) => r.status !== 'resolved');
    const qualityScore = computeQualityScore(routes, trips, stopTimes, health);

    $('stat-routes').textContent = fmtNum(routes.length);
    $('stat-routes-sub').textContent = fareSchemaAvailable
      ? fmtNum(health.missingFares) + ' missing fares, ' + fmtNum(health.routesNoTrips) + ' no trips'
      : 'fare columns not installed, ' + fmtNum(health.routesNoTrips) + ' no trips';
    $('stat-reports').textContent = fmtNum(windowedReports.length);
    $('stat-reports-sub').textContent = fmtNum(openReports.length) + ' unresolved';
    $('stat-feedback').textContent = qualityScore + '%';
    $('stat-feedback-sub').textContent = fmtNum(health.tripsNoStops) + ' trips missing stop times';
    const { data: userCountData } = await sb.rpc('list_admin_users');
    $('stat-users').textContent = fmtNum((userCountData || []).length);
    $('stat-users-sub').textContent = 'registered accounts';
    $('nav-report-count').textContent = fmtNum(reportSignals.filter((r) => r.status !== 'resolved').length);

    const actions = [
      {
        level: health.missingFares ? 'red' : 'green',
        title: health.missingFares + ' Routes Missing Fares',
        text: health.missingFares ? 'Fare fields are incomplete and fare estimates can be wrong.' : 'All listed routes have fare fields.',
      },
      {
        level: openReports.length ? 'orange' : 'green',
        title: openReports.length + ' Unresolved Reports',
        text: openReports.length ? 'Review reports from the selected operations window.' : 'No open user reports in this window.',
      },
      {
        level: health.tripsNoStops ? 'red' : 'green',
        title: health.tripsNoStops + ' Trips Without Stops',
        text: health.tripsNoStops ? 'Trips without stop_times cannot be routed by RAPTOR.' : 'All trips have stop-time coverage.',
      },
    ];
    $('dashboard-action-list').innerHTML = actions.map((a) => `
      <div class="action-item">
        <span class="badge badge-${a.level}">${a.level === 'green' ? 'OK' : 'Needs Work'}</span>
        <strong>${esc(a.title)}</strong>
        <p>${esc(a.text)}</p>
      </div>`).join('');

    renderDashboardRoutes(routes.slice(0, 10), trips, stopTimes);
    renderDashboardBrokenRoutes(windowedReports, routes, trips, stopTimes);
    renderDashboardSavedRoutes(savedRoutes || []);
    renderDashboardUnresolvedTrend(windowedReports);

    renderDoughnut('dashHealth', 'dash-chart-health',
      ['Healthy', 'Missing fares', 'No trips'],
      [health.healthyRoutes, health.missingFares, health.routesNoTrips],
      ['#16A34A', '#D97706', '#EF4444']);

    const reportCounts = countBy(windowedReports.filter((r) => r.source === 'report'), (r) => r.category);
    const reportChart = chartDataFromCounts(reportCounts);
    renderDoughnut('dashReports', 'dash-chart-reports',
      reportChart.labels,
      reportChart.data,
      reportChart.empty ? ['#E2E8F0'] : ['#3B82F6', '#EF4444', '#D97706', '#8B5CF6', '#16A34A', '#718096']);
  } catch (e) {
    console.error('Dashboard error:', e);
    $('dashboard-routes-table').innerHTML = '<div class="table-loading" style="color:var(--red)">' + esc(e.message) + '</div>';
  }
}

function renderDashboardRoutes(routes, trips, stopTimes) {
  const tripCount = countBy(trips, (t) => t.route_id);
  const tripIdsByRoute = trips.reduce((acc, t) => {
    if (!acc[t.route_id]) acc[t.route_id] = [];
    acc[t.route_id].push(t.trip_id);
    return acc;
  }, {});
  const stopTripIds = new Set(stopTimes.map((s) => s.trip_id));
  const rows = routes.map((r) => {
    const tripIds = tripIdsByRoute[r.route_id] || [];
    const hasStops = tripIds.some((id) => stopTripIds.has(id));
    const fareStatus = !fareSchemaAvailable
      ? '<span class="badge badge-gray">No fare schema</span>'
      : r.base_fare != null && r.fare_per_km != null && r.min_km != null
        ? '<span class="badge badge-green">Fare OK</span>'
        : '<span class="badge badge-red">Fare Missing</span>';
    return `<tr>
      <td><strong class="mono">${esc(r.route_id)}</strong></td>
      <td>${esc(r.route_long_name || r.route_short_name || 'Unnamed')}</td>
      <td>${routeTypeBadge(r.route_type)}</td>
      <td>${fmtNum(tripCount[r.route_id] || 0)}</td>
      <td>${fareStatus}</td>
      <td>${hasStops ? '<span class="badge badge-green">Stops OK</span>' : '<span class="badge badge-red">No Stops</span>'}</td>
    </tr>`;
  }).join('');
  $('dashboard-routes-table').innerHTML = `<table>
    <thead><tr><th>Route ID</th><th>Name</th><th>Type</th><th>Trips</th><th>Fare</th><th>Stops</th></tr></thead>
    <tbody>${rows || tableEmpty(6, 'No routes yet')}</tbody>
  </table>`;
}

$('dashboard-window-filter')?.addEventListener('change', () => loadDashboard());

let allRSRoutes = [];
let pendingRouteSearch = '';

async function loadRouteSelection() {
  if (!requirePermission('routes:view', 'view routes')) return;
  $('rs-table').innerHTML = '<div class="table-loading">Loading...</div>';
  try {
    allRSRoutes = await selectAll('routes', ROUTE_MANAGEMENT_COLUMNS, (q) => q.order('route_id'));
    renderRS(allRSRoutes);
    if (pendingRouteSearch) {
      $('rs-search').value = pendingRouteSearch;
      pendingRouteSearch = '';
      applyRSFilter();
    }
  } catch (e) {
    $('rs-table').innerHTML = '<div class="table-loading" style="color:var(--red)">' + esc(e.message) + '</div>';
  }
}

function renderRS(rows) {
  const canEdit = can('routes:write');
  const canDelete = can('routes:delete');
  const body = rows.map((r) => `<tr>
    <td><strong class="mono">${esc(r.route_id)}</strong></td>
    <td>${esc(r.route_short_name || 'N/A')}</td>
    <td>${esc(r.route_long_name || 'N/A')}</td>
    <td>${routeTypeBadge(r.route_type)}</td>
    <td>${esc(r.agency_id || 'N/A')}</td>
    <td>${r.route_color ? '<span style="display:inline-block;width:14px;height:14px;border-radius:3px;background:#' + esc(r.route_color) + ';vertical-align:middle;margin-right:5px"></span>#' + esc(r.route_color) : 'N/A'}</td>
    <td class="nowrap">
      ${canEdit ? `<button class="action-btn" aria-label="Edit route ${esc(r.route_id)}" onclick="openRouteInBuilder(${jsArg(r.route_id)})">Edit in Builder</button>` : ''}
      ${canDelete ? `<button class="action-btn danger" aria-label="Delete route ${esc(r.route_id)}" onclick="deleteRoute(${jsArg(r.route_id)})">Delete</button>` : ''}
      ${!canEdit && !canDelete ? '<span class="muted">View only</span>' : ''}
    </td>
  </tr>`).join('');
  $('rs-table').innerHTML = `<table>
    <thead><tr><th>Route ID</th><th>Short</th><th>Long Name</th><th>Type</th><th>Agency</th><th>Color</th><th>Actions</th></tr></thead>
    <tbody>${body || tableEmpty(7, 'No routes found')}</tbody>
  </table>`;
}

function applyRSFilter() {
  const q = $('rs-search').value.toLowerCase();
  const type = $('rs-type-filter').value;
  renderRS(allRSRoutes.filter((r) =>
    routeTypeMatches(r.route_type, type) &&
    ((r.route_id || '').toLowerCase().includes(q) ||
     (r.route_short_name || '').toLowerCase().includes(q) ||
     (r.route_long_name || '').toLowerCase().includes(q))));
}

$('rs-search').addEventListener('input', applyRSFilter);
$('rs-type-filter').addEventListener('change', applyRSFilter);

$('re-modal-cancel').addEventListener('click', () => { const m = $('route-edit-modal'); m.classList.remove('open'); m._removeFocusTrap?.(); });
$('route-edit-modal').addEventListener('click', (e) => { if (e.target === e.currentTarget) { e.target.classList.remove('open'); e.target._removeFocusTrap?.(); } });

function openEditRouteModal(id) {
  if (!requirePermission('routes:write', 'edit routes')) return;
  const r = allRSRoutes.find((x) => x.route_id === id);
  if (!r) return;
  $('re-modal-pk').value = r.route_id;
  $('re-route-id').value = r.route_id;
  $('re-short').value = r.route_short_name || '';
  $('re-long').value = r.route_long_name || '';
  $('re-desc').value = r.route_desc || '';
  $('re-type').value = r.route_type ?? '3';
  $('re-color').value = r.route_color || '';
  $('re-agency').value = r.agency_id || '';
  const modal = $('route-edit-modal');
  modal.classList.add('open');
  _trapFocus(modal);
}
window.openEditRouteModal = openEditRouteModal;

$('re-modal-save').addEventListener('click', async () => {
  if (!requirePermission('routes:write', 'edit routes')) return;
  const pk = $('re-modal-pk').value;
  const payload = {
    route_short_name: $('re-short').value.trim() || null,
    route_long_name: $('re-long').value.trim() || null,
    route_desc: $('re-desc').value.trim() || null,
    route_type: parseInt($('re-type').value, 10),
    route_color: $('re-color').value.trim().replace('#', '') || null,
    agency_id: $('re-agency').value.trim() || null,
  };
  const { error } = await sb.from('routes').update(payload).eq('route_id', pk);
  if (error) {
    alert('Error: ' + error.message);
    return;
  }
  $('route-edit-modal').classList.remove('open');
  await writeAudit('route.update', 'route', pk, { fields: Object.keys(payload) });
  clearCoreCache();
  loadRouteSelection();
});

async function deleteRoute(id) {
  if (!requirePermission('routes:delete', 'delete routes')) return;
  if (!confirmTyped(`Delete route "${id}" and its trips, stop_times, and shapes?`, `DELETE ${id}`)) return;
  try {
    const { data: trips, error: tripsError } = await sb.from('trips').select('trip_id,shape_id').eq('route_id', id);
    if (tripsError) throw tripsError;
    if (trips?.length) {
      const tripIds = trips.map((t) => t.trip_id);
      const shapeIds = [...new Set(trips.map((t) => t.shape_id).filter(Boolean))];
      const { error: stError } = await sb.from('stop_times').delete().in('trip_id', tripIds);
      if (stError) throw stError;
      const { error: deleteTripsError } = await sb.from('trips').delete().eq('route_id', id);
      if (deleteTripsError) throw deleteTripsError;
      if (shapeIds.length) {
        const { error: shapesError } = await sb.from('shapes').delete().in('shape_id', shapeIds);
        if (shapesError) throw shapesError;
      }
    }
    const { error } = await sb.from('routes').delete().eq('route_id', id);
    if (error) throw error;
    await writeAudit('route.delete', 'route', id, { cascade: ['trips', 'stop_times', 'shapes'] });
    clearCoreCache();
    loadRouteSelection();
    loadDashboard();
  } catch (e) {
    alert('Error: ' + e.message);
  }
}
window.deleteRoute = deleteRoute;

let allReportSignals = [];
let reportReviewCache = {};
let reportReviewTableAvailable = true;

function loadReportStatusOverrides() {
  try { return JSON.parse(localStorage.getItem(REPORT_STATUS_KEY) || '{}'); } catch { return {}; }
}

function saveReportStatusOverride(key, status) {
  const data = loadReportStatusOverrides();
  data[key] = status;
  localStorage.setItem(REPORT_STATUS_KEY, JSON.stringify(data));
}

function loadReportNotesFallback(key) {
  try { return JSON.parse(localStorage.getItem(REPORT_NOTES_KEY) || '{}')[key] || ''; } catch { return ''; }
}

function loadReportNotes(key) {
  if (reportReviewCache[key] && Object.prototype.hasOwnProperty.call(reportReviewCache[key], 'notes')) {
    return reportReviewCache[key].notes || '';
  }
  return loadReportNotesFallback(key);
}

function saveReportNotesFallback(key, notes) {
  try {
    const data = JSON.parse(localStorage.getItem(REPORT_NOTES_KEY) || '{}');
    if (notes.trim()) data[key] = notes.trim(); else delete data[key];
    localStorage.setItem(REPORT_NOTES_KEY, JSON.stringify(data));
  } catch {}
}

async function loadReportReviews() {
  try {
    const rows = await selectRows('report_reviews', '*', (q) => q.order('updated_at', { ascending: false }).limit(1500));
    reportReviewTableAvailable = true;
    reportReviewCache = rows.reduce((acc, row) => {
      acc[row.signal_key] = row;
      return acc;
    }, {});
  } catch (e) {
    reportReviewTableAvailable = false;
    reportReviewCache = {};
    console.warn('report_reviews table unavailable, using browser fallback:', e.message);
  }
  return reportReviewCache;
}

async function upsertReportReview(key, patch = {}) {
  const item = allReportSignals.find((r) => r.key === key);
  const current = reportReviewCache[key] || {};
  const payload = {
    signal_key: key,
    source: item?.source || current.source || key.split(':')[0] || 'unknown',
    source_id: String(item?.id ?? current.source_id ?? ''),
    status: patch.status ?? current.status ?? item?.status ?? 'open',
    notes: patch.notes ?? current.notes ?? loadReportNotesFallback(key) ?? null,
    updated_by: currentUser?.id || null,
    updated_by_email: currentAdmin?.email || null,
    updated_at: new Date().toISOString(),
  };

  reportReviewCache[key] = { ...current, ...payload };
  if (payload.notes === '') payload.notes = null;

  if (!reportReviewTableAvailable) {
    showToast('Could not save — database unavailable. Refresh and try again.', 'error');
    return;
  }

  try {
    const { error } = await sb.from('report_reviews').upsert(payload, { onConflict: 'signal_key' });
    if (error) throw error;
  } catch (e) {
    reportReviewTableAvailable = false;
    console.error('report_reviews upsert failed:', e.message);
    showToast('Could not save — check your connection and try again.', 'error');
  }
}

async function loadReportSignals(silent = false) {
  const statusOverrides = loadReportStatusOverrides();
  await loadReportReviews();
  const [reports, commuteFeedback, legFeedback] = await Promise.all([
    optionalSelectRows('reports', '*', (q) => q.order('created_at', { ascending: false }).limit(500)),
    optionalSelectRows('commute_feedback', '*', (q) => q.order('created_at', { ascending: false }).limit(500)),
    optionalSelectRows('leg_feedback', '*', (q) => q.order('created_at', { ascending: false }).limit(500)),
  ]);

  const reportRows = reports.map((r, idx) => {
    const id = r.id ?? `${r.created_at || 'report'}-${idx}`;
    const key = 'report:' + id;
    const review = reportReviewCache[key] || {};
    return {
      key,
      id,
      source: 'report',
      category: r.category || 'Report',
      title: r.category || 'Report',
      route: r.route_name || r.route_id || '',
      description: r.description || r.details || '',
      user_id: r.user_id || '',
      created_at: r.created_at,
      status: review.status || statusOverrides[key] || r.status || 'open',
      sentiment: /safety|bug|wrong|missing|fare/i.test(r.category || '') ? 'negative' : 'neutral',
      raw: r,
    };
  });

  const commuteRows = commuteFeedback.map((r, idx) => {
    const id = r.id ?? `${r.created_at || 'commute'}-${idx}`;
    const key = 'commute:' + id;
    const review = reportReviewCache[key] || {};
    const positive = r.is_positive === true;
    return {
      key,
      id,
      source: 'commute',
      category: positive ? 'Positive commute' : 'Negative commute',
      title: `${r.origin_name || 'Origin'} to ${r.destination_name || 'Destination'}`,
      route: '',
      description: r.comments || '',
      user_id: r.user_id || '',
      created_at: r.created_at,
      status: review.status || statusOverrides[key] || (positive ? 'resolved' : 'open'),
      sentiment: positive ? 'positive' : 'negative',
      raw: r,
    };
  });

  const legRows = legFeedback.map((r, idx) => {
    const id = r.id ?? `${r.created_at || 'leg'}-${idx}`;
    const key = 'leg:' + id;
    const review = reportReviewCache[key] || {};
    const positive = String(r.feedback || '').toLowerCase() === 'good';
    return {
      key,
      id,
      source: 'leg',
      category: positive ? 'Good leg feedback' : 'Bad leg feedback',
      title: r.route_id ? 'Route ' + r.route_id : 'Leg feedback',
      route: r.route_id || '',
      description: r.comment || r.comments || '',
      user_id: r.user_id || '',
      created_at: r.created_at,
      status: review.status || statusOverrides[key] || (positive ? 'resolved' : 'open'),
      sentiment: positive ? 'positive' : 'negative',
      raw: r,
    };
  });

  allReportSignals = [...reportRows, ...commuteRows, ...legRows]
    .sort((a, b) => new Date(b.created_at || 0) - new Date(a.created_at || 0));

  if (!silent) renderReports(allReportSignals);
  return allReportSignals;
}

async function loadReports() {
  if (!requirePermission('reports:view', 'view reports')) return;
  $('reports-table').innerHTML = '<div class="table-loading">Loading...</div>';
  try {
    await loadReportSignals();
  } catch (e) {
    $('reports-table').innerHTML = '<div class="table-loading" style="color:var(--red)">' + esc(e.message) + '</div>';
  }
}

function renderReports(rows) {
  const open = rows.filter((r) => r.status !== 'resolved');
  $('report-kpi-open').textContent = fmtNum(open.length);
  $('report-kpi-route').textContent = fmtNum(rows.filter((r) => /wrong route|missing route|fare/i.test(r.category)).length);
  $('report-kpi-negative').textContent = fmtNum(rows.filter((r) => r.sentiment === 'negative').length);
  $('report-kpi-safety').textContent = fmtNum(rows.filter((r) => /safety/i.test(r.category)).length);
  $('nav-report-count').textContent = fmtNum(open.length);

  const body = rows.map((r) => {
    const priority = getReportPriority(r);
    const hasNotes = !!loadReportNotes(r.key);
    return `<tr class="report-row" onclick="openReportDetail(${jsArg(r.key)})">
      <td>${priorityBadge(priority)}</td>
      <td>${statusBadge(r.status)}</td>
      <td><span class="badge badge-${r.source === 'report' ? 'blue' : r.source === 'commute' ? 'purple' : 'orange'}">${esc(r.source)}</span></td>
      <td>
        <strong>${esc(r.category)}</strong>
        ${r.title && r.title !== r.category ? '<br><span class="muted" style="font-size:11px">' + esc(r.title) + '</span>' : ''}
      </td>
      <td>${r.route ? '<span class="mono">' + esc(r.route) + '</span>' : '<span class="muted">—</span>'}</td>
      <td style="max-width:260px">
        <span style="display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical;overflow:hidden;font-size:12px;color:var(--muted)">${esc(r.description || 'No details')}</span>
        ${hasNotes ? '<span class="badge badge-blue" style="font-size:10px;margin-top:4px">Notes</span>' : ''}
      </td>
      <td class="nowrap muted" style="font-size:12px">${fmtDate(r.created_at)}</td>
    </tr>`;
  }).join('');

  $('reports-table').innerHTML = `<table>
    <thead><tr><th>Priority</th><th>Status</th><th>Type</th><th>Category</th><th>Route</th><th>Description</th><th>Date</th></tr></thead>
    <tbody>${body || tableEmpty(7, 'No reports or feedback yet')}</tbody>
  </table>`;
}

function applyReportsFilter() {
  const q = $('reports-search').value.toLowerCase();
  const type = $('reports-type-filter').value;
  const status = $('reports-status-filter').value;
  renderReports(allReportSignals.filter((r) =>
    (!type || r.source === type) &&
    (!status || r.status === status) &&
    (`${r.category} ${r.title} ${r.route} ${r.description} ${r.user_id}`.toLowerCase().includes(q))));
}

$('reports-search').addEventListener('input', applyReportsFilter);
$('reports-type-filter').addEventListener('change', applyReportsFilter);
$('reports-status-filter').addEventListener('change', applyReportsFilter);

async function setReportStatus(key, status) {
  if (!requirePermission('reports:write', 'update report status')) return;
  const item = allReportSignals.find((r) => r.key === key);
  if (!item) return;
  if (item.source === 'report' && item.raw?.id != null) {
    try {
      await sb.from('reports').update({ status }).eq('id', item.raw.id);
    } catch (e) {
      console.warn('reports.status update unavailable, using local status:', e.message);
    }
  }
  await upsertReportReview(key, { status });
  await writeAudit('report.status.update', item.source, item.id, { signal_key: key, status });
  item.status = status;
  applyReportsFilter();
  clearCoreCache();
}
window.setReportStatus = setReportStatus;

function openRouteFromReport(routeText) {
  if (!requirePermission('routes:view', 'open route management')) return;
  pendingRouteSearch = routeText;
  goToView('routes');
  if (allRSRoutes.length) {
    $('rs-search').value = routeText;
    pendingRouteSearch = '';
    applyRSFilter();
  }
}
window.openRouteFromReport = openRouteFromReport;

let currentReportKey = null;

function openReportDetail(key) {
  const r = allReportSignals.find((x) => x.key === key);
  if (!r) return;
  currentReportKey = key;
  const priority = getReportPriority(r);
  $('rm-priority').innerHTML = priorityBadge(priority);
  $('rm-status').innerHTML = statusBadge(r.status);
  $('rm-source').innerHTML = `<span class="badge badge-${r.source === 'report' ? 'blue' : r.source === 'commute' ? 'purple' : 'orange'}">${esc(r.source)}</span>`;
  $('rm-title').textContent = r.category + (r.title && r.title !== r.category ? ' — ' + r.title : '');
  $('rm-route').textContent = r.route || '—';
  $('rm-route-row').style.display = r.route ? '' : 'none';
  $('rm-user').textContent = r.user_id || 'Anonymous';
  $('rm-date').textContent = fmtDate(r.created_at);
  $('rm-description').textContent = r.description || 'No details provided.';
  $('rm-notes').value = loadReportNotes(key);
  $('rm-find-route').style.display = r.route && can('routes:view') ? '' : 'none';
  $('rm-save-notes').textContent = 'Save Notes';
  const s = r.status;
  const canWriteReports = can('reports:write');
  $('rm-notes').disabled = !canWriteReports;
  $('rm-save-notes').style.display = canWriteReports ? '' : 'none';
  $('rm-btn-open').style.display = canWriteReports && s !== 'open' ? '' : 'none';
  $('rm-btn-reviewing').style.display = canWriteReports && s !== 'reviewing' ? '' : 'none';
  $('rm-btn-resolve').style.display = canWriteReports && s !== 'resolved' ? '' : 'none';
  $('report-modal').classList.add('open');
}
window.openReportDetail = openReportDetail;

$('report-modal-close').addEventListener('click', () => $('report-modal').classList.remove('open'));
$('report-modal').addEventListener('click', (e) => { if (e.target === e.currentTarget) e.target.classList.remove('open'); });

$('rm-save-notes').addEventListener('click', async () => {
  if (!requirePermission('reports:write', 'save report notes')) return;
  if (!currentReportKey) return;
  const item = allReportSignals.find((r) => r.key === currentReportKey);
  await upsertReportReview(currentReportKey, { notes: $('rm-notes').value });
  await writeAudit('report.notes.update', item?.source || 'report', item?.id || currentReportKey, { signal_key: currentReportKey });
  $('rm-save-notes').textContent = 'Saved';
  setTimeout(() => { $('rm-save-notes').textContent = 'Save Notes'; }, 1500);
  applyReportsFilter();
});

$('rm-find-route').addEventListener('click', () => {
  const r = allReportSignals.find((x) => x.key === currentReportKey);
  if (r?.route) { $('report-modal').classList.remove('open'); openRouteFromReport(r.route); }
});

async function rmSetStatus(status) {
  if (!currentReportKey) return;
  await setReportStatus(currentReportKey, status);
  $('rm-status').innerHTML = statusBadge(status);
  const canWriteReports = can('reports:write');
  $('rm-btn-open').style.display = canWriteReports && status !== 'open' ? '' : 'none';
  $('rm-btn-reviewing').style.display = canWriteReports && status !== 'reviewing' ? '' : 'none';
  $('rm-btn-resolve').style.display = canWriteReports && status !== 'resolved' ? '' : 'none';
}

$('rm-btn-open').addEventListener('click', () => rmSetStatus('open'));
$('rm-btn-reviewing').addEventListener('click', () => rmSetStatus('reviewing'));
$('rm-btn-resolve').addEventListener('click', () => rmSetStatus('resolved'));

let allUsers = [];
let userLoadMode = 'view';

async function loadUsers() {
  if (!requirePermission('users:view', 'view users')) return;
  $('users-table').innerHTML = '<div class="table-loading">Loading...</div>';
  $('users-warning').classList.remove('show');
  try {
    // Try Edge Function first (returns full auth data)
    try {
      const { data, error } = await sb.functions.invoke('admin-users', {
        body: { action: 'list' },
      });
      if (error) throw new Error(error.message);
      if (data?.error) throw new Error(data.error);
      allUsers = Array.isArray(data) ? data : [];
      userLoadMode = 'rpc';
    } catch (edgeFnErr) {
      // Fall back to read-only view
      const { data: viewData, error: viewErr } = await sb.rpc('list_admin_users');
      if (viewErr) throw viewErr;
      allUsers = (viewData || []).sort((a, b) => new Date(b.created_at) - new Date(a.created_at));
      userLoadMode = 'view';
      $('users-warning').textContent =
        'Showing read-only view. Redeploy the admin-users Edge Function and make sure SUPABASE_SERVICE_ROLE_KEY is set. ' +
        'If it says Forbidden, apply admin/supabase/migrations/007_admin_roles_audit_rls.sql or set the PARA_ADMIN_ROLES secret. ' +
        `Last error: ${edgeFnErr.message || edgeFnErr}`;
      $('users-warning').classList.add('show');
    }
    renderUsers(allUsers);
  } catch (e) {
    $('users-table').innerHTML = `<div class="table-loading" style="color:var(--red)">${esc(e.message)}</div>`;
  }
}

function normalizeUser(u) {
  const meta = u.raw_user_meta_data || u.user_metadata || u.metadata || {};
  const appMeta = u.raw_app_meta_data || u.app_metadata || {};
  return {
    id: u.id,
    email: u.email || '',
    name: meta.username || meta.full_name || meta.name || meta.display_name || '',
    role: meta.role || appMeta.role || 'user',
    confirmed: u.email_confirmed_at || u.confirmed_at,
    created_at: u.created_at,
    last_sign_in_at: u.last_sign_in_at,
    raw: u,
  };
}

function renderUsers(rows) {
  const canMutate = userLoadMode === 'rpc' && can('users:write');
  const body = rows.map(normalizeUser).map((u) => `<tr>
    <td class="mono">${esc(u.id || 'N/A')}</td>
    <td><strong>${esc(u.email || 'N/A')}</strong></td>
    <td>${esc(u.name || 'N/A')}</td>
    <td><span class="badge badge-${u.role === 'admin' ? 'blue' : u.role === 'operator' ? 'purple' : 'gray'}">${esc(u.role)}</span></td>
    <td>${u.confirmed ? '<span class="badge badge-green">Verified</span>' : '<span class="badge badge-orange">Unverified</span>'}</td>
    <td class="nowrap">${fmtDate(u.created_at)}</td>
    <td class="nowrap">${fmtDate(u.last_sign_in_at)}</td>
    <td class="nowrap">${canMutate ? `
      <button class="action-btn" aria-label="Edit user ${esc(u.email || u.id)}" onclick="openUserModal(${jsArg(u.id)})">Edit</button>
      <button class="action-btn danger" aria-label="Delete user ${esc(u.email || u.id)}" onclick="deleteUser(${jsArg(u.id)})">Delete</button>` : '—'}
    </td>
  </tr>`).join('');
  $('users-table').innerHTML = `<table>
    <thead><tr><th>ID</th><th>Email</th><th>Name</th><th>Role</th><th>Status</th><th>Joined</th><th>Last Sign In</th><th>Actions</th></tr></thead>
    <tbody>${body || tableEmpty(8, 'No users found')}</tbody>
  </table>`;
  $('user-create-btn').style.display = canMutate ? '' : 'none';
}

$('users-search').addEventListener('input', (e) => {
  const q = e.target.value.toLowerCase();
  renderUsers(allUsers.filter((u) => {
    const n = normalizeUser(u);
    return `${n.email} ${n.name} ${n.role} ${n.id}`.toLowerCase().includes(q);
  }));
});

$('user-create-btn').addEventListener('click', () => openUserModal());
$('user-modal-cancel').addEventListener('click', () => { const m = $('user-modal'); m.classList.remove('open'); m._removeFocusTrap?.(); });
$('user-modal').addEventListener('click', (e) => { if (e.target === e.currentTarget) { e.target.classList.remove('open'); e.target._removeFocusTrap?.(); } });

function openUserModal(id = '') {
  if (!requirePermission('users:write', 'manage users')) return;
  showNotice('user-modal-error', '');
  const editing = !!id;
  $('user-modal-title').textContent = editing ? 'Edit User' : 'Invite User';
  $('user-modal-id').value = id;
  $('u-password-field').style.display = editing ? 'none' : '';
  $('u-password').value = '';
  if (editing) {
    const user = normalizeUser(allUsers.find((u) => String(u.id) === String(id)) || {});
    $('u-email').value = user.email || '';
    $('u-name').value = user.name || '';
    $('u-role').value = user.role || 'user';
  } else {
    $('u-email').value = '';
    $('u-name').value = '';
    $('u-role').value = 'user';
  }
  const modal = $('user-modal');
  modal.classList.add('open');
  _trapFocus(modal);
}
window.openUserModal = openUserModal;

async function runAdminMutation(name, payload) {
  // Try RPC with the given name
  for (const attempt of [() => sb.rpc(name, payload), () => sb.rpc(name, { payload })]) {
    try {
      const { data, error } = await attempt();
      if (error) throw error;
      return data;
    } catch (e) {
      // continue to next attempt
    }
  }
  // Try calling the per-action Edge Function (e.g. admin_create_user)
  try {
    const { data, error } = await sb.functions.invoke(name, { body: payload });
    if (error) throw error;
    return data;
  } catch (_) { /* fall through */ }
  // Try consolidated admin-users Edge Function with action field
  const actionMap = {
    admin_create_user: 'create',
    admin_update_user: 'update',
    admin_delete_user: 'delete',
    admin_list_users: 'list',
  };
  if (actionMap[name]) {
    const { data, error } = await sb.functions.invoke('admin-users', {
      body: { action: actionMap[name], ...payload },
    });
    if (error) throw new Error(error.message || 'Edge Function error');
    if (data?.error) throw new Error(data.error);
    return data;
  }
  throw new Error(`Admin action "${name}" failed: no RPC or Edge Function responded.`);
}

$('user-modal-save').addEventListener('click', async () => {
  if (!requirePermission('users:write', 'manage users')) return;
  const id = $('user-modal-id').value;
  const payload = {
    user_id: id || undefined,
    email: $('u-email').value.trim(),
    password: $('u-password').value || undefined,
    role: $('u-role').value,
    user_metadata: {
      username: $('u-name').value.trim(),
      role: $('u-role').value,
    },
  };
  if (!payload.email) {
    showNotice('user-modal-error', 'Email is required.');
    return;
  }
  try {
    await runAdminMutation(id ? 'admin_update_user' : 'admin_create_user', payload);
    await writeAudit(id ? 'user.update' : 'user.create', 'user', id || payload.email, { email: payload.email, role: payload.role });
    $('user-modal').classList.remove('open');
    await loadUsers();
  } catch (e) {
    showNotice('user-modal-error', e.message);
  }
});

async function deleteUser(id) {
  if (!requirePermission('users:write', 'delete users')) return;
  const user = normalizeUser(allUsers.find((u) => String(u.id) === String(id)) || {});
  const target = user.email || id;
  if (!confirmTyped('Permanently delete this user account?', `DELETE ${target}`)) return;
  try {
    await runAdminMutation('admin_delete_user', { user_id: id });
    await writeAudit('user.delete', 'user', id, { email: user.email || null });
    await loadUsers();
  } catch (e) {
    alert('Delete failed: ' + e.message);
  }
}
window.deleteUser = deleteUser;

let allNotifications = [];

async function loadNotifications() {
  if (!requirePermission('notifications:view', 'view notifications')) return;
  $('notif-table').innerHTML = '<div class="table-loading">Loading...</div>';
  const setupHint = $('notif-setup-hint');
  if (setupHint) {
    setupHint.innerHTML = '<strong>Before sending:</strong> apply <code>admin/supabase/migrations/007_admin_roles_audit_rls.sql</code>, redeploy the <code>send-notification</code> Edge Function, and add <code>FIREBASE_SERVICE_ACCOUNT_KEY</code> plus <code>SUPABASE_SERVICE_ROLE_KEY</code> in Supabase.';
  }
  try {
    allNotifications = await optionalSelectRows('notifications', 'id,title,body,target_user_id,sent_count,sent_at,created_at', (q) => q.order('sent_at', { ascending: false }).limit(100));
    renderNotifications(allNotifications);
    const tokenCount = await safeCount('user_push_tokens');
    const hint = $('notif-token-count');
    if (hint) hint.textContent = tokenCount
      ? `${fmtNum(tokenCount)} device token(s) registered.`
      : 'No device tokens registered yet. Users must open the app to register.';
    if (setupHint && allNotifications.length > 0) setupHint.style.display = 'none';
  } catch (e) {
    $('notif-table').innerHTML = '<div class="table-loading" style="color:var(--red)">' + esc(e.message) + '</div>';
  }
}

function renderNotifications(rows) {
  const body = rows.map((n) => `<tr>
    <td><strong>${esc(n.title || '')}</strong></td>
    <td style="max-width:320px">${esc(n.body || '')}</td>
    <td>${n.target_user_id ? '<span class="mono" style="font-size:11px">' + esc(n.target_user_id) + '</span>' : '<span class="badge badge-blue">All Users</span>'}</td>
    <td>${fmtNum(n.sent_count || 0)}</td>
    <td class="nowrap">${fmtDate(n.sent_at || n.created_at)}</td>
  </tr>`).join('');
  $('notif-table').innerHTML = `<table>
    <thead><tr><th>Title</th><th>Message</th><th>Target</th><th>Delivered</th><th>Sent At</th></tr></thead>
    <tbody>${body || tableEmpty(5, 'No notifications sent yet. Click "Send Notification" to get started.')}</tbody>
  </table>`;
}

$('notif-create-btn').addEventListener('click', async () => {
  if (!requirePermission('notifications:send', 'send notifications')) return;
  showNotice('notif-modal-error', '');
  $('notif-title').value = '';
  $('notif-body').value = '';
  $('notif-target').value = 'all';
  $('notif-userid').value = '';
  $('notif-userid-field').style.display = 'none';
  const tokenCount = await safeCount('user_push_tokens');
  const hint = $('notif-token-count');
  if (hint) {
    hint.textContent = tokenCount
      ? `${fmtNum(tokenCount)} device token(s) will receive this notification.`
      : 'No device tokens registered yet.';
    hint.style.display = 'block';
  }
  $('notif-modal').classList.add('open');
});

$('notif-target').addEventListener('change', (e) => {
  $('notif-userid-field').style.display = e.target.value === 'user' ? '' : 'none';
});

$('notif-modal-cancel').addEventListener('click', () => $('notif-modal').classList.remove('open'));
$('notif-modal').addEventListener('click', (e) => { if (e.target === e.currentTarget) e.target.classList.remove('open'); });

$('notif-modal-send').addEventListener('click', async () => {
  if (!requirePermission('notifications:send', 'send notifications')) return;
  const title = $('notif-title').value.trim();
  const body = $('notif-body').value.trim();
  const target = $('notif-target').value;
  const userId = $('notif-userid').value.trim();
  showNotice('notif-modal-error', '');
  if (!title) { showNotice('notif-modal-error', 'Title is required.'); return; }
  if (!body) { showNotice('notif-modal-error', 'Message body is required.'); return; }
  if (target === 'user' && !userId) { showNotice('notif-modal-error', 'User ID is required for targeted notifications.'); return; }

  const btn = $('notif-modal-send');
  btn.disabled = true;
  btn.textContent = 'Sending...';
  try {
    const payload = { title, body };
    if (target === 'user') payload.target_user_id = userId;
    const { data, error } = await sb.functions.invoke('send-notification', { body: payload });
    if (error) throw new Error(error.message || 'Edge Function error');
    if (data?.error) throw new Error(data.error);
    await writeAudit('notification.send', 'notification', title, { target, target_user_id: userId || null, result: data || null });
    $('notif-modal').classList.remove('open');
    await loadNotifications();
  } catch (e) {
    showNotice('notif-modal-error', e.message);
  } finally {
    btn.disabled = false;
    btn.innerHTML = '<svg xmlns="http://www.w3.org/2000/svg" width="14" height="14" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2.2" style="vertical-align:-2px;margin-right:4px"><path stroke-linecap="round" stroke-linejoin="round" d="M12 19l9 2-9-18-9 18 9-2zm0 0v-8"/></svg>Send Now';
  }
});

let allFares = [];
let faresBulkMode = false;

async function loadFares() {
  if (!requirePermission('fares:view', 'view fares')) return;
  $('fares-table').innerHTML = '<div class="table-loading">Loading...</div>';
  try {
    allFares = await selectAll('routes', FARE_ROUTE_COLUMNS, (q) => q.order('route_id'));
    fareSchemaAvailable = true;
    renderFares(allFares);
  } catch (e) {
    if (isMissingFareColumnError(e)) {
      fareSchemaAvailable = false;
      $('fares-table').innerHTML = `<div class="notice warn" style="display:block;margin:16px">
        <strong>Fare columns are missing.</strong>
        Apply <code>admin/supabase/migrations/008_route_fare_columns.sql</code> in Supabase. It adds <code>routes.base_fare</code>, <code>routes.fare_per_km</code>, and <code>routes.min_km</code>.
      </div>`;
    } else {
      $('fares-table').innerHTML = '<div class="table-loading" style="color:var(--red)">' + esc(e.message) + '</div>';
    }
  }
  loadDiscounts();
}

function calcFare(base, perKm, minKm, dist) {
  if (base == null || base === '') return null;
  const b = Number(base);
  const p = Number(perKm) || 0;
  const m = Number(minKm) || 0;
  const d = Number(dist) || 0;
  if (!Number.isFinite(b)) return null;
  return d <= m ? b : b + (d - m) * p;
}

function renderFares(rows) {
  const canEditFares = can('fares:write');
  if (faresBulkMode) {
    const body = rows.map((r) => `<tr data-route-id="${esc(r.route_id)}">
      <td><strong class="mono">${esc(r.route_id)}</strong></td>
      <td>${esc(r.route_long_name || 'N/A')}</td>
      <td>${routeTypeBadge(r.route_type)}</td>
      <td><input type="number" step="0.01" min="0" value="${r.base_fare ?? ''}" data-field="base_fare" style="width:92px;padding:7px;border:1px solid var(--border);border-radius:7px" /></td>
      <td><input type="number" step="0.01" min="0" value="${r.fare_per_km ?? ''}" data-field="fare_per_km" style="width:92px;padding:7px;border:1px solid var(--border);border-radius:7px" /></td>
      <td><input type="number" step="0.1" min="0" value="${r.min_km ?? ''}" data-field="min_km" style="width:80px;padding:7px;border:1px solid var(--border);border-radius:7px" /></td>
    </tr>`).join('');
    $('fares-table').innerHTML = `<table><thead><tr><th>Route ID</th><th>Name</th><th>Type</th><th>Base Fare</th><th>Per KM</th><th>Min KM</th></tr></thead><tbody>${body || tableEmpty(6, 'No routes')}</tbody></table>`;
    return;
  }
  const body = rows.map((r) => {
    const sample5 = calcFare(r.base_fare, r.fare_per_km, r.min_km, 5);
    const sample10 = calcFare(r.base_fare, r.fare_per_km, r.min_km, 10);
    return `<tr>
      <td><strong class="mono">${esc(r.route_id)}</strong></td>
      <td>${esc(r.route_long_name || 'N/A')}</td>
      <td>${routeTypeBadge(r.route_type)}</td>
      <td>${r.base_fare != null ? 'PHP ' + parseFloat(r.base_fare).toFixed(2) : '<span class="badge badge-red">Missing</span>'}</td>
      <td>${r.fare_per_km != null ? 'PHP ' + parseFloat(r.fare_per_km).toFixed(2) + '/km' : 'N/A'}</td>
      <td>${r.min_km != null ? r.min_km + ' km' : 'N/A'}</td>
      <td class="muted">${sample5 != null ? '5km PHP ' + sample5.toFixed(2) : ''} ${sample10 != null ? '| 10km PHP ' + sample10.toFixed(2) : ''}</td>
      <td>${canEditFares ? `<button class="action-btn" aria-label="Edit fares for route ${esc(r.route_id)}" onclick="openFareModal(${jsArg(r.route_id)})">Edit</button>` : '<span class="muted">View only</span>'}</td>
    </tr>`;
  }).join('');
  $('fares-table').innerHTML = `<table><thead><tr><th>Route ID</th><th>Name</th><th>Type</th><th>Base</th><th>Per KM</th><th>Min KM</th><th>Sample</th><th>Actions</th></tr></thead><tbody>${body || tableEmpty(8, 'No routes')}</tbody></table>`;
}

function applyFaresFilter() {
  const q = $('fares-search').value.toLowerCase();
  const type = $('fares-type-filter').value;
  renderFares(allFares.filter((r) =>
    routeTypeMatches(r.route_type, type) &&
    ((r.route_id || '').toLowerCase().includes(q) || (r.route_long_name || '').toLowerCase().includes(q))));
}

$('fares-search').addEventListener('input', applyFaresFilter);
$('fares-type-filter').addEventListener('change', applyFaresFilter);

$('bulk-edit-fares-btn').addEventListener('click', () => {
  if (!requirePermission('fares:write', 'bulk edit fares')) return;
  faresBulkMode = true;
  $('bulk-edit-fares-btn').style.display = 'none';
  $('bulk-save-fares-btn').style.display = '';
  $('bulk-cancel-fares-btn').style.display = '';
  renderFares(allFares);
});

$('bulk-cancel-fares-btn').addEventListener('click', () => {
  faresBulkMode = false;
  $('bulk-edit-fares-btn').style.display = '';
  $('bulk-save-fares-btn').style.display = 'none';
  $('bulk-cancel-fares-btn').style.display = 'none';
  renderFares(allFares);
});

$('bulk-save-fares-btn').addEventListener('click', async () => {
  if (!requirePermission('fares:write', 'bulk edit fares')) return;
  const rows = $$('#fares-table tbody tr[data-route-id]');
  const changedRouteIds = [];
  for (const row of rows) {
    const id = row.dataset.routeId;
    const bf = row.querySelector('[data-field="base_fare"]').value;
    const fpk = row.querySelector('[data-field="fare_per_km"]').value;
    const mk = row.querySelector('[data-field="min_km"]').value;
    const { error } = await sb.from('routes').update({
      base_fare: bf ? parseFloat(bf) : null,
      fare_per_km: fpk ? parseFloat(fpk) : null,
      min_km: mk ? parseFloat(mk) : null,
    }).eq('route_id', id);
    if (error) {
      alert('Error saving ' + id + ': ' + error.message);
      return;
    }
    changedRouteIds.push(id);
  }
  await writeAudit('fare.bulk_update', 'routes', 'bulk', { route_ids: changedRouteIds });
  faresBulkMode = false;
  $('bulk-edit-fares-btn').style.display = '';
  $('bulk-save-fares-btn').style.display = 'none';
  $('bulk-cancel-fares-btn').style.display = 'none';
  clearCoreCache();
  await loadFares();
});

$('fare-modal-cancel').addEventListener('click', () => { const m = $('fare-modal'); m.classList.remove('open'); m._removeFocusTrap?.(); });
$('fare-modal').addEventListener('click', (e) => { if (e.target === e.currentTarget) { e.target.classList.remove('open'); e.target._removeFocusTrap?.(); } });

function openFareModal(routeId) {
  if (!requirePermission('fares:write', 'edit fares')) return;
  const r = allFares.find((x) => x.route_id === routeId);
  if (!r) return;
  $('fare-modal-pk').value = r.route_id;
  $('fare-modal-route-name').textContent = r.route_id + ' - ' + (r.route_long_name || 'Unnamed');
  $('m-fare-base').value = r.base_fare ?? '';
  $('m-fare-perkm').value = r.fare_per_km ?? '';
  $('m-fare-minkm').value = r.min_km ?? '';
  updateFarePreview();
  const modal = $('fare-modal');
  modal.classList.add('open');
  _trapFocus(modal);
}
window.openFareModal = openFareModal;

function updateFarePreview() {
  const b = $('m-fare-base').value;
  const p = $('m-fare-perkm').value;
  const m = $('m-fare-minkm').value;
  if (b !== '') {
    const f5 = calcFare(b, p, m, 5);
    const f10 = calcFare(b, p, m, 10);
    const f15 = calcFare(b, p, m, 15);
    $('fare-preview-text').textContent = `5km: PHP ${f5.toFixed(2)} | 10km: PHP ${f10.toFixed(2)} | 15km: PHP ${f15.toFixed(2)}`;
    $('fare-calc-preview').style.display = '';
  } else {
    $('fare-calc-preview').style.display = 'none';
  }
}

['m-fare-base', 'm-fare-perkm', 'm-fare-minkm'].forEach((id) => $(id).addEventListener('input', updateFarePreview));

$('fare-modal-save').addEventListener('click', async () => {
  if (!requirePermission('fares:write', 'edit fares')) return;
  const pk = $('fare-modal-pk').value;
  const bf = $('m-fare-base').value;
  const fpk = $('m-fare-perkm').value;
  const mk = $('m-fare-minkm').value;
  const { error } = await sb.from('routes').update({
    base_fare: bf ? parseFloat(bf) : null,
    fare_per_km: fpk ? parseFloat(fpk) : null,
    min_km: mk ? parseFloat(mk) : null,
  }).eq('route_id', pk);
  if (error) {
    alert('Error: ' + error.message);
    return;
  }
  $('fare-modal').classList.remove('open');
  await writeAudit('fare.update', 'route', pk, { base_fare: bf || null, fare_per_km: fpk || null, min_km: mk || null });
  clearCoreCache();
  loadFares();
});

function loadDiscounts() {
  $('disc-student').value = localStorage.getItem('disc_student') ?? '20';
  $('disc-senior').value = localStorage.getItem('disc_senior') ?? '20';
  $('disc-pwd').value = localStorage.getItem('disc_pwd') ?? '20';
}

function saveDiscount(type) {
  if (!requirePermission('fares:write', 'edit discount rules')) return;
  const val = $('disc-' + type).value;
  localStorage.setItem('disc_' + type, val);
  alert(type.charAt(0).toUpperCase() + type.slice(1) + ' discount saved as ' + val + '%.');
}
window.saveDiscount = saveDiscount;

async function loadAnalytics() {
  if (!requirePermission('analytics:view', 'view analytics')) return;
  try {
    const {
      routes,
      trips,
      stops,
      stopTimes,
      shapeCount,
      savedCount,
      savedRoutes,
      reportSignals,
      commuteAnalytics,
    } = await getCoreData();
    const health = computeHealth(routes, trips, stopTimes);
    const validCommutes = commuteAnalytics
      .map((row) => ({ ...row, minutes: travelMinutes(row) }))
      .filter((row) => row.minutes != null);
    const estimateErrors = commuteAnalytics
      .map(estimateErrorMinutes)
      .filter((value) => value != null);
    const routeIdsUsed = new Set();
    commuteAnalytics.forEach((row) => commuteRouteIds(row).forEach((id) => routeIdsUsed.add(id)));
    (savedRoutes || []).forEach((row) => savedRouteRouteIds(row).forEach((id) => routeIdsUsed.add(id)));

    $('kpi-trips').textContent = fmtNum(trips.length);
    $('kpi-stops').textContent = fmtNum(stops.length);
    $('kpi-shapes').textContent = fmtNum(shapeCount);
    $('kpi-saved').textContent = fmtNum(savedCount);
    $('kpi-trips-sub').textContent = fmtNum(new Set(trips.map((t) => t.route_id)).size) + ' routes with trips';
    $('kpi-stops-sub').textContent = fmtNum(new Set(stopTimes.map((s) => s.stop_id)).size) + ' used by stop_times';
    $('kpi-commutes').textContent = fmtNum(commuteAnalytics.length);
    $('kpi-commutes-sub').textContent = fmtNum(routeIdsUsed.size) + ' routes used or saved';
    $('kpi-avg-duration').textContent = validCommutes.length
      ? Math.round(average(validCommutes.map((row) => row.minutes))) + 'm'
      : '0m';
    $('kpi-avg-duration-sub').textContent = validCommutes.length + ' completed commute samples';
    $('kpi-eta-error').textContent = estimateErrors.length
      ? Math.round(average(estimateErrors.map(Math.abs))) + 'm'
      : 'N/A';
    $('kpi-eta-error-sub').textContent = estimateErrors.length
      ? (average(estimateErrors) >= 0 ? 'actual slower than ETA' : 'actual faster than ETA')
      : 'needs ETA + actual samples';
    $('kpi-active-routes').textContent = fmtNum(routeIdsUsed.size);
    $('kpi-active-routes-sub').textContent = 'routes seen in usage data';

    const typeCounts = chartDataFromCounts(countBy(routes, (r) => routeTypeName(r.route_type)));
    renderDoughnut('routesType', 'chart-routes-type', typeCounts.labels, typeCounts.data, typeCounts.empty ? ['#E2E8F0'] : ['#3B82F6', '#8B5CF6', '#D97706', '#16A34A']);

    const positive = reportSignals.filter((r) => r.sentiment === 'positive').length;
    const negative = reportSignals.filter((r) => r.sentiment === 'negative').length;
    renderDoughnut('feedback', 'chart-feedback', ['Positive', 'Negative'], [positive, negative], ['#16A34A', '#EF4444']);

    const dir = { Outbound: 0, Inbound: 0, Unknown: 0 };
    trips.forEach((t) => {
      if (t.direction_id == 1) dir.Inbound += 1;
      else if (t.direction_id == 0) dir.Outbound += 1;
      else dir.Unknown += 1;
    });
    renderBar('tripDir', 'chart-trips-direction', Object.keys(dir), Object.values(dir), ['#3B82F6', '#D97706', '#718096']);

    renderBar('quality', 'chart-quality',
      ['Missing fares', 'Routes no trips', 'Trips no stops'],
      [health.missingFares, health.routesNoTrips, health.tripsNoStops],
      ['#D97706', '#8B5CF6', '#EF4444']);

    renderTopReportedRoutes(reportSignals);
    renderTravelTimeAnalytics(commuteAnalytics);
    renderCommuteVolumeAnalytics(commuteAnalytics);
    renderTopUsedRoutes(commuteAnalytics, savedRoutes || []);
    renderTopCommutePairs(commuteAnalytics);
  } catch (e) {
    console.error('Analytics error:', e);
    ['analytics-routes-table', 'analytics-used-routes-table', 'analytics-od-table'].forEach((id) => {
      if ($(id)) $(id).innerHTML = '<div class="table-loading" style="color:var(--red)">' + esc(e.message) + '</div>';
    });
  }
}

function renderTopReportedRoutes(reportSignals) {
  const counts = {};
  reportSignals.filter((r) => r.route && r.sentiment !== 'positive').forEach((r) => {
    counts[r.route] = (counts[r.route] || 0) + 1;
  });
  renderRouteCountTable(
    'analytics-routes-table',
    counts,
    'No route-specific negative signals yet',
  );
}

let allAuditLogs = [];

async function loadAuditLogs() {
  if (!requirePermission('audit:view', 'view audit logs')) return;
  $('audit-table').innerHTML = '<div class="table-loading">Loading...</div>';
  try {
    const { data, error } = await sb
      .from('admin_audit_logs')
      .select('*')
      .order('created_at', { ascending: false })
      .limit(200);
    if (error) throw error;
    allAuditLogs = data || [];
    renderAuditLogs(allAuditLogs);
  } catch (e) {
    $('audit-table').innerHTML = '<div class="table-loading" style="color:var(--red)">' + esc(e.message) + '</div>';
  }
}

function renderAuditLogs(rows) {
  const body = rows.map((row) => `<tr>
    <td class="nowrap">${fmtDate(row.created_at)}</td>
    <td><strong>${esc(row.actor_email || 'Unknown')}</strong><br><span class="badge badge-gray">${esc(row.actor_role || 'role?')}</span></td>
    <td><span class="mono">${esc(row.action)}</span></td>
    <td>${esc(row.target_type || '')}<br><span class="mono">${esc(row.target_id || '')}</span></td>
    <td style="max-width:360px"><span class="mono" style="font-size:11px;white-space:pre-wrap">${esc(JSON.stringify(row.metadata || {}, null, 2))}</span></td>
  </tr>`).join('');
  $('audit-table').innerHTML = `<table>
    <thead><tr><th>Time</th><th>Actor</th><th>Action</th><th>Target</th><th>Metadata</th></tr></thead>
    <tbody>${body || tableEmpty(5, 'No audit logs yet')}</tbody>
  </table>`;
}

$('audit-search')?.addEventListener('input', (e) => {
  const q = e.target.value.toLowerCase();
  renderAuditLogs(allAuditLogs.filter((row) =>
    `${row.actor_email} ${row.actor_role} ${row.action} ${row.target_type} ${row.target_id} ${JSON.stringify(row.metadata || {})}`.toLowerCase().includes(q)));
});

$('audit-refresh-btn')?.addEventListener('click', () => loadAuditLogs());

const uploadZone = $('bulk-upload-zone');
const fileInput = $('bulk-file-input');

uploadZone.addEventListener('click', () => fileInput.click());
uploadZone.addEventListener('dragover', (e) => { e.preventDefault(); uploadZone.classList.add('dragover'); });
uploadZone.addEventListener('dragleave', () => uploadZone.classList.remove('dragover'));
uploadZone.addEventListener('drop', (e) => {
  e.preventDefault();
  uploadZone.classList.remove('dragover');
  if (e.dataTransfer.files[0]) handleBulkFile(e.dataTransfer.files[0]);
});
fileInput.addEventListener('change', (e) => { if (e.target.files[0]) handleBulkFile(e.target.files[0]); });

async function handleBulkFile(file) {
  if (!requirePermission('bulk:write', 'preview bulk imports')) return;
  const text = await file.text();
  try {
    const data = JSON.parse(text);
    $('bulk-preview').innerHTML = '<div class="table-loading">Running dry-run validation...</div>';
    const dryRun = await buildBulkDryRun(data);
    renderBulkDryRun(file.name, data, dryRun, 'bulk-preview');
    window._bulkData = data;
    window._bulkDryRun = dryRun;
  } catch (e) {
    $('bulk-preview').innerHTML = '<div class="sql-error">Invalid JSON: ' + esc(e.message) + '</div>';
  }
}

function findDuplicateValues(rows, field) {
  const counts = {};
  (rows || []).forEach((row) => {
    const value = row?.[field];
    if (value != null && value !== '') counts[value] = (counts[value] || 0) + 1;
  });
  return Object.entries(counts).filter(([, count]) => count > 1).map(([value]) => value);
}

function hasFareColumns(route) {
  return route && (
    Object.prototype.hasOwnProperty.call(route, 'base_fare') ||
    Object.prototype.hasOwnProperty.call(route, 'fare_per_km') ||
    Object.prototype.hasOwnProperty.call(route, 'min_km')
  );
}

function fareValuesMissing(route) {
  return (
    route.base_fare == null ||
    route.fare_per_km == null ||
    route.min_km == null ||
    Number.isNaN(Number(route.base_fare)) ||
    Number.isNaN(Number(route.fare_per_km)) ||
    Number.isNaN(Number(route.min_km))
  );
}

function validLatLng(lat, lon) {
  const y = Number(lat);
  const x = Number(lon);
  // Philippines bounding box: lat 4.5–21.5, lon 114–127
  return Number.isFinite(y) && Number.isFinite(x)
    && y >= 4.5 && y <= 21.5
    && x >= 114 && x <= 127;
}

async function fetchExistingIds(table, field, ids) {
  const values = [...new Set((ids || []).filter(Boolean))];
  const found = new Set();
  for (let i = 0; i < values.length; i += 100) {
    const chunk = values.slice(i, i + 100);
    const { data, error } = await sb.from(table).select(field).in(field, chunk);
    if (error) throw new Error(`Existing-ID check failed for ${table}: ${error.message}`);
    (data || []).forEach((row) => found.add(row[field]));
  }
  return found;
}

async function buildBulkDryRun(data) {
  if (!data || typeof data !== 'object') {
    return {
      summary: { routes: { rows: 0, inserts: 0, updates: 0 }, stops: { rows: 0, inserts: 0, updates: 0 }, shapes: { rows: 0, inserts: 0, updates: 0 }, trips: { rows: 0, inserts: 0, updates: 0 }, stop_times: { rows: 0, inserts: 0, updates: 0 } },
      issues: [{ severity: 'critical', table: 'file', message: 'Import JSON must be an object with routes, stops, shapes, trips, and stop_times arrays.' }],
      hasCritical: true,
    };
  }
  const tables = ['routes', 'stops', 'shapes', 'trips', 'stop_times'];
  const issues = [];
  const summary = {};

  tables.forEach((table) => {
    if (data[table] == null) data[table] = [];
    if (!Array.isArray(data[table])) {
      issues.push({ severity: 'critical', table, message: `${table} must be an array.` });
      data[table] = [];
    }
    summary[table] = { rows: data[table].length, inserts: 0, updates: 0 };
  });

  const routeIds = data.routes.map((r) => r.route_id).filter(Boolean);
  const stopIds = data.stops.map((s) => s.stop_id).filter(Boolean);
  const tripIds = data.trips.map((t) => t.trip_id).filter(Boolean);
  const shapeIds = data.shapes.map((s) => s.shape_id).filter(Boolean);

  [
    ['routes', 'route_id', findDuplicateValues(data.routes, 'route_id')],
    ['stops', 'stop_id', findDuplicateValues(data.stops, 'stop_id')],
    ['trips', 'trip_id', findDuplicateValues(data.trips, 'trip_id')],
  ].forEach(([table, field, duplicates]) => {
    if (duplicates.length) {
      issues.push({ severity: 'critical', table, message: `Duplicate ${field}: ${duplicates.slice(0, 8).join(', ')}` });
    }
  });

  data.stops.forEach((s, idx) => {
    if (!s.stop_id) issues.push({ severity: 'critical', table: 'stops', message: `Row ${idx + 1} is missing stop_id.` });
    if (!validLatLng(s.stop_lat, s.stop_lon)) issues.push({ severity: 'critical', table: 'stops', message: `Stop ${s.stop_id || idx + 1} has invalid coordinates.` });
  });

  data.shapes.forEach((s, idx) => {
    if (s.shape_id == null) issues.push({ severity: 'critical', table: 'shapes', message: `Row ${idx + 1} is missing shape_id.` });
    if (!validLatLng(s.shape_pt_lat, s.shape_pt_lon)) issues.push({ severity: 'critical', table: 'shapes', message: `Shape point ${s.shape_id || idx + 1} has invalid coordinates.` });
  });

  const uploadedRouteIds = new Set(routeIds);
  const uploadedStopIds = new Set(stopIds);
  const uploadedTripIds = new Set(tripIds);
  const uploadedShapeIds = new Set(shapeIds);

  const tripsByRoute = countBy(data.trips, (t) => t.route_id);
  data.routes.forEach((r) => {
    if (!r.route_id) issues.push({ severity: 'critical', table: 'routes', message: 'A route row is missing route_id.' });
    if (r.route_type == null || Number.isNaN(Number(r.route_type))) {
      issues.push({ severity: 'critical', table: 'routes', message: `Route ${r.route_id || '(missing route_id)'} is missing route_type.` });
    }
    if (r.route_id && !tripsByRoute[r.route_id]) {
      issues.push({ severity: 'warning', table: 'routes', message: `Route ${r.route_id} has no uploaded trips.` });
    }
  });

  const routeFileHasFareColumns = data.routes.some(hasFareColumns);
  if (routeFileHasFareColumns) {
    data.routes.forEach((r) => {
      if (fareValuesMissing(r)) {
        issues.push({
          severity: 'warning',
          table: 'routes',
          message: `Route ${r.route_id || '(missing route_id)'} has missing fare values.`,
        });
      }
    });
  }

  data.trips.forEach((t, idx) => {
    if (!t.trip_id) issues.push({ severity: 'critical', table: 'trips', message: `Row ${idx + 1} is missing trip_id.` });
    if (t.route_id && !uploadedRouteIds.has(t.route_id)) issues.push({ severity: 'critical', table: 'trips', message: `Trip ${t.trip_id || idx + 1} references missing route ${t.route_id}.` });
    if (t.shape_id != null && !uploadedShapeIds.has(t.shape_id)) issues.push({ severity: 'warning', table: 'trips', message: `Trip ${t.trip_id || idx + 1} references shape ${t.shape_id} not included in this file.` });
  });

  data.stop_times.forEach((st, idx) => {
    if (st.trip_id && !uploadedTripIds.has(st.trip_id)) issues.push({ severity: 'critical', table: 'stop_times', message: `Stop time row ${idx + 1} references missing trip ${st.trip_id}.` });
    if (st.stop_id && !uploadedStopIds.has(st.stop_id)) issues.push({ severity: 'critical', table: 'stop_times', message: `Stop time row ${idx + 1} references missing stop ${st.stop_id}.` });
    if (!st.trip_id || !st.stop_id) issues.push({ severity: 'critical', table: 'stop_times', message: `Stop time row ${idx + 1} must include trip_id and stop_id.` });
  });

  const existing = {
    routes: await fetchExistingIds('routes', 'route_id', routeIds),
    stops: await fetchExistingIds('stops', 'stop_id', stopIds),
    trips: await fetchExistingIds('trips', 'trip_id', tripIds),
  };

  ['routes', 'stops', 'trips'].forEach((table) => {
    const field = table === 'routes' ? 'route_id' : table === 'stops' ? 'stop_id' : 'trip_id';
    const ids = data[table].map((row) => row[field]).filter(Boolean);
    summary[table].updates = ids.filter((id) => existing[table].has(id)).length;
    summary[table].inserts = ids.length - summary[table].updates;
  });
  summary.shapes.inserts = data.shapes.length;
  summary.stop_times.inserts = data.stop_times.length;

  return {
    summary,
    issues,
    hasCritical: issues.some((issue) => issue.severity === 'critical'),
  };
}

function renderBulkDryRun(name, data, dryRun, targetId) {
  const summaryRows = Object.entries(dryRun.summary).map(([table, info]) => `
    <tr>
      <td><span class="badge badge-blue">${esc(table)}</span></td>
      <td>${fmtNum(info.rows)}</td>
      <td>${fmtNum(info.inserts)}</td>
      <td>${fmtNum(info.updates)}</td>
    </tr>`).join('');
  const issueRows = dryRun.issues.map((issue) => `
    <tr>
      <td><span class="badge badge-${issue.severity === 'critical' ? 'red' : 'orange'}">${esc(issue.severity)}</span></td>
      <td class="mono">${esc(issue.table)}</td>
      <td>${esc(issue.message)}</td>
    </tr>`).join('');
  const pushDisabled = dryRun.hasCritical ? 'disabled title="Fix critical issues before pushing"' : '';

  $(targetId).innerHTML = `<div class="panel padded">
    <h2 style="font-size:15px;margin-bottom:12px">Dry Run: ${esc(name)}</h2>
    <div class="table-wrap">
      <table><thead><tr><th>Table</th><th>Rows</th><th>Inserts</th><th>Updates</th></tr></thead><tbody>${summaryRows}</tbody></table>
    </div>
    <div style="margin-top:14px" class="table-wrap">
      <table><thead><tr><th>Severity</th><th>Table</th><th>Issue</th></tr></thead><tbody>${issueRows || tableEmpty(3, 'No validation issues found')}</tbody></table>
    </div>
    <div style="margin-top:16px;display:flex;gap:8px;align-items:center;flex-wrap:wrap">
      <button class="btn btn-primary" onclick="pushBulkData()" ${pushDisabled}>Push to Supabase</button>
      ${dryRun.hasCritical ? '<span class="badge badge-red">Blocked by critical issues</span>' : '<span class="badge badge-green">Ready to push</span>'}
    </div>
  </div>`;
}

async function pushBulkData() {
  if (!requirePermission('bulk:write', 'push bulk imports')) return;
  const data = window._bulkData;
  if (!data) return;
  if (window._bulkDryRun?.hasCritical) {
    alert('Fix critical dry-run issues before pushing.');
    return;
  }
  const totalRows = ['routes', 'stops', 'shapes', 'trips', 'stop_times']
    .reduce((sum, t) => sum + (data[t]?.length || 0), 0);
  let pushedRows = 0;
  const updateProgress = (label) => {
    const pct = totalRows > 0 ? Math.round((pushedRows / totalRows) * 100) : 0;
    $('bulk-result').innerHTML = `<div class="table-loading">${esc(label)} — ${pushedRows.toLocaleString()} / ${totalRows.toLocaleString()} rows (${pct}%)</div>`;
  };
  updateProgress('Pushing data');
  try {
    const tables = ['routes', 'stops', 'shapes', 'trips', 'stop_times'];
    for (const table of tables) {
      if (!data[table]?.length) continue;
      for (let i = 0; i < data[table].length; i += 500) {
        const chunk = data[table].slice(i, i + 500);
        const options = table === 'routes' ? { onConflict: 'route_id' } : undefined;
        const { error } = options ? await sb.from(table).upsert(chunk, options) : await sb.from(table).upsert(chunk);
        if (error) throw new Error(table + ': ' + error.message);
        pushedRows += chunk.length;
        updateProgress('Pushing ' + table);
      }
    }
    clearCoreCache();
    await writeAudit('bulk_import.push', 'bulk_import', 'json', { summary: window._bulkDryRun?.summary || null });
    $('bulk-result').innerHTML = '<div class="sql-success">All data pushed successfully.</div>';
  } catch (e) {
    $('bulk-result').innerHTML = '<div class="sql-error">Error: ' + esc(e.message) + '</div>';
  }
}
window.pushBulkData = pushBulkData;

$('bulk-fetch-public').addEventListener('click', async () => {
  if (!requirePermission('bulk:write', 'preview public imports')) return;
  const url = $('bulk-public-url').value.trim();
  if (!url) {
    alert('Enter a URL');
    return;
  }
  $('bulk-public-preview').innerHTML = '<div class="table-loading">Fetching data...</div>';
  try {
    const res = await fetch(url);
    if (!res.ok) throw new Error('HTTP ' + res.status);
    const data = await res.json();
    window._publicData = data;
    const normalized = Array.isArray(data) ? { routes: data } : data;
    const dryRun = await buildBulkDryRun(normalized);
    window._bulkData = normalized;
    window._bulkDryRun = dryRun;
    renderBulkDryRun(url, normalized, dryRun, 'bulk-public-preview');
  } catch (e) {
    $('bulk-public-preview').innerHTML = '<div class="sql-error">' + esc(e.message) + '</div>';
  }
});

async function pushPublicData() {
  if (!requirePermission('bulk:write', 'push public imports')) return;
  const data = window._publicData;
  if (!data) return;
  await pushBulkData();
  clearCoreCache();
}
window.pushPublicData = pushPublicData;

let rbMap = null;
let rbInitialized = false;
let rbMode = 'route';
let rbPinMode = null; // 'origin' | 'dest' | null
let rbOrigin = null;
let rbDest = null;
let rbWaypoints = [];
let rbRouteCoords = [];
let rbStops = [];
let rbOriginMarker = null;
let rbDestMarker = null;
let rbWaypointMarkers = [];
let rbStopMarkers = [];
let rbRouteSourceReady = false;
let rbPendingRouteGeo = null;

function rbMapMessage(message, type = 'table-loading') {
  const status = $('rb-map-status');
  if (!status) return;
  status.className = 'rb-map-status ' + (type === 'sql-error' ? 'error' : 'info');
  status.textContent = message;
  status.style.display = 'block';
}

function emptyRouteGeometry() {
  return { type: 'LineString', coordinates: [] };
}

function clearRBMapMessage() {
  const status = $('rb-map-status');
  if (!status) return;
  status.textContent = '';
  status.style.display = 'none';
}

function setRBRouteGeometry(geometry) {
  const geo = geometry || emptyRouteGeometry();
  const source = rbMap?.getSource?.('route-line');
  if (!source || !rbRouteSourceReady) {
    rbPendingRouteGeo = geo;
    return;
  }
  source.setData({ type: 'Feature', geometry: geo });
}

function initRouteBuilder() {
  if (!requirePermission('routes:write', 'build routes')) return;
  if (rbInitialized) setTimeout(() => rbMap?.resize(), 200);
}

function initRBMapInstance() {
  if (rbInitialized) return;
  if (!MAPBOX_TOKEN) {
    rbMapMessage('Mapbox token is missing. Add MAPBOX_ACCESS_TOKEN or MAPBOX_TOKEN to the admin config before using Route Builder.', 'sql-error');
    return;
  }
  if (!window.mapboxgl) {
    rbMapMessage('Mapbox script did not load.', 'sql-error');
    return;
  }
  mapboxgl.accessToken = MAPBOX_TOKEN;
  try {
    rbMap = new mapboxgl.Map({
      container: 'rb-map',
      style: 'mapbox://styles/mapbox/streets-v12',
      center: [121.03, 14.7],
      zoom: 13,
    });
  } catch (e) {
    rbMapMessage('Mapbox failed to start: ' + e.message, 'sql-error');
    return;
  }
  rbInitialized = true;

  rbMap.on('load', () => {
    clearRBMapMessage();
    if (!rbMap.getSource('route-line')) {
      rbMap.addSource('route-line', { type: 'geojson', data: { type: 'Feature', geometry: rbPendingRouteGeo || emptyRouteGeometry() } });
    }
    if (!rbMap.getLayer('route-line-layer')) {
      rbMap.addLayer({ id: 'route-line-layer', type: 'line', source: 'route-line', paint: { 'line-color': '#3B82F6', 'line-width': 5, 'line-opacity': .9 } });
    }
    rbRouteSourceReady = true;
    if (rbPendingRouteGeo) {
      setRBRouteGeometry(rbPendingRouteGeo);
      rbPendingRouteGeo = null;
    }
    rbMap.resize();
  });

  rbMap.on('error', (e) => {
    const message = e?.error?.message || e?.message || '';
    if (/token|unauthorized|forbidden/i.test(message)) {
      rbMapMessage('Mapbox rejected the admin token. Check MAPBOX_ACCESS_TOKEN / MAPBOX_TOKEN in the admin deployment config.', 'sql-error');
    }
  });

  rbMap.on('click', (e) => {
    if (rbPinMode === 'origin') {
      setRBOrigin(e.lngLat.lat, e.lngLat.lng, `${e.lngLat.lat.toFixed(5)}, ${e.lngLat.lng.toFixed(5)}`);
      clearPinMode();
      return;
    }
    if (rbPinMode === 'dest') {
      setRBDest(e.lngLat.lat, e.lngLat.lng, `${e.lngLat.lat.toFixed(5)}, ${e.lngLat.lng.toFixed(5)}`);
      clearPinMode();
      return;
    }
    if (rbMode === 'route') {
      if (rbOrigin && rbDest) {
        rbWaypoints.push([e.lngLat.lat, e.lngLat.lng]);
        rebuildRoute();
      }
      return;
    }
    if (!rbRouteCoords.length) {
      alert('Draw a route first.');
      return;
    }
    const snapped = snapToRoute(e.lngLat.lat, e.lngLat.lng);
    const idx = rbStops.length + 1;
    const stopId = $('rb-id-preview').value + '_S' + String(idx).padStart(2, '0');
    rbStops.push({ id: stopId, name: 'Stop ' + idx, lat: snapped[0], lon: snapped[1] });
    renderRBStops();
    drawRBStopMarkers();
  });

  setTimeout(() => rbMap.resize(), 200);
}

function setupGeoSearch(inputId, resultsId, setter) {
  const input = $(inputId);
  const results = $(resultsId);
  let geoTimer = null;
  input.addEventListener('input', () => {
    clearTimeout(geoTimer);
    const q = input.value.trim();
    if (q.length < 3) {
      results.style.display = 'none';
      return;
    }
    results.innerHTML = '<div class="rb-search-item muted loading">Searching…</div>';
    results.style.display = 'block';
    geoTimer = setTimeout(async () => {
      try {
        const places = await searchRouteBuilderPlaces(q);
        results.innerHTML = places.length
          ? places.map((place, i) => `<div class="rb-search-item" data-index="${i}">
              <strong>${esc(place.name)}</strong>
              <span>${esc(place.address || (place.provider === 'google' ? 'Google Places' : 'OpenStreetMap'))}</span>
            </div>`).join('')
          : '<div class="rb-search-item muted">No places found — try a more specific name</div>';
        results.style.display = 'block';
        results.querySelectorAll('.rb-search-item[data-index]').forEach((item) => {
          item.addEventListener('click', async () => {
            const place = places[Number(item.dataset.index)];
            if (!place) return;
            try {
              item.classList.add('loading');
              const resolved = await resolveRouteBuilderPlace(place);
              input.value = resolved.name;
              results.style.display = 'none';
              setter(resolved.lat, resolved.lon, resolved.name);
            } catch (e) {
              rbMapMessage('Place lookup failed: ' + e.message, 'sql-error');
            }
          });
        });
      } catch (e) {
        rbMapMessage('Place search failed: ' + e.message, 'sql-error');
        results.style.display = 'none';
      }
    }, 1200);
  });
  input.addEventListener('keydown', (e) => {
    if (e.key === 'Escape') results.style.display = 'none';
  });
}

async function fetchJson(url) {
  const res = await fetch(url);
  const text = await res.text();
  let data = {};
  try {
    data = text ? JSON.parse(text) : {};
  } catch (_) {
    throw new Error(text.slice(0, 160) || `HTTP ${res.status}`);
  }
  if (!res.ok) throw new Error(data.error || `HTTP ${res.status}`);
  return data;
}

async function searchRouteBuilderPlaces(query) {
  const providers = [
    searchGooglePlacesViaProxy(query),
    searchNominatim(query),
  ];
  const errors = [];
  for (const provider of providers) {
    try {
      const places = await provider;
      if (places.length) return places;
    } catch (e) {
      errors.push(e.message);
    }
  }
  return [];
}

async function searchGooglePlacesViaProxy(query) {
  const data = await fetchJson(`${PLACES_PROXY_URL}?type=autocomplete&q=${encodeURIComponent(query)}`);
  return (data.results || []).map((place) => ({
    provider: 'google',
    name: place.name,
    placeId: place.placeId,
  }));
}

async function searchGooglePlacesDirect(query) {
  const url = 'https://maps.googleapis.com/maps/api/place/autocomplete/json'
    + `?input=${encodeURIComponent(query)}`
    + '&components=country:ph'
    + '&location=14.5995,120.9842'
    + '&radius=70000'
    + `&key=${encodeURIComponent(GOOGLE_MAPS_KEY)}`;
  const data = await fetchJson(url);
  if (data.status && !['OK', 'ZERO_RESULTS'].includes(data.status)) {
    throw new Error(data.error_message || data.status);
  }
  return (data.predictions || []).map((place) => ({
    provider: 'google',
    name: place.description,
    placeId: place.place_id,
  }));
}

let nominatimLastReq = 0;

async function searchNominatim(query) {
  if (!query || query.length < 3) return [];
  const now = Date.now();
  const gap = nominatimLastReq ? now - nominatimLastReq : Infinity;
  if (gap < 1100) await new Promise((r) => setTimeout(r, 1100 - gap));
  nominatimLastReq = Date.now();

  const params = new URLSearchParams({
    q: query,
    format: 'json',
    countrycodes: 'ph',
    limit: '6',
    viewbox: '120.85,14.35,121.15,14.80',
    bounded: '0',
    addressdetails: '1',
  });
  const res = await fetch(`https://nominatim.openstreetmap.org/search?${params}`, {
    headers: { 'User-Agent': 'ParaAdminDashboard/1.0 (para.ph)' },
  });
  if (!res.ok) return [];
  const data = await res.json();
  return data.map((item) => {
    const parts = item.display_name.split(',').map((s) => s.trim()).filter(Boolean);
    return {
      provider: 'nominatim',
      name: parts[0],
      address: parts.slice(1, 4).join(', '),
      lat: parseFloat(item.lat),
      lon: parseFloat(item.lon),
    };
  }).filter((p) => Number.isFinite(p.lat) && Number.isFinite(p.lon));
}

async function resolveRouteBuilderPlace(place) {
  if (Number.isFinite(place.lat) && Number.isFinite(place.lon)) return place;
  if (place.provider !== 'google' || !place.placeId) throw new Error('Missing place coordinates.');

  const providers = [geocodeGooglePlaceViaProxy(place)];
  if (GOOGLE_MAPS_KEY) providers.push(geocodeGooglePlaceDirect(place));
  let lastError = null;
  for (const provider of providers) {
    try {
      return await provider;
    } catch (e) {
      lastError = e;
    }
  }
  throw lastError || new Error('Place could not be geocoded.');
}

async function geocodeGooglePlaceViaProxy(place) {
  const data = await fetchJson(`${PLACES_PROXY_URL}?type=geocode&place_id=${encodeURIComponent(place.placeId)}`);
  return {
    provider: 'google',
    name: data.name || place.name,
    lat: Number(data.lat),
    lon: Number(data.lon),
  };
}

async function geocodeGooglePlaceDirect(place) {
  const data = await fetchJson(`https://maps.googleapis.com/maps/api/geocode/json?place_id=${encodeURIComponent(place.placeId)}&key=${encodeURIComponent(GOOGLE_MAPS_KEY)}`);
  if (data.status && data.status !== 'OK') throw new Error(data.error_message || data.status);
  const result = data.results?.[0];
  const loc = result?.geometry?.location;
  if (!loc) throw new Error('No coordinates returned.');
  return {
    provider: 'google',
    name: place.name,
    lat: Number(loc.lat),
    lon: Number(loc.lng),
  };
}

function setRBOrigin(lat, lon, label) {
  rbOrigin = [lat, lon];
  if (rbOriginMarker) rbOriginMarker.remove();
  rbOriginMarker = new mapboxgl.Marker({ color: '#16A34A' }).setLngLat([lon, lat]).addTo(rbMap);
  rbMap.flyTo({ center: [lon, lat], zoom: 14 });
  if (label) $('rb-origin-input').value = label;
  if (rbDest) rebuildRoute();
}

function setRBDest(lat, lon, label) {
  rbDest = [lat, lon];
  if (rbDestMarker) rbDestMarker.remove();
  rbDestMarker = new mapboxgl.Marker({ color: '#EF4444' }).setLngLat([lon, lat]).addTo(rbMap);
  if (label) $('rb-dest-input').value = label;
  if (rbOrigin) rebuildRoute();
}

function clearPinMode() {
  rbPinMode = null;
  $('rb-pin-origin').classList.remove('active');
  $('rb-pin-dest').classList.remove('active');
  $('rb-pin-hint').style.display = 'none';
  if (rbMap?.getCanvas()) rbMap.getCanvas().style.cursor = '';
}

$('rb-pin-origin').addEventListener('click', () => {
  if (rbPinMode === 'origin') { clearPinMode(); return; }
  rbPinMode = 'origin';
  $('rb-pin-origin').classList.add('active');
  $('rb-pin-dest').classList.remove('active');
  $('rb-pin-hint').textContent = 'Click anywhere on the map to set the origin point';
  $('rb-pin-hint').style.display = 'block';
  if (rbMap?.getCanvas()) rbMap.getCanvas().style.cursor = 'crosshair';
});

$('rb-pin-dest').addEventListener('click', () => {
  if (rbPinMode === 'dest') { clearPinMode(); return; }
  rbPinMode = 'dest';
  $('rb-pin-dest').classList.add('active');
  $('rb-pin-origin').classList.remove('active');
  $('rb-pin-hint').textContent = 'Click anywhere on the map to set the destination point';
  $('rb-pin-hint').style.display = 'block';
  if (rbMap?.getCanvas()) rbMap.getCanvas().style.cursor = 'crosshair';
});

setupGeoSearch('rb-origin-input', 'rb-origin-results', (lat, lon, label) => {
  setRBOrigin(lat, lon, label);
});

setupGeoSearch('rb-dest-input', 'rb-dest-results', (lat, lon, label) => {
  setRBDest(lat, lon, label);
});

async function rebuildRoute() {
  if (!rbOrigin || !rbDest) return;
  try {
    if (!MAPBOX_TOKEN) throw new Error('Mapbox token is missing.');
    if (!rbMap) throw new Error('Map is not ready yet.');
    const coords = [rbOrigin, ...rbWaypoints, rbDest];
    const coordStr = coords.map((c) => `${c[1]},${c[0]}`).join(';');
    const res = await fetch(`https://api.mapbox.com/directions/v5/mapbox/driving/${coordStr}?geometries=geojson&overview=full&access_token=${MAPBOX_TOKEN}`);
    if (!res.ok) {
      const text = await res.text();
      throw new Error(`Mapbox Directions HTTP ${res.status}: ${text.slice(0, 180)}`);
    }
    const data = await res.json();
    if (data.code && data.code !== 'Ok') {
      throw new Error(data.message || `Mapbox Directions returned ${data.code}.`);
    }
    const geo = data.routes?.[0]?.geometry;
    if (!geo) {
      alert('No route found.');
      return;
    }
    rbRouteCoords = geo.coordinates.map((c) => [c[1], c[0]]);
    setRBRouteGeometry(geo);
    rbWaypointMarkers.forEach((m) => m.remove());
    rbWaypointMarkers = rbWaypoints.map((w) => new mapboxgl.Marker({ color: '#F59E0B', scale: .7 }).setLngLat([w[1], w[0]]).addTo(rbMap));
    const bounds = new mapboxgl.LngLatBounds();
    rbRouteCoords.forEach((c) => bounds.extend([c[1], c[0]]));
    rbMap.fitBounds(bounds, { padding: 60 });
  } catch (e) {
    alert('Route request failed: ' + e.message);
  }
}

function snapToRoute(lat, lon) {
  if (!rbRouteCoords.length) return [lat, lon];
  let minDist = Infinity;
  let closest = rbRouteCoords[0];
  for (let i = 0; i < rbRouteCoords.length - 1; i++) {
    const [lat1, lon1] = rbRouteCoords[i];
    const [lat2, lon2] = rbRouteCoords[i + 1];
    const denom = ((lat2 - lat1) ** 2 + (lon2 - lon1) ** 2) || 1;
    const t = Math.max(0, Math.min(1, ((lat - lat1) * (lat2 - lat1) + (lon - lon1) * (lon2 - lon1)) / denom));
    const pLat = lat1 + t * (lat2 - lat1);
    const pLon = lon1 + t * (lon2 - lon1);
    const d = (pLat - lat) ** 2 + (pLon - lon) ** 2;
    if (d < minDist) {
      minDist = d;
      closest = [pLat, pLon];
    }
  }
  return closest;
}

function drawRBStopMarkers() {
  rbStopMarkers.forEach((m) => m.remove());
  rbStopMarkers = rbStops.map((s, i) => {
    const el = document.createElement('div');
    el.style.cssText = 'width:26px;height:26px;border-radius:50%;background:#3B82F6;color:#fff;font-size:12px;font-weight:800;display:flex;align-items:center;justify-content:center;border:2px solid #fff;';
    el.textContent = i + 1;
    return new mapboxgl.Marker({ element: el }).setLngLat([s.lon, s.lat]).addTo(rbMap);
  });
}

function renderRBStops() {
  $('rb-stop-count').textContent = rbStops.length;
  $('rb-stops-list').innerHTML = rbStops.map((s, i) => `<div class="rb-stop-item">
    <span class="num">${i + 1}</span>
    <input value="${esc(s.name)}" placeholder="Stop name" title="ID: ${esc(s.id)}" onchange="rbUpdateStop(${i}, 'name', this.value)" />
    <button class="del-btn" onclick="rbRemoveStop(${i})">×</button>
  </div>`).join('');
  const _rbIsUV = parseInt($('rb-type').selectedOptions[0]?.dataset.routeType || '0', 10) === 4;
  $('rb-next2').disabled = (!rbStops.length && !_rbIsUV) || rbRouteCoords.length === 0;
}

window.rbStops = rbStops;
window.rbUpdateStop = function (i, field, value) {
  if (!rbStops[i]) return;
  rbStops[i][field] = value;
  window.rbStops = rbStops;
};
window.rbRemoveStop = function (i) {
  rbStops.splice(i, 1);
  window.rbStops = rbStops;
  renderRBStops();
  drawRBStopMarkers();
};

$$('.rb-mode-btn').forEach((btn) => {
  btn.addEventListener('click', () => {
    $$('.rb-mode-btn').forEach((b) => b.classList.remove('active'));
    btn.classList.add('active');
    rbMode = btn.dataset.mode;
    $('rb-stops-panel').style.display = rbMode === 'stops' ? '' : 'none';
  });
});

$('rb-clear-route').addEventListener('click', () => {
  rbPinMode = null;
  if ($('rb-pin-hint')) $('rb-pin-hint').style.display = 'none';
  if ($('rb-pin-origin')) $('rb-pin-origin').classList.remove('active');
  if ($('rb-pin-dest')) $('rb-pin-dest').classList.remove('active');
  rbOrigin = null;
  rbDest = null;
  rbWaypoints = [];
  rbRouteCoords = [];
  rbStops = [];
  window.rbStops = rbStops;
  if (rbOriginMarker) rbOriginMarker.remove();
  if (rbDestMarker) rbDestMarker.remove();
  rbOriginMarker = null;
  rbDestMarker = null;
  rbWaypointMarkers.forEach((m) => m.remove());
  rbWaypointMarkers = [];
  rbStopMarkers.forEach((m) => m.remove());
  rbStopMarkers = [];
  setRBRouteGeometry(emptyRouteGeometry());
  $('rb-origin-input').value = '';
  $('rb-dest-input').value = '';
  renderRBStops();
});

function normalizeIdPart(value) {
  return String(value || '')
    .trim()
    .toUpperCase()
    .replace(/[^A-Z0-9]+/g, '_')
    .replace(/^_+|_+$/g, '');
}

function reverseText(text, fallbackSuffix = 'RETURN') {
  const raw = String(text || '').trim();
  const parts = raw.split(/\s*(?:-|to|TO|->)\s*/).filter(Boolean);
  if (parts.length >= 2) return parts.reverse().join(' - ');
  return raw ? raw + ' - ' + fallbackSuffix : '';
}

function reverseSuffix(text) {
  const raw = String(text || '').trim();
  const parts = raw.split(/\s*(?:-|to|TO|->|_TO_)\s*/).filter(Boolean);
  if (parts.length >= 2) return normalizeIdPart(parts.reverse().join('_'));
  const underscoreParts = raw.split('_').filter(Boolean);
  if (underscoreParts.length >= 3) {
    const last = underscoreParts[underscoreParts.length - 1];
    const firstSide = underscoreParts.slice(0, -1).join('_');
    return normalizeIdPart(last + '_' + firstSide);
  }
  return normalizeIdPart(raw + '_RETURN');
}

function validateRBStep1() {
  const type = $('rb-type').value;
  const suffix = $('rb-suffix').value.trim();
  const longname = $('rb-longname').value.trim();
  const returnEnabled = $('rb-return-enabled').checked;
  const opt = $('rb-type').selectedOptions[0];
  if (type && suffix) {
    $('rb-id-preview').value = type + '_' + normalizeIdPart(suffix);
    $('rb-agency').value = opt?.dataset.agency || '';
    if (!$('rb-return-id').dataset.touched) $('rb-return-id').value = type + '_' + reverseSuffix(suffix);
  }
  const routeType = parseInt(opt?.dataset.routeType || '0', 10);
  const isUV = routeType === 4;
  $('rb-fare-uv').style.display = (type && isUV) ? '' : 'none';
  $('rb-fare-standard').style.display = (type && !isUV) ? '' : 'none';
  if (longname && !$('rb-return-longname').dataset.touched) $('rb-return-longname').value = reverseText(longname);
  $('rb-return-fields').style.display = returnEnabled ? 'grid' : 'none';
  const validReturn = !returnEnabled || ($('rb-return-id').value.trim() && $('rb-return-longname').value.trim() && $('rb-return-id').value.trim() !== $('rb-id-preview').value.trim());
  $('rb-next1').disabled = !(type && suffix && longname && validReturn);
}

['rb-type', 'rb-suffix', 'rb-longname', 'rb-return-enabled'].forEach((id) => {
  $(id).addEventListener('input', validateRBStep1);
  $(id).addEventListener('change', validateRBStep1);
});
['rb-return-id', 'rb-return-longname'].forEach((id) => {
  $(id).addEventListener('input', () => {
    $(id).dataset.touched = '1';
    validateRBStep1();
  });
});

function goToRBStep(step) {
  $$('.rb-panel').forEach((p) => { p.style.display = 'none'; });
  $('rb-step' + step).style.display = '';
  $$('.rb-step').forEach((s) => {
    const n = parseInt(s.dataset.step, 10);
    s.classList.remove('active', 'done');
    if (n === step) s.classList.add('active');
    if (n < step) s.classList.add('done');
  });
  if (step === 2) {
    initRBMapInstance();
    setTimeout(() => rbMap?.resize(), 200);
  }
  if (step === 3) buildRBSummary();
}

$('rb-next1').addEventListener('click', () => goToRBStep(2));
$('rb-back2').addEventListener('click', () => goToRBStep(1));
$('rb-next2').addEventListener('click', () => goToRBStep(3));
$('rb-back3').addEventListener('click', () => goToRBStep(2));

function makeShapeId(offset = 0) {
  return Math.floor(Date.now() / 1000) + offset;
}

function buildRBSummary() {
  const routeId = $('rb-id-preview').value;
  const routeType = parseInt($('rb-type').selectedOptions[0]?.dataset.routeType || '3', 10);
  const typeLabel = $('rb-type').selectedOptions[0]?.textContent || '';
  const agency = $('rb-agency').value;
  const longname = $('rb-longname').value.trim();
  const returnEnabled = $('rb-return-enabled').checked;
  const returnRouteId = $('rb-return-id').value.trim();
  const returnLongname = $('rb-return-longname').value.trim();
  const shapeId = makeShapeId(0);
  const returnShapeId = makeShapeId(1);
  const isUV = routeType === 4;
  const flatFare = isUV ? (parseFloat($('rb-flat-fare').value) || null) : null;
  const baseFare = !isUV ? (parseFloat($('rb-base-fare').value) || null) : null;
  const farePerKm = !isUV ? (parseFloat($('rb-per-km').value) || null) : null;
  const minKm = !isUV ? (parseFloat($('rb-min-km').value) || null) : null;

  const fareLabel = isUV
    ? (flatFare != null ? `₱${flatFare.toFixed(2)} flat` : 'No fare set')
    : (baseFare != null ? `₱${baseFare.toFixed(2)} base + ₱${(farePerKm || 0).toFixed(2)}/km` : 'No fare set');

  $('rb-summary').innerHTML = `
    <div class="summary-grid">
      <div class="summary-tile"><span>Forward ID</span><strong>${esc(routeId)}</strong></div>
      <div class="summary-tile"><span>Type</span><strong>${esc(typeLabel)}</strong></div>
      <div class="summary-tile"><span>Fare</span><strong>${fareLabel}</strong></div>
      <div class="summary-tile"><span>Stops</span><strong>${rbStops.length ? fmtNum(rbStops.length) : (isUV ? 'Auto (2 terminals)' : fmtNum(rbStops.length))}</strong></div>
      <div class="summary-tile"><span>Shape Points</span><strong>${fmtNum(rbRouteCoords.length)}</strong></div>
      ${returnEnabled ? `<div class="summary-tile"><span>Return ID</span><strong>${esc(returnRouteId)}</strong></div>
      <div class="summary-tile"><span>Return Name</span><strong>${esc(returnLongname)}</strong></div>` : ''}
    </div>
    <div class="notice success">Tables to be modified: routes, stops, shapes, trips, stop_times. ${returnEnabled ? 'The return route will reuse the same stops in reverse order.' : 'Only one direction will be created.'}</div>
    <div class="table-wrap" style="margin-top:14px">
      <table>
        <thead><tr><th>Seq</th><th>Stop ID</th><th>Name</th><th>Lat</th><th>Lon</th></tr></thead>
        <tbody>${rbStops.length ? rbStops.map((s, i) => `<tr><td>${i + 1}</td><td class="mono">${esc(s.id)}</td><td>${esc(s.name)}</td><td>${s.lat.toFixed(5)}</td><td>${s.lon.toFixed(5)}</td></tr>`).join('') : (isUV ? '<tr><td colspan="5" style="color:var(--text-secondary)">Terminals will be auto-generated from origin &amp; destination</td></tr>' : '')}</tbody>
      </table>
    </div>`;

  window._rbPushData = { routeId, longname, agency, routeType, returnEnabled, returnRouteId, returnLongname, shapeId, returnShapeId, flatFare, baseFare, farePerKm, minKm };
}

$('rb-push').addEventListener('click', async () => {
  if (!requirePermission('routes:write', 'push built routes')) return;
  const d = window._rbPushData;
  if (!d) return;
  $('rb-push-result').innerHTML = '<div class="table-loading">Pushing to Supabase...</div>';
  try {
    if (!rbRouteCoords.length) throw new Error('Route geometry is required. Draw the route on the map first.');
    // UV Express: auto-generate terminal stops from origin/destination if none placed.
    const isUV = Number(d.routeType) === 4;
    const effectiveStops = (isUV && !rbStops.length && rbOrigin && rbDest)
      ? [
          { id: d.routeId + '_ORIG', name: $('rb-origin-input').value || 'Origin Terminal', lat: rbOrigin[0], lon: rbOrigin[1] },
          { id: d.routeId + '_DEST', name: $('rb-dest-input').value || 'Destination Terminal', lat: rbDest[0], lon: rbDest[1] },
        ]
      : rbStops;
    if (!effectiveStops.length) throw new Error('Stops are required. Use Stop Placement mode to add stops along the route.');
    const forwardSuffix = normalizeIdPart($('rb-suffix').value);
    const fareArgs = { flatFare: d.flatFare, baseFare: d.baseFare, farePerKm: d.farePerKm, minKm: d.minKm };
    const isUpdate = !!window._rbEditMode;
    await insertBuiltRoute({
      routeId: d.routeId,
      shortName: forwardSuffix,
      longName: d.longname,
      agency: d.agency,
      routeType: d.routeType,
      shapeId: d.shapeId,
      directionId: 0,
      coords: rbRouteCoords,
      stops: effectiveStops,
      tripSuffix: 'FWD',
      isUpdate,
      ...fareArgs,
    });
    if (d.returnEnabled) {
      const returnStops = isUV && !rbStops.length
        ? [...effectiveStops].reverse()
        : [...rbStops].reverse();
      await insertBuiltRoute({
        routeId: d.returnRouteId,
        shortName: normalizeIdPart(d.returnLongname),
        longName: d.returnLongname,
        agency: d.agency,
        routeType: d.routeType,
        shapeId: d.returnShapeId,
        directionId: 1,
        coords: [...rbRouteCoords].reverse(),
        stops: returnStops,
        tripSuffix: 'RET',
        isUpdate,
        ...fareArgs,
      });
    }
    clearCoreCache();
    await writeAudit('route_builder.push', 'route', d.routeId, {
      return_route_id: d.returnEnabled ? d.returnRouteId : null,
      stops: rbStops.length,
      shape_points: rbRouteCoords.length,
    });
    $('rb-push-result').innerHTML = `<div class="sql-success">Route <strong>${esc(d.routeId)}</strong>${d.returnEnabled ? ' and return route <strong>' + esc(d.returnRouteId) + '</strong>' : ''} pushed successfully.<br><button class="btn btn-primary" style="margin-top:12px" onclick="resetRouteBuilder()">Build Another Route</button></div>`;
  } catch (e) {
    $('rb-push-result').innerHTML = '<div class="sql-error">' + esc(e.message) + '</div>';
  }
});

async function insertBuiltRoute({ routeId, shortName, longName, agency, routeType, shapeId, directionId, coords, stops, tripSuffix, flatFare, baseFare, farePerKm, minKm, isUpdate = false }) {
  const writeError = (table, id, error) => {
    let message = `${table} (${id}): ${error.message}`;
    if (/row-level security|permission denied|not authorized|forbidden/i.test(error.message || '')) {
      message += ' Apply admin/supabase/migrations/007_admin_roles_audit_rls.sql and use a superadmin, admin, or operator account.';
    }
    return message;
  };
  const isUV = Number(routeType) === 4;
  const routeRow = {
    route_id: routeId,
    route_short_name: shortName,
    route_long_name: longName,
    route_type: routeType,
    agency_id: agency,
    base_fare: isUV ? flatFare : baseFare,
    fare_per_km: isUV ? 0 : farePerKm,
    min_km: isUV ? 0 : minKm,
  };

  // In edit mode: delete old shape, trips, stop_times before re-inserting
  if (isUpdate) {
    const { data: oldTrips } = await sb.from('trips').select('trip_id, shape_id').eq('route_id', routeId);
    for (const ot of oldTrips || []) {
      await sb.from('stop_times').delete().eq('trip_id', ot.trip_id);
      await sb.from('trips').delete().eq('trip_id', ot.trip_id);
      if (ot.shape_id != null) await sb.from('shapes').delete().eq('shape_id', ot.shape_id);
    }
  }

  const routeOp = isUpdate
    ? sb.from('routes').upsert(routeRow, { onConflict: 'route_id' })
    : sb.from('routes').insert(routeRow);
  const { error: routeError } = await routeOp;
  if (routeError) throw new Error(writeError('routes', routeId, routeError));

  for (const stop of stops) {
    const { data: existing, error: lookupError } = await sb.from('stops').select('stop_id').eq('stop_id', stop.id).limit(1);
    if (lookupError) throw new Error('stops lookup: ' + lookupError.message);
    if (!existing?.length) {
      const { error } = await sb.from('stops').insert({ stop_id: stop.id, stop_name: stop.name, stop_lat: stop.lat, stop_lon: stop.lon, location_type: 0 });
      if (error) throw new Error(writeError('stops', stop.id, error));
    }
  }

  const shapeRows = coords.map((c, i) => ({ shape_id: shapeId, shape_pt_sequence: i + 1, shape_pt_lat: c[0], shape_pt_lon: c[1] }));
  for (let i = 0; i < shapeRows.length; i += 500) {
    const { error } = await sb.from('shapes').insert(shapeRows.slice(i, i + 500));
    if (error) throw new Error(writeError('shapes', routeId, error));
  }

  const tripId = routeId + '_' + tripSuffix;
  const { error: tripError } = await sb.from('trips').insert({
    trip_id: tripId,
    route_id: routeId,
    service_id: ($('rb-service-id')?.value || 'all_week'),
    direction_id: directionId,
    shape_id: shapeId,
    trip_headsign: longName,
  });
  if (tripError) throw new Error(writeError('trips', routeId, tripError));

  const stopTimeRows = stops.map((s, i) => ({ trip_id: tripId, stop_id: s.id, stop_sequence: i + 1, pickup_type: 0, drop_off_type: 0 }));
  const { error: stopTimesError } = await sb.from('stop_times').insert(stopTimeRows);
  if (stopTimesError) throw new Error(writeError('stop_times', routeId, stopTimesError));
}

function resetRouteBuilder() {
  rbPinMode = null;
  if ($('rb-pin-hint')) $('rb-pin-hint').style.display = 'none';
  if ($('rb-pin-origin')) $('rb-pin-origin').classList.remove('active');
  if ($('rb-pin-dest')) $('rb-pin-dest').classList.remove('active');
  rbOrigin = null;
  rbDest = null;
  rbWaypoints = [];
  rbRouteCoords = [];
  rbStops = [];
  window.rbStops = rbStops;
  rbOriginMarker?.remove();
  rbDestMarker?.remove();
  rbOriginMarker = null;
  rbDestMarker = null;
  rbWaypointMarkers.forEach((m) => m.remove());
  rbWaypointMarkers = [];
  rbStopMarkers.forEach((m) => m.remove());
  rbStopMarkers = [];
  setRBRouteGeometry(emptyRouteGeometry());
  ['rb-type', 'rb-suffix', 'rb-longname', 'rb-agency', 'rb-id-preview', 'rb-return-id', 'rb-return-longname', 'rb-origin-input', 'rb-dest-input', 'rb-flat-fare', 'rb-base-fare', 'rb-per-km', 'rb-min-km'].forEach((id) => { $(id).value = ''; delete $(id).dataset.touched; });
  $('rb-fare-uv').style.display = 'none';
  $('rb-fare-standard').style.display = 'none';
  $('rb-return-enabled').checked = true;
  $('rb-push-result').innerHTML = '';
  window._rbEditMode = null;
  renderRBStops();
  validateRBStep1();
  goToRBStep(1);
}
window.resetRouteBuilder = resetRouteBuilder;

async function openRouteInBuilder(routeId) {
  if (!requirePermission('routes:write', 'edit routes')) return;
  const r = allRSRoutes.find((x) => x.route_id === routeId);
  if (!r) return;

  resetRouteBuilder();
  goToView('routebuilder');

  // Map route_type → type prefix used in the select
  const typeMap = { 1: 'PUJ', 2: 'PUJ', 3: 'PUB', 4: 'UV', 5: 'ROUTE', 6: 'TODA' };
  const typePrefix = typeMap[r.route_type] || '';
  const suffix = routeId.startsWith(typePrefix + '_') ? routeId.slice(typePrefix.length + 1) : routeId;

  $('rb-type').value = typePrefix;
  $('rb-suffix').value = suffix;
  $('rb-longname').value = r.route_long_name || '';
  $('rb-return-enabled').checked = false;
  validateRBStep1();

  const isUV = r.route_type === 4;
  if (isUV && r.base_fare != null) {
    $('rb-flat-fare').value = r.base_fare;
  } else if (!isUV) {
    if (r.base_fare != null) $('rb-base-fare').value = r.base_fare;
    if (r.fare_per_km != null) $('rb-per-km').value = r.fare_per_km;
    if (r.min_km != null) $('rb-min-km').value = r.min_km;
  }

  window._rbEditMode = routeId;

  // Load existing shape and stops from Supabase
  try {
    const { data: trips } = await sb.from('trips').select('trip_id, shape_id').eq('route_id', routeId).limit(1);
    if (!trips?.length) return;
    const trip = trips[0];

    if (trip.shape_id != null) {
      const { data: pts } = await sb.from('shapes')
        .select('shape_pt_lat, shape_pt_lon')
        .eq('shape_id', trip.shape_id)
        .order('shape_pt_sequence');
      if (pts?.length) {
        rbRouteCoords = pts.map((p) => [p.shape_pt_lat, p.shape_pt_lon]);
        initRBMapInstance();
        setRBRouteGeometry({ type: 'LineString', coordinates: rbRouteCoords.map(([lat, lon]) => [lon, lat]) });
        if (rbMap && pts.length >= 2) {
          const bounds = new mapboxgl.LngLatBounds();
          rbRouteCoords.forEach(([lat, lon]) => bounds.extend([lon, lat]));
          rbMap.fitBounds(bounds, { padding: 60 });
        }
      }
    }

    const { data: sts } = await sb.from('stop_times')
      .select('stop_id, stops(stop_name, stop_lat, stop_lon)')
      .eq('trip_id', trip.trip_id)
      .order('stop_sequence');
    if (sts?.length) {
      rbStops = sts.map((st) => ({
        id: st.stop_id,
        name: st.stops?.stop_name || st.stop_id,
        lat: st.stops?.stop_lat,
        lon: st.stops?.stop_lon,
      }));
      window.rbStops = rbStops;
      renderRBStops();
    }
  } catch (e) {
    console.warn('Could not load existing route geometry:', e.message);
  }
}
window.openRouteInBuilder = openRouteInBuilder;

checkSession();
