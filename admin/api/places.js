const GOOGLE_KEY = process.env.GOOGLE_MAPS_API_KEY || process.env.GOOGLE_MAPS_KEY;
const ADMIN_ORIGIN = process.env.VERCEL_URL
  ? `https://${process.env.VERCEL_URL}`
  : (process.env.ADMIN_ORIGIN || '');

function isAllowedOrigin(req) {
  if (!ADMIN_ORIGIN) return true; // not configured — allow (dev mode)
  const referer = req.headers['referer'] || req.headers['origin'] || '';
  return referer.startsWith(ADMIN_ORIGIN);
}

function sendJson(res, status, body) {
  res.setHeader('Content-Type', 'application/json; charset=utf-8');
  res.setHeader('Cache-Control', 'no-store');
  res.status(status).send(JSON.stringify(body));
}

async function googleJson(url) {
  const response = await fetch(url);
  const data = await response.json();
  if (!response.ok) throw new Error(data.error_message || `Google HTTP ${response.status}`);
  if (data.status && !['OK', 'ZERO_RESULTS'].includes(data.status)) {
    throw new Error(data.error_message || data.status);
  }
  return data;
}

module.exports = async function handler(req, res) {
  try {
    if (!isAllowedOrigin(req)) {
      sendJson(res, 403, { error: 'Forbidden.' });
      return;
    }
    if (!GOOGLE_KEY) {
      sendJson(res, 500, { error: 'GOOGLE_MAPS_API_KEY is not configured.' });
      return;
    }

    const type = String(req.query.type || '');
    if (type === 'autocomplete') {
      const q = String(req.query.q || '').trim();
      if (q.length < 3) {
        sendJson(res, 200, { results: [] });
        return;
      }
      const url = 'https://maps.googleapis.com/maps/api/place/autocomplete/json'
        + `?input=${encodeURIComponent(q)}`
        + '&components=country:ph'
        + '&location=14.5995,120.9842'
        + '&radius=70000'
        + `&key=${encodeURIComponent(GOOGLE_KEY)}`;
      const data = await googleJson(url);
      sendJson(res, 200, {
        results: (data.predictions || []).slice(0, 8).map((prediction) => ({
          name: prediction.description,
          placeId: prediction.place_id,
        })),
      });
      return;
    }

    if (type === 'geocode') {
      const placeId = String(req.query.place_id || '').trim();
      if (!placeId) {
        sendJson(res, 400, { error: 'place_id is required.' });
        return;
      }
      const url = 'https://maps.googleapis.com/maps/api/geocode/json'
        + `?place_id=${encodeURIComponent(placeId)}`
        + `&key=${encodeURIComponent(GOOGLE_KEY)}`;
      const data = await googleJson(url);
      const result = data.results?.[0];
      const loc = result?.geometry?.location;
      if (!loc) {
        sendJson(res, 404, { error: 'No coordinates returned for this place.' });
        return;
      }
      sendJson(res, 200, {
        name: result.formatted_address,
        lat: loc.lat,
        lon: loc.lng,
      });
      return;
    }

    sendJson(res, 400, { error: 'Unsupported places request.' });
  } catch (error) {
    sendJson(res, 500, { error: error instanceof Error ? error.message : String(error) });
  }
};
