// Item 500 · Bella hears: speech to text for Dash (Vercel serverless function).
// POST { audio: <base64>, mime: "audio/webm", lang: "en", vocab: ["Dash", "Everlast", ...] }  ->  { text, confidence, language }
// Provider: ElevenLabs speech to text (POST https://api.elevenlabs.io/v1/speech-to-text, multipart, header xi-api-key),
// read from ElevenLabs' API reference on 29 Nov 2026. The key is the one Bella's voice already uses (ELEVENLABS_API_KEY);
// the model is ELEVENLABS_STT_MODEL, default scribe_v2. The audio is passed through and never stored or logged here.
import { cors, gate } from './_ss.js';

const MAX_B64 = 4_000_000;            // about 3 MB of audio, well inside a single spoken turn and Vercel's request limit
const BAD = /[<>{}\[\]\\]/;           // characters ElevenLabs does not accept in keyterms

export function keyterms(vocab) {
  const out = []; const seen = new Set();
  for (const v of Array.isArray(vocab) ? vocab : []) {
    const t = String(v || '').trim().replace(/\s+/g, ' ');
    if (!t || t.length > 50 || t.split(' ').length > 5 || BAD.test(t)) continue;
    const k = t.toLowerCase(); if (seen.has(k)) continue; seen.add(k); out.push(t);
    if (out.length >= 150) break;
  }
  return out;
}

export function confidenceOf(words) {
  const w = (Array.isArray(words) ? words : []).filter(x => x && x.type === 'word' && typeof x.logprob === 'number');
  if (!w.length) return null;
  const avg = w.reduce((a, x) => a + x.logprob, 0) / w.length;
  return Math.round(Math.exp(avg) * 1000) / 1000;
}

export default async function handler(req, res) {
  if (cors(req, res, 'POST')) return;
  if (req.method !== 'POST') { res.status(405).json({ error: 'Use POST' }); return; }
  if (gate(req, res, 6000000)) return;
  const key = String(process.env.ELEVENLABS_API_KEY || '').trim().split(/\s+/)[0];
  if (!key) { res.status(503).json({ error: 'not_configured', what: 'ELEVENLABS_API_KEY' }); return; }
  try {
    let body = req.body; if (typeof body === 'string') { try { body = JSON.parse(body); } catch (e) { body = {}; } }
    const b64 = String((body && body.audio) || '');
    if (!b64) { res.status(400).json({ error: 'No audio' }); return; }
    if (b64.length > MAX_B64) { res.status(413).json({ error: 'Audio too long for one turn' }); return; }
    const mime = /^audio\/[a-z0-9.+-]+(;.*)?$/i.test(String(body.mime || '')) ? String(body.mime).split(';')[0] : 'audio/webm';
    const bytes = Buffer.from(b64, 'base64'); if (bytes.length < 200) { res.status(400).json({ error: 'Audio too short' }); return; }
    const fd = new FormData();
    fd.append('model_id', process.env.ELEVENLABS_STT_MODEL || 'scribe_v2');
    fd.append('file', new Blob([bytes], { type: mime }), 'turn.' + (mime.split('/')[1] || 'webm'));
    const lang = String(body.lang || '').toLowerCase(); if (/^[a-z]{2,3}$/.test(lang)) fd.append('language_code', lang);
    fd.append('tag_audio_events', 'false');
    for (const t of keyterms(body.vocab)) fd.append('keyterms', t);
    const r = await fetch((process.env.ELEVENLABS_BASE || 'https://api.elevenlabs.io') + '/v1/speech-to-text', { method: 'POST', headers: { 'xi-api-key': key }, body: fd });
    if (!r.ok) { const d = await r.text().catch(() => ''); res.status(502).json({ error: 'stt_provider', status: r.status, detail: d.slice(0, 300) }); return; }
    const d = await r.json();
    res.setHeader('Cache-Control', 'no-store');
    res.status(200).json({ text: String(d.text || '').trim(), confidence: confidenceOf(d.words), language: d.language_code || null });
  } catch (e) {
    res.status(500).json({ error: 'stt_failed' }); /* never echo thrown text */
  }
}
