window.PARA_ADMIN_CONFIG = {
  MAPBOX_TOKEN: 'pk.your_mapbox_public_token_here',
  // MAPBOX_ACCESS_TOKEN is also accepted.
  // Route Builder place search uses /api/places with GOOGLE_MAPS_API_KEY on Vercel.
  // For local static testing only, GOOGLE_MAPS_API_KEY can be set here.
  GOOGLE_MAPS_API_KEY: '',
  ADMIN_ROLES: {
    // Add your admin email here.
    superadmin: ['superadmin@example.com'],

    // Add the 3 extra accounts here, one per role.
    admin: ['admin@example.com'],
    operator: ['operator@example.com'],
    support: ['support@example.com'],
  },
};
