// Health check: tells Dash whether the connector is configured (never reveals keys).
export default async function handler(req, res) {
  res.setHeader('Access-Control-Allow-Origin', process.env.ALLOW_ORIGIN || 'https://196969.github.io');
  res.setHeader('Access-Control-Allow-Methods', 'GET, OPTIONS');
  if (req.method === 'OPTIONS') { res.status(204).end(); return; }
  const has = k => Boolean(process.env[k]);
  res.status(200).json({
    ok: true,
    qbo: {
      configured: has('QBO_CLIENT_ID') && has('QBO_CLIENT_SECRET') && has('QBO_REDIRECT_URI') && (process.env.TOKEN_KEY || '').length >= 32,
      environment: process.env.QBO_ENV || 'sandbox',
    },
    tts: { configured: has('ELEVENLABS_API_KEY') && has('ELEVENLABS_VOICE_ID') },   // Item 500: the voice needs the voice id too; the key alone read configured while /api/tts refused
    stt: { configured: has('ELEVENLABS_API_KEY'), note: 'the key must carry the speech_to_text permission at ElevenLabs' },   // Item 500
    intent: { configured: has('ANTHROPIC_API_KEY') },
    pick: { configured: has('ANTHROPIC_API_KEY') },
    hooks: { qbo: has('QBO_WEBHOOK_VERIFIER'), kept: (has('SUPABASE_URL') && has('SUPABASE_SERVICE_ROLE_KEY')) ? 'supabase' : 'memory' },   // Item 560
    notify: { teams: has('TEAMS_WEBHOOK_URL'), slack: has('SLACK_WEBHOOK_URL') },   // Item 560
    model: { configured: has('ANTHROPIC_API_KEY'), kinds: ['draft', 'find', 'ocr'], routing: { draft: process.env.ANTHROPIC_DRAFT_MODEL || 'claude-sonnet-5-5', find: process.env.ANTHROPIC_MODEL || 'claude-haiku-5-5', ocr: process.env.ANTHROPIC_MODEL || 'claude-haiku-5-5' } },   // Item 560        // Item 508: the walk-through picker, via /api/intent kind pick
    lock: { sites: (process.env.ALLOW_ORIGIN || 'https://196969.github.io').split(',').length, perMinute: Number(process.env.RATE_PER_MIN || 30) },        // Item 500: Bella understands, once the Chair enters the key
    accounts: { configured: has('SUPABASE_URL') && has('SUPABASE_ANON_KEY') && has('SUPABASE_SERVICE_ROLE_KEY') },
    billing: { configured: has('STRIPE_SECRET_KEY') && has('STRIPE_WEBHOOK_SECRET') && has('STRIPE_PRICES') },
  });
}
