function publicValue(...names) {
  for (const name of names) {
    const value = process.env[name];
    if (value) return value;
  }
  return '';
}

module.exports = function handler(req, res) {
  const config = {
    MAPBOX_TOKEN: publicValue('MAPBOX_TOKEN', 'MAPBOX_ACCESS_TOKEN', 'NEXT_PUBLIC_MAPBOX_TOKEN'),
    MAPBOX_ACCESS_TOKEN: publicValue('MAPBOX_ACCESS_TOKEN', 'MAPBOX_TOKEN', 'NEXT_PUBLIC_MAPBOX_TOKEN'),
    SUPABASE_URL: publicValue('SUPABASE_URL', 'NEXT_PUBLIC_SUPABASE_URL'),
    SUPABASE_ANON: publicValue('SUPABASE_ANON', 'SUPABASE_ANON_KEY', 'NEXT_PUBLIC_SUPABASE_ANON_KEY'),
    PLACES_PROXY_URL: '/api/places',
  };

  const body = JSON.stringify(config).replace(/</g, '\\u003c');
  res.setHeader('Content-Type', 'application/javascript; charset=utf-8');
  res.setHeader('Cache-Control', 'no-store');
  res.status(200).send(`window.PARA_ADMIN_CONFIG = Object.assign({}, window.PARA_ADMIN_CONFIG || {}, ${body});`);
};
