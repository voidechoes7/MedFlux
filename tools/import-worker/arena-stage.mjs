// Temporary, write-only ingress for verified R2 import batches.
const MAX_BYTES = 16 * 1024 * 1024;
const MAX_ITEMS = 32;
const KEY = /^private\/v20\/(questions\/[0-9a-f-]{36}\.json|media\/[0-9a-f-]{36}\.(webp|mp3|mp4))$/;
const MIME = {json:'application/json',webp:'image/webp',mp3:'audio/mpeg',mp4:'video/mp4'};
const encoder = new TextEncoder();
const decoder = new TextDecoder('utf-8', {fatal:true});
const hex = bytes => Array.from(new Uint8Array(bytes), b => b.toString(16).padStart(2,'0')).join('');
const json = (body, status = 200) =>
  Response.json(body, {status,headers:{'Cache-Control':'no-store'}});

function sameDigest(left, right) {
  if (left.length !== right.length) return false;
  let mismatch = 0;
  for (let i = 0; i < left.length; i++) mismatch |= left.charCodeAt(i) ^ right.charCodeAt(i);
  return mismatch === 0;
}

async function validRequest(request, env) {
  if (request.method !== 'POST' || new URL(request.url).pathname !== '/ingest' ||
      !env.EXPIRES_AT || Date.now() >= Number(env.EXPIRES_AT)) return false;
  const auth = request.headers.get('Authorization') ?? '';
  if (!/^Bearer [a-f0-9]{64}$/.test(auth)) return false;
  const digest = hex(await crypto.subtle.digest('SHA-256', encoder.encode(auth.slice(7))));
  return sameDigest(digest, env.TOKEN_SHA256);
}

export default {
  async fetch(request, env) {
    if (!await validRequest(request, env)) return json({error:'not_found'},404);
    const size = Number(request.headers.get('Content-Length'));
    if (!Number.isInteger(size) || size < 3 || size > MAX_BYTES) return json({error:'size'},413);
    let parts;
    try {
      const buffer = new Uint8Array(await request.arrayBuffer());
      if (buffer.length !== size) return json({error:'size'},400);
      const split = buffer.subarray(0,12000).indexOf(10);
      if (split < 1) return json({error:'manifest'},400);
      const rows = JSON.parse(decoder.decode(buffer.subarray(0,split)));
      if (!Array.isArray(rows) || rows.length < 1 || rows.length > MAX_ITEMS) {
        return json({error:'batch_count'},400);
      }
      const seen = new Set();
      let offset = split + 1;
      parts = rows.map(row => {
        if (!KEY.test(row.key) || seen.has(row.key) || !/^[0-9a-f]{64}$/.test(row.sha256) ||
            !Number.isInteger(row.size) || row.size < 1 || offset + row.size > buffer.length) {
          throw new Error('manifest');
        }
        seen.add(row.key);
        const data = buffer.subarray(offset, offset + row.size);
        offset += row.size;
        return {row, data};
      });
      if (offset !== buffer.length) throw new Error('manifest');
    } catch {
      return json({error:'manifest'},400);
    }
    try {
      for (let start = 0; start < parts.length; start += 5) {
        const batch = parts.slice(start,start+5);
        const matches = await Promise.all(batch.map(async ({row,data}) => {
          const mime = MIME[row.key.split('.').pop()];
          const object = await env.CONTENT.put(row.key,data,{
            sha256: row.sha256,
            onlyIf: new Headers({'If-None-Match':'*'}),
            httpMetadata:{contentType:mime,cacheControl:'no-store'},
            customMetadata:{sha256:row.sha256},
          });
          const verified = object ?? await env.CONTENT.head(row.key);
          return verified?.size === row.size &&
            verified.customMetadata?.sha256 === row.sha256;
        }));
        if (!matches.every(Boolean)) return json({error:'integrity'},409);
      }
      return json({verified:parts.length});
    } catch {
      return json({error:'temporary'},503);
    }
  },
};
