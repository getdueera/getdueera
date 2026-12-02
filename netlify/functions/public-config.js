// Supabase project URL and publishable/anon keys are public client credentials.
// Never put a service-role or secret key in these variables.
const DEFAULT_SUPABASE_URL = 'https://akiehcasvyexukxkyqgf.supabase.co';
const DEFAULT_SUPABASE_KEY = 'sb_publishable_Ua4iUpXrKGnLcBWH5wPiBA_o8_fQbcT';

export default async () => {
  const supabaseUrl = process.env.SUPABASE_URL || DEFAULT_SUPABASE_URL;
  const supabaseAnonKey = process.env.SUPABASE_ANON_KEY || DEFAULT_SUPABASE_KEY;

  // Fail closed if a server-only secret is accidentally configured for public output.
  if (/^sb_secret_/i.test(supabaseAnonKey) || /service_role/i.test(supabaseAnonKey)) {
    return {
      statusCode: 500,
      headers: { 'content-type': 'application/json', 'cache-control': 'no-store' },
      body: JSON.stringify({ error: 'Public authentication configuration is invalid.' })
    };
  }

  return {
    statusCode: 200,
    headers: {
      'content-type': 'application/json',
      'cache-control': 'public, max-age=300'
    },
    body: JSON.stringify({ supabaseUrl, supabaseAnonKey })
  };
};
