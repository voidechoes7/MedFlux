// Existing route fixtures model a live Auth session. The dedicated session
// security suite calls the real handler directly and tests denial/error paths.
import {handle as realHandle} from '../../src/index.mjs';
export const sessionId='77777777-7777-4777-8777-777777777777';
export const tokenFor=(sub,aal='aal1')=>`a.${Buffer.from(JSON.stringify({sub,aal,session_id:sessionId})).toString('base64url')}.b`;
export function handle(request,env,fetcher) {
 return realHandle(request,env,(url,options)=>new URL(url).pathname==='/rest/v1/rpc/qynx_session_active'
  ? Promise.resolve(Response.json(true)):fetcher(url,options));
}
