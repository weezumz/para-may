const SUPABASE_URL = "https://luezvymnwssxofecdfrm.supabase.co";
const SUPABASE_ANON_KEY = "sb_publishable_zB56e07yslC0VK1MiS9Z0g_BHHkjEbM";
const POLL_MS = 2000;
const MANILA = [14.5995, 120.9842];

const qs = new URLSearchParams(window.location.search);
const shareToken = qs.get("token") || "";

const el = {
  statusPill:     document.querySelector("[data-status-pill]"),
  statusText:     document.querySelector("[data-status-text]"),
  avatar:         document.querySelector("[data-avatar]"),
  label:          document.querySelector("[data-label]"),
  subtitle:       document.querySelector("[data-subtitle]"),
  mode:           document.querySelector("[data-mode]"),
  eta:            document.querySelector("[data-eta]"),
  destination:    document.querySelector("[data-destination]"),
  updated:        document.querySelector("[data-updated]"),
  overlay:        document.querySelector("[data-map-overlay]"),
  overlayTitle:   document.querySelector("[data-overlay-title]"),
  overlayMessage: document.querySelector("[data-overlay-message]"),
  overlayClose:   document.querySelector("[data-overlay-close]"),
  stoppedBanner:  document.querySelector("[data-stopped-banner]"),
  stoppedText:    document.querySelector("[data-stopped-text]"),
  stoppedDismiss: document.querySelector("[data-stopped-dismiss]"),
  currentLocationLabel: document.querySelector("[data-current-location-label]"),
  currentLocation: document.querySelector("[data-current-location]"),
  locationHelper: document.querySelector("[data-location-helper]"),
  recenter:       document.querySelector("[data-recenter]"),
  copy:           document.querySelector("[data-copy]"),
};

let map, commuterMarker, destinationMarker, routeLine;
let lastPosition = null;
let autoFollow = true;
let firstFix = true;
let pollTimer = null;
let stoppedBannerDismissed = false;
let lastGeocodedPos = null;
let lastLocationName = null;

// ── Map ──────────────────────────────────────────────────────────────────────

function isMobile() {
  return window.innerWidth <= 700;
}

// Returns Leaflet fitBounds padding options that keep markers in the visible
// map area (i.e. not hidden behind the card overlay).
function getMapPadding() {
  if (isMobile()) {
    const bottomPad = Math.round(window.innerHeight * 0.58) + 16;
    return { paddingTopLeft: [16, 16], paddingBottomRight: [16, bottomPad] };
  }
  // Desktop: card is 320px + 20px left margin; add breathing room.
  return { paddingTopLeft: [380, 40], paddingBottomRight: [40, 40] };
}

function initMap() {
  map = L.map("map", { zoomControl: false, attributionControl: true })
    .setView(MANILA, 13);

  // On mobile the zoom control lives above the bottom sheet (CSS handles offset).
  L.control.zoom({ position: "bottomright" }).addTo(map);

  L.tileLayer(
    "https://{s}.basemaps.cartocdn.com/rastertiles/voyager/{z}/{x}/{y}{r}.png",
    {
      maxZoom: 19,
      keepBuffer: 4,
      attribution:
        '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> &copy; <a href="https://carto.com/attributions">CARTO</a>',
    }
  ).addTo(map);

  map.on("dragstart zoomstart", () => { autoFollow = false; });

  // Reflow on orientation change / address-bar resize.
  if (window.ResizeObserver) {
    new ResizeObserver(() => map.invalidateSize()).observe(document.getElementById("map"));
  }
  window.addEventListener("resize", () => map.invalidateSize());
}

// ── UI helpers ────────────────────────────────────────────────────────────────

function setStatus(kind, text) {
  el.statusPill.className = `status-pill is-${kind}`;
  el.statusText.textContent = text;
}

function setOverlay(title, message, visible = true) {
  el.overlayTitle.textContent = title;
  el.overlayMessage.textContent = message;
  el.overlay.classList.toggle("is-hidden", !visible);
}

function modeLabel(mode) {
  return (
    {
      walking: "Walking",
      jeepney: "Jeepney",
      bus: "Bus",
      train: "Train",
      tricycle: "Tricycle",
      transit: "Transit",
      inactive: "Not commuting",
      arrived: "Arrived",
    }[String(mode || "inactive").toLowerCase()] ?? "Transit"
  );
}

function isRealCoordinate(lat, lng) {
  return (
    Number.isFinite(lat) &&
    Number.isFinite(lng) &&
    Math.abs(lat) <= 90 &&
    Math.abs(lng) <= 180 &&
    !(lat === 0 && lng === 0)
  );
}

