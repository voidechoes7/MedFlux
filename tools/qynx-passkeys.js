// Passkeys are scoped to this HTTPS origin. The private key and biometric
// data stay with the OS/credential provider; only public responses leave it.
(() => {
  const decode=s=>Uint8Array.from(atob(s.replace(/-/g,'+').replace(/_/g,'/')),c=>c.charCodeAt(0));
  const encode=b=>btoa(String.fromCharCode(...new Uint8Array(b))).replace(/\+/g,'-').replace(/\//g,'_').replace(/=+$/,'');
  const options=text=>{
    const p=JSON.parse(text);p.challenge=decode(p.challenge);
    if(p.user)p.user.id=decode(p.user.id);
    for(const name of ['allowCredentials','excludeCredentials'])if(p[name])p[name]=p[name].map(c=>({...c,id:decode(c.id)}));
    return p;
  };
  const response=c=>{
    if(!c||c.type!=='public-key')throw Error('Passkey cancelled');
    const r=c.response, out={id:c.id,rawId:encode(c.rawId),type:c.type,
      clientExtensionResults:c.getClientExtensionResults(),response:{clientDataJSON:encode(r.clientDataJSON)}};
    if(r.attestationObject){out.response.attestationObject=encode(r.attestationObject);out.response.transports=r.getTransports?.()??[];}
    else {out.response.authenticatorData=encode(r.authenticatorData);out.response.signature=encode(r.signature);out.response.userHandle=r.userHandle?encode(r.userHandle):null;}
    return JSON.stringify(out);
  };
  window.qynxPasskeys={
    supported:()=>!!(window.isSecureContext&&window.PublicKeyCredential&&navigator.credentials&&window.top===window),
    create:async text=>response(await navigator.credentials.create({publicKey:options(text)})),
    get:async text=>response(await navigator.credentials.get({publicKey:options(text)})),
  };
})();
