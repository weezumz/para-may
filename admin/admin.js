const ADMIN_CONFIG = window.PARA_ADMIN_CONFIG || {};
const SUPABASE_URL =
  ADMIN_CONFIG.SUPABASE_URL || 'https://luezvymnwssxofecdfrm.supabase.co';
const SUPABASE_ANON =
  ADMIN_CONFIG.SUPABASE_ANON ||
  'sb_publishable_zB56e07yslC0VK1MiS9Z0g_BHHkjEbM';
const MAPBOX_TOKEN = ADMIN_CONFIG.MAPBOX_TOKEN || '';
const ADMIN_EMAILS = ADMIN_CONFIG.ADMIN_EMAILS || ['lafiloop@gmail.com'];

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

function clearCoreCache() {
  coreCache = null;
  coreCacheTime = 0;
  corePromise = null;
}

async function getCoreData(force = false) {
  const now = Date.now();
  if (!force && coreCache && now - coreCacheTime < 30000) return coreCache;
  if (!force && corePromise) return corePromise;

  corePromise = Promise.all([
    optionalSelectAll('routes', '*', (q) => q.order('route_id')),
    optionalSelectAll('trips', 'trip_id,route_id,direction_id,shape_id'),
    optionalSelectAll('stops', 'stop_id,stop_name,location_type,stop_lat,stop_lon'),
    optionalSelectAll('stop_times', 'trip_id,stop_id,stop_sequence'),
    safeCount('shapes'),
    safeCount('saved_routes'),
    loadReportSignals(true),
    optionalSelectAll('commute_analytics', '*', (q) => q.order('completed_at', { ascending: false })),
  ]).then(([routes, trips, stops, stopTimes, shapeCount, savedCount, reportSignals, commuteAnalytics]) => {
    coreCache = { routes, trips, stops, stopTimes, shapeCount, savedCount, reportSignals, commuteAnalytics };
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
  const missingFares = routes.filter((r) => r.base_fare == null || r.fare_per_km == null || r.min_km == null).length;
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
  if (Number.isFinite(estimate) && estimate > 0) return estimate;
  if (Number.isFinite(actual) && actual > 0) return actual;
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
    '#1565c0',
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
    '#c56a09',
  );
}

async function checkSession() {
  const { data: { session } } = await sb.auth.getSession();
  if (session && ADMIN_EMAILS.includes(session.user.email)) showApp(session.user);
}

$('login-btn').addEventListener('click', async () => {
  const email = $('login-email').value.trim();
  const password = $('login-password').value;
  showNotice('login-error', '');
  if (!email || !password) {
    showNotice('login-error', 'Please fill in both fields.');
    return;
  }
  const { data, error } = await sb.auth.signInWithPassword({ email, password });
  if (error) {
    showNotice('login-error', error.message);
    return;
  }
  if (!ADMIN_EMAILS.includes(data.user.email)) {
    await sb.auth.signOut();
    showNotice('login-error', 'Access denied. This account is not in the admin allowlist.');
    return;
  }
  showApp(data.user);
});

$('login-password').addEventListener('keydown', (e) => {
  if (e.key === 'Enter') $('login-btn').click();
});

$('signout-btn').addEventListener('click', async () => {
  await sb.auth.signOut();
  $('app-shell').style.display = 'none';
  $('login-screen').style.display = 'flex';
});

function showApp(user) {
  $('login-screen').style.display = 'none';
  $('app-shell').style.display = 'flex';
  const email = user.email || '';
  $('user-email-display').textContent = email;
  $('user-avatar').textContent = email[0]?.toUpperCase() || 'A';
  loadDashboard();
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
  bulkupload: ['Bulk Import', 'Batch insert or update transit data'],
};

const viewLoaders = {
  dashboard: loadDashboard,
  routebuilder: initRouteBuilder,
  routes: loadRouteSelection,
  reports: loadReports,
  users: loadUsers,
  fares: loadFares,
  notifications: loadNotifications,
  analytics: loadAnalytics,
};

function goToView(view) {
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

async function loadDashboard() {
  $('dashboard-routes-table').innerHTML = '<div class="table-loading">Loading...</div>';
  $('dashboard-action-list').innerHTML = '<div class="table-loading">Loading...</div>';
  try {
    const { routes, trips, stops, stopTimes, reportSignals } = await getCoreData();
    const health = computeHealth(routes, trips, stopTimes);
    const openReports = reportSignals.filter((r) => r.status !== 'resolved');
    const positive = reportSignals.filter((r) => r.sentiment === 'positive').length;
    const negative = reportSignals.filter((r) => r.sentiment === 'negative').length;
    const sentimentTotal = positive + negative;
    const positivePct = sentimentTotal ? Math.round((positive / sentimentTotal) * 100) : 0;

    $('stat-routes').textContent = fmtNum(routes.length);
    $('stat-routes-sub').textContent = fmtNum(health.missingFares) + ' missing fares, ' + fmtNum(health.routesNoTrips) + ' no trips';
    $('stat-reports').textContent = fmtNum(reportSignals.length);
    $('stat-reports-sub').textContent = fmtNum(openReports.length) + ' unresolved';
    $('stat-feedback').textContent = positivePct + '%';
    $('stat-feedback-sub').textContent = fmtNum(negative) + ' negative signals';
    $('stat-users').textContent = fmtNum(await safeCount('users_view'));
    $('stat-users-sub').textContent = 'registered accounts';
    $('nav-report-count').textContent = fmtNum(openReports.length);

    const actions = [
      {
        level: health.missingFares ? 'red' : 'green',
        title: health.missingFares + ' Routes Missing Fares',
        text: health.missingFares ? 'Fare fields are incomplete and fare estimates can be wrong.' : 'All listed routes have fare fields.',
      },
      {
        level: openReports.length ? 'orange' : 'green',
        title: openReports.length + ' Unresolved Reports',
        text: openReports.length ? 'Review reports and mark them reviewing or resolved.' : 'No open user reports right now.',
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

    renderDoughnut('dashHealth', 'dash-chart-health',
      ['Healthy', 'Missing fares', 'No trips'],
      [health.healthyRoutes, health.missingFares, health.routesNoTrips],
      ['#1f7a4d', '#c56a09', '#bf2b2b']);

    const reportCounts = countBy(reportSignals.filter((r) => r.source === 'report'), (r) => r.category);
    const reportChart = chartDataFromCounts(reportCounts);
    renderDoughnut('dashReports', 'dash-chart-reports',
      reportChart.labels,
      reportChart.data,
      reportChart.empty ? ['#dbe1ea'] : ['#1565c0', '#bf2b2b', '#c56a09', '#7251b5', '#1f7a4d', '#687386']);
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
    const fareReady = r.base_fare != null && r.fare_per_km != null && r.min_km != null;
    return `<tr>
      <td><strong class="mono">${esc(r.route_id)}</strong></td>
      <td>${esc(r.route_long_name || r.route_short_name || 'Unnamed')}</td>
      <td>${routeTypeBadge(r.route_type)}</td>
      <td>${fmtNum(tripCount[r.route_id] || 0)}</td>
      <td>${fareReady ? '<span class="badge badge-green">Fare OK</span>' : '<span class="badge badge-red">Fare Missing</span>'}</td>
      <td>${hasStops ? '<span class="badge badge-green">Stops OK</span>' : '<span class="badge badge-red">No Stops</span>'}</td>
    </tr>`;
  }).join('');
  $('dashboard-routes-table').innerHTML = `<table>
    <thead><tr><th>Route ID</th><th>Name</th><th>Type</th><th>Trips</th><th>Fare</th><th>Stops</th></tr></thead>
    <tbody>${rows || tableEmpty(6, 'No routes yet')}</tbody>
  </table>`;
}

let allRSRoutes = [];
let pendingRouteSearch = '';

async function loadRouteSelection() {
  $('rs-table').innerHTML = '<div class="table-loading">Loading...</div>';
  try {
    allRSRoutes = await selectAll('routes', '*', (q) => q.order('route_id'));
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
  const body = rows.map((r) => `<tr>
    <td><strong class="mono">${esc(r.route_id)}</strong></td>
    <td>${esc(r.route_short_name || 'N/A')}</td>
    <td>${esc(r.route_long_name || 'N/A')}</td>
    <td>${routeTypeBadge(r.route_type)}</td>
    <td>${esc(r.agency_id || 'N/A')}</td>
    <td>${r.route_color ? '<span style="display:inline-block;width:14px;height:14px;border-radius:3px;background:#' + esc(r.route_color) + ';vertical-align:middle;margin-right:5px"></span>#' + esc(r.route_color) : 'N/A'}</td>
    <td class="nowrap">
      <button class="action-btn" onclick="openEditRouteModal(${jsArg(r.route_id)})">Edit</button>
      <button class="action-btn danger" onclick="deleteRoute(${jsArg(r.route_id)})">Delete</button>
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

$('re-modal-cancel').addEventListener('click', () => $('route-edit-modal').classList.remove('open'));
$('route-edit-modal').addEventListener('click', (e) => { if (e.target === e.currentTarget) e.target.classList.remove('open'); });

function openEditRouteModal(id) {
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
  $('route-edit-modal').classList.add('open');
}
window.openEditRouteModal = openEditRouteModal;

$('re-modal-save').addEventListener('click', async () => {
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
  clearCoreCache();
  loadRouteSelection();
});

async function deleteRoute(id) {
  if (!confirm(`Delete route "${id}" and its trips, stop_times, and shapes?`)) return;
  try {
    const { data: trips, error: tripsError } = await sb.from('trips').select('trip_id,shape_id').eq('route_id', id);
    if (tripsError) throw tripsError;
    if (trips?.length) {
      const shapeIds = [...new Set(trips.map((t) => t.shape_id).filter(Boolean))];
      for (const t of trips) {
        const { error } = await sb.from('stop_times').delete().eq('trip_id', t.trip_id);
        if (error) throw error;
      }
      const { error: deleteTripsError } = await sb.from('trips').delete().eq('route_id', id);
      if (deleteTripsError) throw deleteTripsError;
      for (const sid of shapeIds) {
        const { error } = await sb.from('shapes').delete().eq('shape_id', sid);
        if (error) throw error;
      }
    }
    const { error } = await sb.from('routes').delete().eq('route_id', id);
    if (error) throw error;
    clearCoreCache();
    loadRouteSelection();
    loadDashboard();
  } catch (e) {
    alert('Error: ' + e.message);
  }
}
window.deleteRoute = deleteRoute;

let allReportSignals = [];

function loadReportStatusOverrides() {
  try { return JSON.parse(localStorage.getItem(REPORT_STATUS_KEY) || '{}'); } catch { return {}; }
}

function saveReportStatusOverride(key, status) {
  const data = loadReportStatusOverrides();
  data[key] = status;
  localStorage.setItem(REPORT_STATUS_KEY, JSON.stringify(data));
}

function loadReportNotes(key) {
  try { return JSON.parse(localStorage.getItem(REPORT_NOTES_KEY) || '{}')[key] || ''; } catch { return ''; }
}

function saveReportNotes(key, notes) {
  try {
    const data = JSON.parse(localStorage.getItem(REPORT_NOTES_KEY) || '{}');
    if (notes.trim()) data[key] = notes.trim(); else delete data[key];
    localStorage.setItem(REPORT_NOTES_KEY, JSON.stringify(data));
  } catch {}
}

async function loadReportSignals(silent = false) {
  const statusOverrides = loadReportStatusOverrides();
  const [reports, commuteFeedback, legFeedback] = await Promise.all([
    optionalSelectAll('reports', '*', (q) => q.order('created_at', { ascending: false })),
    optionalSelectAll('commute_feedback', '*', (q) => q.order('created_at', { ascending: false })),
    optionalSelectAll('leg_feedback', '*', (q) => q.order('created_at', { ascending: false })),
  ]);

  const reportRows = reports.map((r, idx) => {
    const id = r.id ?? `${r.created_at || 'report'}-${idx}`;
    const key = 'report:' + id;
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
      status: statusOverrides[key] || r.status || 'open',
      sentiment: /safety|bug|wrong|missing|fare/i.test(r.category || '') ? 'negative' : 'neutral',
      raw: r,
    };
  });

  const commuteRows = commuteFeedback.map((r, idx) => {
    const id = r.id ?? `${r.created_at || 'commute'}-${idx}`;
    const key = 'commute:' + id;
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
      status: statusOverrides[key] || 'open',
      sentiment: positive ? 'positive' : 'negative',
      raw: r,
    };
  });

  const legRows = legFeedback.map((r, idx) => {
    const id = r.id ?? `${r.created_at || 'leg'}-${idx}`;
    const key = 'leg:' + id;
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
      status: statusOverrides[key] || 'open',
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
  const item = allReportSignals.find((r) => r.key === key);
  if (!item) return;
  if (item.source === 'report' && item.raw?.id != null) {
    try {
      await sb.from('reports').update({ status }).eq('id', item.raw.id);
    } catch (e) {
      console.warn('reports.status update unavailable, using local status:', e.message);
    }
  }
  saveReportStatusOverride(key, status);
  item.status = status;
  applyReportsFilter();
  clearCoreCache();
}
window.setReportStatus = setReportStatus;

function openRouteFromReport(routeText) {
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
  $('rm-find-route').style.display = r.route ? '' : 'none';
  $('rm-save-notes').textContent = 'Save Notes';
  const s = r.status;
  $('rm-btn-open').style.display = s === 'open' ? 'none' : '';
  $('rm-btn-reviewing').style.display = s === 'reviewing' ? 'none' : '';
  $('rm-btn-resolve').style.display = s === 'resolved' ? 'none' : '';
  $('report-modal').classList.add('open');
}
window.openReportDetail = openReportDetail;

$('report-modal-close').addEventListener('click', () => $('report-modal').classList.remove('open'));
$('report-modal').addEventListener('click', (e) => { if (e.target === e.currentTarget) e.target.classList.remove('open'); });

$('rm-save-notes').addEventListener('click', () => {
  if (!currentReportKey) return;
  saveReportNotes(currentReportKey, $('rm-notes').value);
  $('rm-save-notes').textContent = 'Saved ✓';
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
  $('rm-btn-open').style.display = status === 'open' ? 'none' : '';
  $('rm-btn-reviewing').style.display = status === 'reviewing' ? 'none' : '';
  $('rm-btn-resolve').style.display = status === 'resolved' ? 'none' : '';
}

$('rm-btn-open').addEventListener('click', () => rmSetStatus('open'));
$('rm-btn-reviewing').addEventListener('click', () => rmSetStatus('reviewing'));
$('rm-btn-resolve').addEventListener('click', () => rmSetStatus('resolved'));

let allUsers = [];
let userLoadMode = 'view';

async function loadUsers() {
  $('users-table').innerHTML = '<div class="table-loading">Loading...</div>';
  $('users-warning').classList.remove('show');
  try {
    // Try Edge Function first (returns full auth data)
    try {
      const { data, error } = await sb.functions.invoke('admin-users', {
        body: { action: 'list' },
      });
      if (error) throw new Error(error.message);
      allUsers = Array.isArray(data) ? data : [];
      userLoadMode = 'rpc';
    } catch (_edgeFnErr) {
      // Fall back to read-only view
      allUsers = await selectAll('users_view', '*', (q) => q.order('created_at', { ascending: false }));
      userLoadMode = 'view';
      $('users-warning').textContent = 'Showing read-only view. Deploy the admin-users Edge Function to enable create, edit, and delete.';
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
  const canMutate = userLoadMode === 'rpc';
  const body = rows.map(normalizeUser).map((u) => `<tr>
    <td class="mono">${esc(u.id || 'N/A')}</td>
    <td><strong>${esc(u.email || 'N/A')}</strong></td>
    <td>${esc(u.name || 'N/A')}</td>
    <td><span class="badge badge-${u.role === 'admin' ? 'blue' : u.role === 'operator' ? 'purple' : 'gray'}">${esc(u.role)}</span></td>
    <td>${u.confirmed ? '<span class="badge badge-green">Verified</span>' : '<span class="badge badge-orange">Unverified</span>'}</td>
    <td class="nowrap">${fmtDate(u.created_at)}</td>
    <td class="nowrap">${fmtDate(u.last_sign_in_at)}</td>
    <td class="nowrap">${canMutate ? `
      <button class="action-btn" onclick="openUserModal(${jsArg(u.id)})">Edit</button>
      <button class="action-btn danger" onclick="deleteUser(${jsArg(u.id)})">Delete</button>` : '—'}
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
$('user-modal-cancel').addEventListener('click', () => $('user-modal').classList.remove('open'));
$('user-modal').addEventListener('click', (e) => { if (e.target === e.currentTarget) e.target.classList.remove('open'); });

function openUserModal(id = '') {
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
  $('user-modal').classList.add('open');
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
    return data;
  }
  throw new Error(`Admin action "${name}" failed: no RPC or Edge Function responded.`);
}

$('user-modal-save').addEventListener('click', async () => {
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
    $('user-modal').classList.remove('open');
    await loadUsers();
  } catch (e) {
    showNotice('user-modal-error', e.message);
  }
});

async function deleteUser(id) {
  if (!confirm('Permanently delete this user account?')) return;
  try {
    await runAdminMutation('admin_delete_user', { user_id: id });
    await loadUsers();
  } catch (e) {
    alert('Delete failed: ' + e.message);
  }
}
window.deleteUser = deleteUser;

let allNotifications = [];

async function loadNotifications() {
  $('notif-table').innerHTML = '<div class="table-loading">Loading...</div>';
  try {
    allNotifications = await optionalSelectAll('notifications', '*', (q) => q.order('sent_at', { ascending: false }));
    renderNotifications(allNotifications);
    const tokenCount = await safeCount('user_push_tokens');
    const hint = $('notif-token-count');
    if (hint) hint.textContent = tokenCount
      ? `${fmtNum(tokenCount)} device token(s) registered.`
      : 'No device tokens registered yet. Users must open the app to register.';
    const setupHint = $('notif-setup-hint');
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
  $('fares-table').innerHTML = '<div class="table-loading">Loading...</div>';
  try {
    allFares = await selectAll('routes', 'route_id,route_short_name,route_long_name,route_type,base_fare,fare_per_km,min_km', (q) => q.order('route_id'));
    renderFares(allFares);
  } catch (e) {
    $('fares-table').innerHTML = '<div class="table-loading" style="color:var(--red)">' + esc(e.message) + '</div>';
  }
  loadDiscounts();
}

function calcFare(base, perKm, minKm, dist) {
  if (base == null || base === '') return null;
  const b = parseFloat(base) || 0;
  const p = parseFloat(perKm) || 0;
  const m = parseFloat(minKm) || 0;
  const d = parseFloat(dist) || 0;
  return d <= m ? b : b + (d - m) * p;
}

function renderFares(rows) {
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
      <td><button class="action-btn" onclick="openFareModal(${jsArg(r.route_id)})">Edit</button></td>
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
  const rows = $$('#fares-table tbody tr[data-route-id]');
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
  }
  faresBulkMode = false;
  $('bulk-edit-fares-btn').style.display = '';
  $('bulk-save-fares-btn').style.display = 'none';
  $('bulk-cancel-fares-btn').style.display = 'none';
  clearCoreCache();
  await loadFares();
});

$('fare-modal-cancel').addEventListener('click', () => $('fare-modal').classList.remove('open'));
$('fare-modal').addEventListener('click', (e) => { if (e.target === e.currentTarget) e.target.classList.remove('open'); });

function openFareModal(routeId) {
  const r = allFares.find((x) => x.route_id === routeId);
  if (!r) return;
  $('fare-modal-pk').value = r.route_id;
  $('fare-modal-route-name').textContent = r.route_id + ' - ' + (r.route_long_name || 'Unnamed');
  $('m-fare-base').value = r.base_fare ?? '';
  $('m-fare-perkm').value = r.fare_per_km ?? '';
  $('m-fare-minkm').value = r.min_km ?? '';
  updateFarePreview();
  $('fare-modal').classList.add('open');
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
  clearCoreCache();
  loadFares();
});

function loadDiscounts() {
  $('disc-student').value = localStorage.getItem('disc_student') ?? '20';
  $('disc-senior').value = localStorage.getItem('disc_senior') ?? '20';
  $('disc-pwd').value = localStorage.getItem('disc_pwd') ?? '20';
}

function saveDiscount(type) {
  const val = $('disc-' + type).value;
  localStorage.setItem('disc_' + type, val);
  alert(type.charAt(0).toUpperCase() + type.slice(1) + ' discount saved as ' + val + '%.');
}
window.saveDiscount = saveDiscount;

async function loadAnalytics() {
  try {
    const {
      routes,
      trips,
      stops,
      stopTimes,
      shapeCount,
      savedCount,
      reportSignals,
      commuteAnalytics,
    } = await getCoreData();
    const health = computeHealth(routes, trips, stopTimes);
    $('kpi-trips').textContent = fmtNum(trips.length);
    $('kpi-stops').textContent = fmtNum(stops.length);
    $('kpi-shapes').textContent = fmtNum(shapeCount);
    $('kpi-saved').textContent = fmtNum(savedCount);
    $('kpi-trips-sub').textContent = fmtNum(new Set(trips.map((t) => t.route_id)).size) + ' routes with trips';
    $('kpi-stops-sub').textContent = fmtNum(new Set(stopTimes.map((s) => s.stop_id)).size) + ' used by stop_times';

    const typeCounts = chartDataFromCounts(countBy(routes, (r) => routeTypeName(r.route_type)));
    renderDoughnut('routesType', 'chart-routes-type', typeCounts.labels, typeCounts.data, typeCounts.empty ? ['#dbe1ea'] : ['#1565c0', '#7251b5', '#c56a09', '#1f7a4d']);

    const positive = reportSignals.filter((r) => r.sentiment === 'positive').length;
    const negative = reportSignals.filter((r) => r.sentiment === 'negative').length;
    renderDoughnut('feedback', 'chart-feedback', ['Positive', 'Negative'], [positive, negative], ['#1f7a4d', '#bf2b2b']);

    const dir = { Outbound: 0, Inbound: 0, Unknown: 0 };
    trips.forEach((t) => {
      if (t.direction_id == 1) dir.Inbound += 1;
      else if (t.direction_id == 0) dir.Outbound += 1;
      else dir.Unknown += 1;
    });
    renderBar('tripDir', 'chart-trips-direction', Object.keys(dir), Object.values(dir), ['#1565c0', '#c56a09', '#687386']);

    renderBar('quality', 'chart-quality',
      ['Missing fares', 'Routes no trips', 'Trips no stops'],
      [health.missingFares, health.routesNoTrips, health.tripsNoStops],
      ['#c56a09', '#7251b5', '#bf2b2b']);

    renderTopReportedRoutes(reportSignals);
    renderTravelTimeAnalytics(commuteAnalytics);
  } catch (e) {
    console.error('Analytics error:', e);
  }
}

function renderTopReportedRoutes(reportSignals) {
  const counts = {};
  reportSignals.filter((r) => r.route && r.sentiment !== 'positive').forEach((r) => {
    counts[r.route] = (counts[r.route] || 0) + 1;
  });
  const rows = Object.entries(counts)
    .sort((a, b) => b[1] - a[1])
    .slice(0, 12)
    .map(([route, count]) => `<tr><td class="mono">${esc(route)}</td><td>${fmtNum(count)}</td><td><button class="action-btn" onclick="openRouteFromReport(${jsArg(route)})">Find Route</button></td></tr>`)
    .join('');
  $('analytics-routes-table').innerHTML = `<table><thead><tr><th>Route</th><th>Signals</th><th>Action</th></tr></thead><tbody>${rows || tableEmpty(3, 'No route-specific negative signals yet')}</tbody></table>`;
}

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
  const text = await file.text();
  try {
    const data = JSON.parse(text);
    const tables = ['routes', 'stops', 'shapes', 'trips', 'stop_times'];
    let preview = '<div class="panel padded"><h2 style="font-size:15px;margin-bottom:12px">File Preview: ' + esc(file.name) + '</h2>';
    tables.forEach((t) => {
      if (data[t]?.length) preview += `<div style="margin-bottom:8px"><span class="badge badge-blue">${t}</span> ${fmtNum(data[t].length)} rows</div>`;
    });
    preview += '<div style="margin-top:16px"><button class="btn btn-primary" onclick="pushBulkData()">Push to Supabase</button></div></div>';
    $('bulk-preview').innerHTML = preview;
    window._bulkData = data;
  } catch (e) {
    $('bulk-preview').innerHTML = '<div class="sql-error">Invalid JSON: ' + esc(e.message) + '</div>';
  }
}

async function pushBulkData() {
  const data = window._bulkData;
  if (!data) return;
  $('bulk-result').innerHTML = '<div class="table-loading">Pushing data...</div>';
  try {
    const tables = ['routes', 'stops', 'shapes', 'trips', 'stop_times'];
    for (const table of tables) {
      if (!data[table]?.length) continue;
      for (let i = 0; i < data[table].length; i += 500) {
        const chunk = data[table].slice(i, i + 500);
        const options = table === 'routes' ? { onConflict: 'route_id' } : undefined;
        const { error } = options ? await sb.from(table).upsert(chunk, options) : await sb.from(table).upsert(chunk);
        if (error) throw new Error(table + ': ' + error.message);
      }
    }
    clearCoreCache();
    $('bulk-result').innerHTML = '<div class="sql-success">All data pushed successfully.</div>';
  } catch (e) {
    $('bulk-result').innerHTML = '<div class="sql-error">Error: ' + esc(e.message) + '</div>';
  }
}
window.pushBulkData = pushBulkData;

$('bulk-fetch-public').addEventListener('click', async () => {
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
    const count = Array.isArray(data) ? data.length : Object.keys(data).length;
    $('bulk-public-preview').innerHTML = `<div class="sql-success">Fetched ${fmtNum(count)} item(s). <button class="btn btn-primary" onclick="pushPublicData()" style="margin-left:8px">Push to Supabase</button></div>`;
  } catch (e) {
    $('bulk-public-preview').innerHTML = '<div class="sql-error">' + esc(e.message) + '</div>';
  }
});

