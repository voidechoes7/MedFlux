// Called only after account, subscription, block, item and feedback authorization.
export const MAX_NATIVE_MEDIA = 80_000_000;
export async function nativeMedia(bucket, record, header, safeHeaders) {
  const meta = await bucket.head(record.key);
  const headers = {...safeHeaders, 'Content-Type':record.mime,
    'Content-Disposition':'inline', 'Accept-Ranges':'bytes'};
  if (!meta || !Number.isSafeInteger(meta.size) || meta.size <= 0 || meta.size > MAX_NATIVE_MEDIA)
    return new Response(null,{status:404,headers});
  const invalid = () => new Response(null,{status:416,headers:{...headers,'Content-Range':`bytes */${meta.size}`}});
  let range;
  if (header != null) {
    const match = /^bytes=(\d*)-(\d*)$/.exec(header);
    if (!match || (!match[1] && !match[2])) return invalid();
    let start, end;
    if (!match[1]) {
      const suffix = Number(match[2]);
      if (!Number.isSafeInteger(suffix) || suffix <= 0) return invalid();
      start = Math.max(0,meta.size-suffix); end=meta.size-1;
    } else {
      start=Number(match[1]);end=match[2]?Number(match[2]):meta.size-1;
      if (!Number.isSafeInteger(start)||!Number.isSafeInteger(end)||start>=meta.size||end<start) return invalid();
      end=Math.min(end,meta.size-1);
    }
    range={offset:start,length:end-start+1};
  }
  const object=await bucket.get(record.key,{...(range?{range}:{}),onlyIf:{etagMatches:meta.etag}});
  if (!object?.body || object.size!==meta.size) return new Response(null,{status:503,headers});
  if (range && (object.range?.offset!==range.offset || object.range?.length!==range.length)) {
    await object.body.cancel(); return new Response(null,{status:503,headers});
  }
  headers['Content-Length']=String(range?range.length:meta.size);
  if (range) headers['Content-Range']=`bytes ${range.offset}-${range.offset+range.length-1}/${meta.size}`;
  // Stream directly: no complete-file buffering, public bucket URL or disk cache.
  return new Response(object.body,{status:range?206:200,headers});
}
