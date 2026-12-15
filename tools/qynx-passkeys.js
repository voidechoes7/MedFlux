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
  // Safari can lose transient activation while the server prepares options.
  // Obtain a fresh explicit tap before calling the native credential API.
  const withGesture = (operation, label) => {
    const appleMobile = /iPhone|iPad|iPod/.test(navigator.userAgent || '') ||
      (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
    if (!appleMobile && navigator.userActivation?.isActive !== false) return operation();
    return new Promise((resolve, reject) => {
      const dialog = document.createElement('dialog');
      dialog.id = 'qynx-passkey-confirmation';
      dialog.setAttribute('aria-labelledby', 'qynx-passkey-title');
      dialog.style.cssText = 'box-sizing:border-box;width:calc(100% - 40px);max-width:420px;border:1px solid #78a4bb;border-radius:20px;padding:24px;background:#eef7ff;color:#123447;font:16px system-ui;z-index:2147483647';
      const title = document.createElement('h2');
      title.id = 'qynx-passkey-title'; title.textContent = label;
      const message = document.createElement('p');
      message.textContent = 'Continue to open the secure device dialog. Your private key and biometric data stay with your device or passkey provider.';
      const confirm = document.createElement('button');
      confirm.type = 'button'; confirm.textContent = 'Continue with Face ID / passkey';
      confirm.style.cssText = 'display:block;width:100%;min-height:48px;border:0;border-radius:12px;background:#006c93;color:white;font:inherit;touch-action:manipulation';
      const cancel = document.createElement('button');
      cancel.type = 'button'; cancel.textContent = 'Cancel';
      cancel.style.cssText = 'display:block;width:100%;min-height:44px;margin-top:12px;border:0;background:transparent;color:#125c7c;font:inherit;touch-action:manipulation';
      const cleanup = () => {clearTimeout(timer); dialog.close(); dialog.remove();};
      const stop = () => {cleanup(); reject(new Error('Passkey cancelled'));};
      const timer = setTimeout(stop, 60000);
      cancel.addEventListener('click', stop);
      dialog.addEventListener('cancel', event => {event.preventDefault(); stop();});
      confirm.addEventListener('click', () => {
        cleanup();
        // Invoke synchronously inside this click: no network/await before it.
        try {Promise.resolve(operation()).then(resolve, reject);} catch (error) {reject(error);}
      }, {once:true});
      dialog.append(title, message, confirm, cancel);
      document.body.append(dialog);
      dialog.showModal();
      confirm.focus();
    });
  };
  window.qynxPasskeys={
    supported:()=>!!(window.isSecureContext&&window.PublicKeyCredential&&navigator.credentials&&window.top===window),
    create:async text=>response(await withGesture(() => navigator.credentials.create({publicKey:options(text)}), 'Save your MedFlux passkey')),
    get:async text=>response(await withGesture(() => navigator.credentials.get({publicKey:options(text)}), 'Unlock MedFlux with your passkey')),
  };
})();