function timeAgo(dateLike) {
  if (!dateLike) return "Just now";
  const date = new Date(dateLike);
  if (Number.isNaN(date.getTime())) return "Just now";
  const seconds = Math.max(0, Math.round((Date.now() - date.getTime()) / 1000));
  if (seconds < 10) return "Just now";
  if (seconds < 60) return `${seconds}s ago`;
  const minutes = Math.round(seconds / 60);
  if (minutes < 60) return `${minutes} min ago`;
  return `${Math.round(minutes / 60)} hr ago`;
}

function staleByTimestamp(dateLike) {
  if (!dateLike) return false;
  const date = new Date(dateLike);
  if (Number.isNaN(date.getTime())) return false;
  return Date.now() - date.getTime() > 30_000;
}

function expiredByTimestamp(dateLike) {
  if (!dateLike) return false;
  const date = new Date(dateLike);
  if (Number.isNaN(date.getTime())) return false;
  return Date.now() >= date.getTime();
}

// ── Reverse geocoding ─────────────────────────────────────────────────────────

async function reverseGeocode(lat, lng) {
  // Skip if position hasn't moved more than ~50 m since last lookup.
  if (lastGeocodedPos) {
    const [plat, plng] = lastGeocodedPos;
    if (Math.abs(lat - plat) < 0.0005 && Math.abs(lng - plng) < 0.0005) {
      return lastLocationName;
    }
  }
  try {
    const res = await fetch(
      `https://nominatim.openstreetmap.org/reverse?lat=${lat}&lon=${lng}&format=json&zoom=17`,
      { headers: { "Accept-Language": "en" } }
    );
    if (!res.ok) return null;
    const data = await res.json();
    const a = data.address || {};
    const primary =
      data.name ||
      a.amenity ||
      a.shop ||
      a.tourism ||
      a.leisure ||
      a.office ||
      a.building ||
      a.road ||
      a.pedestrian ||
      a.footway ||
      a.path ||
      a.square;
    const parts = [
      primary,
      a.suburb || a.neighbourhood || a.quarter || a.village || a.town || a.city_district,
      a.city || a.municipality || a.county,
    ].filter((part, index, list) => part && list.indexOf(part) === index);
    lastLocationName = parts.slice(0, 2).join(", ") || data.display_name?.split(",")[0] || null;
    lastGeocodedPos = [lat, lng];
    return lastLocationName;
  } catch {
    return null;
  }
}

function setLocationPlace(label, helper, value) {
  el.currentLocationLabel.textContent = label;
  el.currentLocation.textContent = value || "Resolving place name...";
  el.locationHelper.textContent = helper || "";
}

function renderResolvedPlace(lat, lng, label, helper, fallback = "Unknown location") {
  setLocationPlace(label, helper, lastLocationName || "Resolving place name...");
  reverseGeocode(lat, lng).then(name => {
    setLocationPlace(label, helper, name || fallback);
  });
}

// ── Data fetch ────────────────────────────────────────────────────────────────

