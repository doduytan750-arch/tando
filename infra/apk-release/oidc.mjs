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
  const normalized = s.replace(/-/g, '+').replace(/_/g, '/');
  return Uint8Array.from(atob(normalized.padEnd(Math.ceil(normalized.length/4)*4, '=')), c => c.charCodeAt(0));
}
const decode = s => JSON.parse(new TextDecoder().decode(bytes64(s)));
// Only fixed diagnostic field names, never claim values, JWTs or exception text.
export function claimsFailure(c, now = Math.floor(Date.now()/1000)) {
  if (!c || typeof c !== 'object' || Array.isArray(c)) return 'claims_shape';
  const checks = {
    iss: c.iss === ISSUER,
    aud: c.aud === AUDIENCE,
    sub: subjects.has(c.sub),
    repository: c.repository === repo,
    repository_id: c.repository_id === repoId,
    repository_owner_id: c.repository_owner_id === ownerId,
    actor_id: typeof c.actor_id === 'string' && /^[1-9][0-9]*$/.test(c.actor_id),
    run_attempt: c.run_attempt === '1',
    runner_environment: c.runner_environment === 'github-hosted',
    ref_type: c.ref_type === 'branch',
    workflow_sha: c.workflow_sha === c.sha,
    ref: c.ref === 'refs/heads/main',
    event_name: c.event_name === 'workflow_dispatch',
    workflow_ref: c.workflow_ref === workflow,
    job_workflow_ref: !c.job_workflow_ref || c.job_workflow_ref === workflow,
    environment: c.environment === 'apk-production',
    sha: typeof c.sha === 'string' && /^[a-f0-9]{40}$/.test(c.sha),
    run_id: typeof c.run_id === 'string' && /^[0-9]+$/.test(c.run_id),
    time_type: Number.isInteger(c.exp) && Number.isInteger(c.nbf) && Number.isInteger(c.iat),
    expired: c.exp > now,
    not_before: c.nbf <= now + 30,
    issued_at: c.iat <= now + 30 && c.iat >= now - 600,
    lifetime: c.exp - c.iat <= 600 && c.exp > c.iat
  };
  return Object.keys(checks).find(k => !checks[k]) ?? null;
}
export function claimsAllowed(c, now = Math.floor(Date.now()/1000)) {
  return claimsFailure(c, now) === null;
}
export async function authorize(request, fetcher = fetch, report = () => {}) {
  let stage = 'token_format';
  const deny = reason => { report(reason); return null; };
  try {
    const auth = request.headers.get('Authorization') || '';
    if (!auth.startsWith('Bearer ') || auth.length > 12000) return deny('token_format');
    const parts = auth.slice(7).split('.');
    if (parts.length !== 3 || parts.some(p => !/^[A-Za-z0-9_-]+$/.test(p))) return deny('token_format');
    const [h,p,s] = parts, header = decode(h), claims = decode(p);
    if (header.alg !== 'RS256' || typeof header.kid !== 'string') return deny('header');
    const failure = claimsFailure(claims);
    if (failure) return deny('claim_' + failure);
    stage = 'jwks_fetch';
    const res = await fetcher(ISSUER + '/.well-known/jwks', { redirect: 'error' });
    if (!res.ok) return deny(stage);
    stage = 'jwks_parse';
    const jwks = await res.json();
    if (!Array.isArray(jwks.keys)) return deny(stage);
    stage = 'jwks_key';
    const jwk = jwks.keys.find(k => k.kid === header.kid && k.kty === 'RSA' && (!k.alg || k.alg === 'RS256') && (!k.use || k.use === 'sig'));
    if (!jwk || typeof jwk.n !== 'string' || typeof jwk.e !== 'string') return deny(stage);
    stage = 'key_import';
    // Import only the RSA public verification parameters; ignore certificate-chain metadata.
    const key = await crypto.subtle.importKey('jwk', {kty:'RSA',n:jwk.n,e:jwk.e,alg:'RS256',ext:true,key_ops:['verify']},
      {name:'RSASSA-PKCS1-v1_5',hash:'SHA-256'}, false, ['verify']);
    stage = 'signature';
    if (!await crypto.subtle.verify('RSASSA-PKCS1-v1_5', key, bytes64(s), new TextEncoder().encode(h+'.'+p))) return deny(stage);
    // Recheck time after network I/O.
    const finalFailure = claimsFailure(claims);
    if (finalFailure) return deny('claim_' + finalFailure);
    return claims;
  } catch { return deny(stage); }
}
