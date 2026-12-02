// Supabase's project URL and publishable key are designed for browser/client use.
// Keep secret/service-role keys out of this file and out of the frontend.
const SUPABASE_URL = 'https://akiehcasvyexukxkyqgf.supabase.co';
const SUPABASE_PUBLISHABLE_KEY = 'sb_publishable_Ua4iUpXrKGnLcBWH5wPiBA_o8_fQbcT';

export default async () => ({
  statusCode: 200,
  headers: {
    'content-type': 'application/json',
    'cache-control': 'public, max-age=300'
  },
  body: JSON.stringify({
    supabaseUrl: SUPABASE_URL,
    supabaseAnonKey: SUPABASE_PUBLISHABLE_KEY
  })
});
