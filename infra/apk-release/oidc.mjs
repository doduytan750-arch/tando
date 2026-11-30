const ISSUER = 'https://token.actions.githubusercontent.com';
export const AUDIENCE = 'tando-apk-release-v1';
const repo = 'doduytan750-arch/tando';
const ownerId = '362975011', repoId = '1477542537';
const workflow = repo + '/.github/workflows/apk-release.yml@refs/heads/main';
const subjects = new Set([
  'repo:' + repo + ':environment:apk-production',
  'repo:doduytan750-arch@' + ownerId + '/tando@' + repoId + ':environment:apk-production'
]);
export function bytes64(s) {
  return Uint8Array.from(atob(s.replace(/-/g, '+').replace(/_/g, '/')), c => c.charCodeAt(0));
}
const decode = s => JSON.parse(new TextDecoder().decode(bytes64(s)));
export function claimsAllowed(c, now = Math.floor(Date.now()/1000)) {
  return c.iss === ISSUER && c.aud === AUDIENCE && subjects.has(c.sub) &&
    c.repository === repo && c.repository_id === repoId &&
    c.repository_owner_id === ownerId && typeof c.actor_id === 'string' && /^[1-9][0-9]*$/.test(c.actor_id) &&
    c.run_attempt === '1' && c.runner_environment === 'github-hosted' && c.ref_type === 'branch' && c.workflow_sha === c.sha &&
    c.ref === 'refs/heads/main' && c.event_name === 'workflow_dispatch' &&
    c.workflow_ref === workflow && (!c.job_workflow_ref || c.job_workflow_ref === workflow) &&
    c.environment === 'apk-production' &&
    /^[a-f0-9]{40}$/.test(c.sha) && /^[0-9]+$/.test(c.run_id) &&
    Number.isInteger(c.exp) && Number.isInteger(c.nbf) && Number.isInteger(c.iat) &&
    c.exp > now && c.nbf <= now + 30 && c.iat <= now + 30 &&
    c.iat >= now - 600 && c.exp - c.iat <= 600;
}
export async function authorize(request, fetcher = fetch) {
  try {
    const auth = request.headers.get('Authorization') || '';
    if (!auth.startsWith('Bearer ') || auth.length > 12000) return null;
    const parts = auth.slice(7).split('.');
    if (parts.length !== 3 || parts.some(p => !/^[A-Za-z0-9_-]+$/.test(p))) return null;
    const [h,p,s] = parts, header = decode(h), claims = decode(p);
    if (header.alg !== 'RS256' || typeof header.kid !== 'string' || !claimsAllowed(claims)) return null;
    const res = await fetcher(ISSUER + '/.well-known/jwks', { redirect: 'error' });
    if (!res.ok) return null;
    const jwks = await res.json();
    const jwk = jwks.keys.find(k => k.kid === header.kid && k.kty === 'RSA' && (!k.alg || k.alg === 'RS256') && (!k.use || k.use === 'sig'));
    if (!jwk) return null;
    const key = await crypto.subtle.importKey('jwk', jwk, {name:'RSASSA-PKCS1-v1_5',hash:'SHA-256'}, false, ['verify']);
    if (!await crypto.subtle.verify('RSASSA-PKCS1-v1_5', key, bytes64(s), new TextEncoder().encode(h+'.'+p))) return null;
    return claims;
  } catch { return null; }
}