async function pushPublicData() {
  const data = window._publicData;
  if (!data) return;
  if (Array.isArray(data)) {
    const { error } = await sb.from('routes').upsert(data, { onConflict: 'route_id' });
    $('bulk-public-preview').innerHTML = error
      ? '<div class="sql-error">' + esc(error.message) + '</div>'
      : '<div class="sql-success">Pushed ' + fmtNum(data.length) + ' rows to routes.</div>';
  } else {
    window._bulkData = data;
    await pushBulkData();
  }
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
let rbGeoTimer = null;

function initRouteBuilder() {
  if (rbInitialized) {
    setTimeout(() => rbMap?.resize(), 100);
    return;
  }
  rbInitialized = true;
  if (!window.mapboxgl) {
    $('rb-map').innerHTML = '<div class="table-loading">Mapbox script did not load.</div>';
    return;
  }
  mapboxgl.accessToken = MAPBOX_TOKEN;
  rbMap = new mapboxgl.Map({
    container: 'rb-map',
    style: 'mapbox://styles/mapbox/light-v11',
    center: [121.03, 14.7],
    zoom: 13,
  });

  rbMap.on('load', () => {
    rbMap.addSource('route-line', { type: 'geojson', data: { type: 'Feature', geometry: { type: 'LineString', coordinates: [] } } });
    rbMap.addLayer({ id: 'route-line-layer', type: 'line', source: 'route-line', paint: { 'line-color': '#1565c0', 'line-width': 4, 'line-opacity': .85 } });
  });

  rbMap.on('click', (e) => {
    // Handle pin placement mode first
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

  setTimeout(() => rbMap.resize(), 100);
}

function setupGeoSearch(inputId, resultsId, setter) {
  const input = $(inputId);
  const results = $(resultsId);
  input.addEventListener('input', () => {
    clearTimeout(rbGeoTimer);
    const q = input.value.trim();
    if (q.length < 3) {
      results.style.display = 'none';
      return;
    }
    rbGeoTimer = setTimeout(async () => {
      try {
        const res = await fetch(`https://api.mapbox.com/geocoding/v5/mapbox.places/${encodeURIComponent(q)}.json?country=ph&proximity=121.03,14.7&access_token=${MAPBOX_TOKEN}`);
        const data = await res.json();
        const features = data.features || [];
        if (!features.length) {
          results.style.display = 'none';
          return;
        }
        results.innerHTML = features.map((f) => `<div class="rb-search-item" data-lat="${f.center[1]}" data-lon="${f.center[0]}">${esc(f.place_name)}</div>`).join('');
        results.style.display = 'block';
        results.querySelectorAll('.rb-search-item').forEach((item) => {
          item.addEventListener('click', () => {
            const lat = parseFloat(item.dataset.lat);
            const lon = parseFloat(item.dataset.lon);
            input.value = item.textContent;
            results.style.display = 'none';
            setter(lat, lon, item.textContent);
          });
        });
      } catch (e) {
        results.style.display = 'none';
      }
    }, 350);
  });
}

function setRBOrigin(lat, lon, label) {
  rbOrigin = [lat, lon];
  if (rbOriginMarker) rbOriginMarker.remove();
  rbOriginMarker = new mapboxgl.Marker({ color: '#1f7a4d' }).setLngLat([lon, lat]).addTo(rbMap);
  rbMap.flyTo({ center: [lon, lat], zoom: 14 });
  if (label) $('rb-origin-input').value = label;
  if (rbDest) rebuildRoute();
}

function setRBDest(lat, lon, label) {
  rbDest = [lat, lon];
  if (rbDestMarker) rbDestMarker.remove();
  rbDestMarker = new mapboxgl.Marker({ color: '#bf2b2b' }).setLngLat([lon, lat]).addTo(rbMap);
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
    const coords = [rbOrigin, ...rbWaypoints, rbDest];
    const coordStr = coords.map((c) => `${c[1]},${c[0]}`).join(';');
    const res = await fetch(`https://api.mapbox.com/directions/v5/mapbox/driving/${coordStr}?geometries=geojson&overview=full&access_token=${MAPBOX_TOKEN}`);
    const data = await res.json();
    const geo = data.routes?.[0]?.geometry;
    if (!geo) {
      alert('No route found.');
      return;
    }
    rbRouteCoords = geo.coordinates.map((c) => [c[1], c[0]]);
    rbMap.getSource('route-line').setData({ type: 'Feature', geometry: geo });
    rbWaypointMarkers.forEach((m) => m.remove());
    rbWaypointMarkers = rbWaypoints.map((w) => new mapboxgl.Marker({ color: '#c56a09', scale: .7 }).setLngLat([w[1], w[0]]).addTo(rbMap));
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
    el.style.cssText = 'width:26px;height:26px;border-radius:50%;background:#1565c0;color:#fff;font-size:12px;font-weight:800;display:flex;align-items:center;justify-content:center;border:2px solid #fff;box-shadow:0 2px 8px rgba(0,0,0,.25)';
    el.textContent = i + 1;
    return new mapboxgl.Marker({ element: el }).setLngLat([s.lon, s.lat]).addTo(rbMap);
  });
}

function renderRBStops() {
  $('rb-stop-count').textContent = rbStops.length;
  $('rb-stops-list').innerHTML = rbStops.map((s, i) => `<div class="rb-stop-item">
    <span class="num">${i + 1}</span>
    <input value="${esc(s.id)}" onchange="rbUpdateStop(${i}, 'id', this.value)" />
    <input value="${esc(s.name)}" onchange="rbUpdateStop(${i}, 'name', this.value)" />
    <button class="del-btn" onclick="rbRemoveStop(${i})">x</button>
  </div>`).join('');
  $('rb-next2').disabled = rbStops.length === 0 || rbRouteCoords.length === 0;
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
  if (rbMap?.getSource('route-line')) rbMap.getSource('route-line').setData({ type: 'Feature', geometry: { type: 'LineString', coordinates: [] } });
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
  if (step === 2) setTimeout(() => rbMap?.resize(), 100);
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

  $('rb-summary').innerHTML = `
    <div class="summary-grid">
      <div class="summary-tile"><span>Forward ID</span><strong>${esc(routeId)}</strong></div>
      <div class="summary-tile"><span>Type</span><strong>${esc(typeLabel)}</strong></div>
      <div class="summary-tile"><span>Stops</span><strong>${fmtNum(rbStops.length)}</strong></div>
      <div class="summary-tile"><span>Shape Points</span><strong>${fmtNum(rbRouteCoords.length)}</strong></div>
      ${returnEnabled ? `<div class="summary-tile"><span>Return ID</span><strong>${esc(returnRouteId)}</strong></div>
      <div class="summary-tile"><span>Return Name</span><strong>${esc(returnLongname)}</strong></div>` : ''}
    </div>
    <div class="notice success">Tables to be modified: routes, stops, shapes, trips, stop_times. ${returnEnabled ? 'The return route will reuse the same stops in reverse order.' : 'Only one direction will be created.'}</div>
    <div class="table-wrap" style="margin-top:14px">
      <table>
        <thead><tr><th>Seq</th><th>Stop ID</th><th>Name</th><th>Lat</th><th>Lon</th></tr></thead>
        <tbody>${rbStops.map((s, i) => `<tr><td>${i + 1}</td><td class="mono">${esc(s.id)}</td><td>${esc(s.name)}</td><td>${s.lat.toFixed(5)}</td><td>${s.lon.toFixed(5)}</td></tr>`).join('')}</tbody>
      </table>
    </div>`;

  window._rbPushData = { routeId, longname, agency, routeType, returnEnabled, returnRouteId, returnLongname, shapeId, returnShapeId };
}

$('rb-push').addEventListener('click', async () => {
  const d = window._rbPushData;
  if (!d) return;
  $('rb-push-result').innerHTML = '<div class="table-loading">Pushing to Supabase...</div>';
  try {
    if (!rbStops.length || !rbRouteCoords.length) throw new Error('Stops and route geometry are required.');
    const forwardSuffix = normalizeIdPart($('rb-suffix').value);
    await insertBuiltRoute({
      routeId: d.routeId,
      shortName: forwardSuffix,
      longName: d.longname,
      agency: d.agency,
      routeType: d.routeType,
      shapeId: d.shapeId,
      directionId: 0,
      coords: rbRouteCoords,
      stops: rbStops,
      tripSuffix: 'FWD',
    });
    if (d.returnEnabled) {
      await insertBuiltRoute({
        routeId: d.returnRouteId,
        shortName: normalizeIdPart(d.returnLongname),
        longName: d.returnLongname,
        agency: d.agency,
        routeType: d.routeType,
        shapeId: d.returnShapeId,
        directionId: 1,
        coords: [...rbRouteCoords].reverse(),
        stops: [...rbStops].reverse(),
        tripSuffix: 'RET',
      });
    }
    clearCoreCache();
    $('rb-push-result').innerHTML = `<div class="sql-success">Route <strong>${esc(d.routeId)}</strong>${d.returnEnabled ? ' and return route <strong>' + esc(d.returnRouteId) + '</strong>' : ''} pushed successfully.<br><button class="btn btn-primary" style="margin-top:12px" onclick="resetRouteBuilder()">Build Another Route</button></div>`;
  } catch (e) {
    $('rb-push-result').innerHTML = '<div class="sql-error">' + esc(e.message) + '</div>';
  }
});

async function insertBuiltRoute({ routeId, shortName, longName, agency, routeType, shapeId, directionId, coords, stops, tripSuffix }) {
  const { error: routeError } = await sb.from('routes').insert({
    route_id: routeId,
    route_short_name: shortName,
    route_long_name: longName,
    route_type: routeType,
    agency_id: agency,
  });
  if (routeError) throw new Error('routes (' + routeId + '): ' + routeError.message);

  for (const stop of stops) {
    const { data: existing, error: lookupError } = await sb.from('stops').select('stop_id').eq('stop_id', stop.id).limit(1);
    if (lookupError) throw new Error('stops lookup: ' + lookupError.message);
    if (!existing?.length) {
      const { error } = await sb.from('stops').insert({ stop_id: stop.id, stop_name: stop.name, stop_lat: stop.lat, stop_lon: stop.lon, location_type: 0 });
      if (error) throw new Error('stops (' + stop.id + '): ' + error.message);
    }
  }

  const shapeRows = coords.map((c, i) => ({ shape_id: shapeId, shape_pt_sequence: i + 1, shape_pt_lat: c[0], shape_pt_lon: c[1] }));
  for (let i = 0; i < shapeRows.length; i += 500) {
    const { error } = await sb.from('shapes').insert(shapeRows.slice(i, i + 500));
    if (error) throw new Error('shapes (' + routeId + '): ' + error.message);
  }

  const tripId = routeId + '_' + tripSuffix;
  const { error: tripError } = await sb.from('trips').insert({
    trip_id: tripId,
    route_id: routeId,
    service_id: 'weekday',
    direction_id: directionId,
    shape_id: shapeId,
    trip_headsign: longName,
  });
  if (tripError) throw new Error('trips (' + routeId + '): ' + tripError.message);

  const stopTimeRows = stops.map((s, i) => ({ trip_id: tripId, stop_id: s.id, stop_sequence: i + 1, pickup_type: 0, drop_off_type: 0 }));
  const { error: stopTimesError } = await sb.from('stop_times').insert(stopTimeRows);
  if (stopTimesError) throw new Error('stop_times (' + routeId + '): ' + stopTimesError.message);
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
  if (rbMap?.getSource('route-line')) rbMap.getSource('route-line').setData({ type: 'Feature', geometry: { type: 'LineString', coordinates: [] } });
  ['rb-type', 'rb-suffix', 'rb-longname', 'rb-agency', 'rb-id-preview', 'rb-return-id', 'rb-return-longname', 'rb-origin-input', 'rb-dest-input'].forEach((id) => { $(id).value = ''; delete $(id).dataset.touched; });
  $('rb-return-enabled').checked = true;
  $('rb-push-result').innerHTML = '';
  renderRBStops();
  validateRBStep1();
  goToRBStep(1);
}
window.resetRouteBuilder = resetRouteBuilder;

checkSession();