async function fetchShare() {
  const response = await fetch(`${SUPABASE_URL}/rest/v1/rpc/get_public_location_share`, {
    method: "POST",
    headers: {
      apikey: SUPABASE_ANON_KEY,
      Authorization: `Bearer ${SUPABASE_ANON_KEY}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({ share_token: shareToken }),
  });

  if (!response.ok) throw new Error(`Supabase ${response.status}`);
  const row = await response.json();
  return row && typeof row === "object" ? row : null;
}

// ── Map update ────────────────────────────────────────────────────────────────

function updateMap(row) {
  const lat = Number(row.lat);
  const lng = Number(row.lng);
  const hasPosition = isRealCoordinate(lat, lng);
  const destLat = Number(row.destination_lat);
  const destLng = Number(row.destination_lng);
  const hasDestination = isRealCoordinate(destLat, destLng);

  el.recenter.disabled = !hasPosition;

  if (!hasPosition) { lastPosition = null; return false; }

  const position = [lat, lng];
  lastPosition = position;

  if (!commuterMarker) {
    commuterMarker = L.marker(position, {
      title: "Current shared location",
      icon: L.divIcon({
        className: "",
        html: '<span class="commuter-dot"></span>',
        iconSize: [20, 20],
        iconAnchor: [10, 10],
      }),
    }).addTo(map);
  } else {
    commuterMarker.setLatLng(position);
  }

  if (hasDestination) {
    const dest = [destLat, destLng];
    if (!destinationMarker) {
      destinationMarker = L.marker(dest, {
        title: "Destination",
        icon: L.divIcon({
          className: "",
          html: '<span class="destination-pin"></span>',
          iconSize: [20, 24],
          iconAnchor: [10, 22],
        }),
      }).addTo(map);
    } else {
      destinationMarker.setLatLng(dest);
    }

    if (!routeLine) {
      routeLine = L.polyline([position, dest], {
        color: "#1d6fd8",
        weight: 3,
        opacity: 0.55,
        dashArray: "6 9",
      }).addTo(map);
    } else {
      routeLine.setLatLngs([position, dest]);
    }

    if (firstFix) {
      map.fitBounds(L.latLngBounds([position, dest]), { animate: false, ...getMapPadding() });
    } else if (autoFollow) {
      map.panTo(position, { animate: true });
    }
  } else if (firstFix || autoFollow) {
    map.setView(position, firstFix ? 16 : map.getZoom(), { animate: !firstFix });
  }

  firstFix = false;
  return true;
}

function clearTrackingLayers() {
  if (commuterMarker) map.removeLayer(commuterMarker);
  if (destinationMarker) map.removeLayer(destinationMarker);
  if (routeLine) map.removeLayer(routeLine);
  commuterMarker = null;
  destinationMarker = null;
  routeLine = null;
  lastPosition = null;
  el.recenter.disabled = true;
}

// ── Render ────────────────────────────────────────────────────────────────────

function renderShare(row) {
  if (!row) {
    clearTrackingLayers();
    setStatus("error", "Expired");
    setOverlay(
      "Shared location link expired or broken",
      "This tracking link is no longer available. It may have expired or been removed."
    );
    el.label.textContent = "Link unavailable";
    el.avatar.textContent = "?";
    el.subtitle.textContent = "This tracking link is unavailable.";
    el.stoppedBanner.classList.add("is-hidden");
    return;
  }

  const mode = row.current_mode || "inactive";
  const updatedAt = row.updated_at || null;
  const expired = expiredByTimestamp(row.expires_at);
  const active = row.is_active !== false && !expired;
  const arrived = String(mode).toLowerCase() === "arrived";
  const hasPosition = expired ? false : updateMap(row);
  const stale = active && !arrived && staleByTimestamp(updatedAt);
  const lat = Number(row.lat), lng = Number(row.lng);
  const shareContextLabel =
    active && !arrived && !stale ? String(row.share_context_label || "").trim() : "";

  // Prefer denormalized share display data returned by the public RPC.
  const rawDisplayName = row.display_name || "";

  const isEmail = (s) => /^[^@]+@[^@]+\.[^@]+$/.test(s);
  const cleanDisplayName = !isEmail(rawDisplayName) ? rawDisplayName.trim() : "";
  const displayName = cleanDisplayName || "Para commuter";

  const avatarLetter =
    displayName.replace(/^@/, "")[0]?.toUpperCase() || "P";

  el.label.textContent = displayName;
  el.avatar.textContent = avatarLetter;
  el.mode.textContent = shareContextLabel
    ? `${modeLabel(mode)} - ${shareContextLabel}`
    : modeLabel(mode);
  el.eta.textContent = Number.isFinite(Number(row.eta_minutes))
    ? `~${Number(row.eta_minutes)} min`
    : "--";
  el.destination.textContent = row.destination_name || "No destination shared";
  el.updated.textContent = updatedAt ? timeAgo(updatedAt) : "Received now";
  el.updated.classList.remove("is-stale");
  setLocationPlace("Currently at", "Resolving exact place name...", "Locating...");

  const ONE_HOUR_MS = 60 * 60 * 1000;
  const now = Date.now();

  // Grace period: 1 hr after arrival, show "arrived and expired" before DB row is deleted at 2 hrs
  // Use arrived_at if Flutter sets it, otherwise fall back to updated_at (Flutter stops updating on arrival)
  if (arrived) {
    const arrivedTime = row.arrived_at
      ? new Date(row.arrived_at).getTime()
      : updatedAt ? new Date(updatedAt).getTime() : null;
    if (arrivedTime && now - arrivedTime > ONE_HOUR_MS) {
      clearTrackingLayers();
      if (pollTimer) { window.clearInterval(pollTimer); pollTimer = null; }
      setStatus("stopped", "Arrived");
      el.subtitle.textContent = "Commuter has arrived. This link has expired.";
      const dest = row.destination_name || "their destination";
      setOverlay(
        "This shared location track has expired",
        `${displayName} has successfully arrived at ${dest}.`
      );
      el.stoppedBanner.classList.add("is-hidden");
      return;
    }
  }

  // Grace period: 1 hr after stopping without arriving, show "ended" before DB row is deleted at 2 hrs
  // Use stopped_at if Flutter sets it, otherwise fall back to updated_at
  if (!active && !arrived) {
    const stoppedTime = row.stopped_at
      ? new Date(row.stopped_at).getTime()
      : updatedAt ? new Date(updatedAt).getTime() : null;
    if (stoppedTime && now - stoppedTime > ONE_HOUR_MS) {
      clearTrackingLayers();
      setStatus("stopped", "Ended");
      el.subtitle.textContent = "Location sharing has ended.";
      setOverlay(
        "Location sharing has ended",
        `${displayName} stopped sharing their location. This link is no longer active.`
      );
      el.stoppedBanner.classList.add("is-hidden");
      return;
    }
  }

  if (expired) {
    clearTrackingLayers();
    setStatus("stopped", "Expired");
    el.subtitle.textContent = "This tracking link has expired.";
    setOverlay(
      "Tracking link expired",
      arrived
        ? "The commuter arrived and this live share is no longer available."
        : "This share stopped receiving live updates."
    );
    el.stoppedBanner.classList.add("is-hidden");
    return;
  }

  if (!active) {
    setStatus("stopped", "Stopped");
    el.subtitle.textContent = "Sharing has stopped.";
    if (hasPosition) {
      setOverlay("", "", false);
      const ago = updatedAt ? timeAgo(updatedAt) : "recently";
      renderResolvedPlace(lat, lng, "Last seen at", `Last update ${ago}`);
      if (!stoppedBannerDismissed) {
        el.stoppedText.textContent = `${displayName} was last seen ${ago}`;
        el.stoppedBanner.classList.remove("is-hidden");
        reverseGeocode(lat, lng).then(name => {
          if (name && !stoppedBannerDismissed) {
            el.stoppedText.textContent = `${displayName} was last seen at ${name} ${ago}`;
          }
        });
      }
    } else {
      setOverlay("Sharing stopped", "The commuter ended this live location share.");
    }
    return;
  }

  if (!hasPosition) {
    setStatus("waiting", "Waiting");
    setOverlay("Waiting for GPS", "The commuter hasn't sent a usable location yet.");
    el.subtitle.textContent = "Waiting for GPS…";
    setLocationPlace("Currently at", "", "Waiting for GPS...");
    return;
  }

  if (stale) {
    setStatus("offline", "Stale");
    setOverlay("", "", false);
    el.updated.textContent = (updatedAt ? timeAgo(updatedAt) : "Just now") + " · may be outdated";
    el.updated.classList.add("is-stale");
    el.subtitle.textContent = "Last known location shown.";
    renderResolvedPlace(
      lat,
      lng,
      "Last seen at",
      updatedAt ? `Last update ${timeAgo(updatedAt)}; may be outdated` : "May be outdated"
    );
    return;
  }

  setStatus("live", arrived ? "Arrived" : "Live");
  setOverlay("", "", false);
  el.subtitle.textContent = arrived
    ? "Arrived at destination."
    : mode === "inactive"
    ? "Location sharing is active."
    : shareContextLabel
    ? shareContextLabel
    : `Currently ${modeLabel(mode).toLowerCase()}.`;

  renderResolvedPlace(
    lat,
    lng,
    arrived ? "Last seen at" : "Currently at",
    updatedAt ? `Last update ${timeAgo(updatedAt)}` : "Live location"
  );
}

// ── Polling ───────────────────────────────────────────────────────────────────

async function refresh() {
  if (!shareToken) return;
  try {
    renderShare(await fetchShare());
  } catch {
    setStatus("error", "Offline");
    el.updated.textContent = "Refresh failed";
  }
}

function startPolling() {
  refresh();
  pollTimer = window.setInterval(refresh, POLL_MS);
  document.addEventListener("visibilitychange", () => {
    if (!document.hidden) { autoFollow = true; refresh(); }
  });
}

// ── Actions ───────────────────────────────────────────────────────────────────

function bindActions() {
  el.overlayClose.addEventListener("click", () => el.overlay.classList.add("is-hidden"));
  el.stoppedDismiss.addEventListener("click", () => {
    stoppedBannerDismissed = true;
    el.stoppedBanner.classList.add("is-hidden");
  });

  el.recenter.addEventListener("click", () => {
    if (!lastPosition) return;
    autoFollow = true;
    map.setView(lastPosition, Math.max(map.getZoom(), 16), { animate: true });
  });

  el.copy.addEventListener("click", async () => {
    const span = el.copy.querySelector("span");
    const prev = span.textContent;
    try {
      await navigator.clipboard.writeText(window.location.href);
      span.textContent = "Copied!";
    } catch {
      span.textContent = "Copy failed";
    }
    window.setTimeout(() => { span.textContent = prev; }, 1400);
  });
}

// ── Boot ──────────────────────────────────────────────────────────────────────
// Defer until "load" so the browser has finished layout and Leaflet can read
// the map container's true pixel dimensions on the very first call.

window.addEventListener("load", () => {
  initMap();
  bindActions();

  if (!shareToken) {
    setStatus("error", "Missing link");
    setOverlay("Missing tracking link", "Open the full link from the Para app.");
    el.label.textContent = "No share selected";
    el.avatar.textContent = "?";
    el.subtitle.textContent = "This page needs a tracking token.";
    el.recenter.disabled = true;
  } else {
    startPolling();
  }
});

window.addEventListener("beforeunload", () => {
  if (pollTimer) window.clearInterval(pollTimer);
});
