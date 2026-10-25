"""Windows owner helper. It holds an encrypted-export capability, never a DB password or recovery key."""
import argparse
import base64
import ctypes
from ctypes import wintypes
import datetime as dt
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.error
import urllib.request

API = 'https://qynx-medical-qbank.voidrunner-812.workers.dev'
MAX_RESPONSE = 48 * 1024 * 1024
WEEK = 7 * 24 * 3600

def resources():
    return Path(getattr(sys, '_MEIPASS', Path(__file__).resolve().parent))

def recipient():
    return json.loads((resources()/'recipient.json').read_text())

def validate_archive(result, expected, key_id=None):
    if result.get('fingerprint') != expected or result.get('format') != 'qynx-general-encrypted' or result.get('version') != 1:
        raise ValueError('The recovery recipient or archive format does not match this trusted helper.')
    text = result.get('ciphertext', '')
    if not isinstance(text, str) or not text.startswith('-----BEGIN PGP MESSAGE-----') or len(text)>MAX_RESPONSE:
        raise ValueError('The server did not return an encrypted OpenPGP archive.')
    # Inspect only the public-key packet header. This helper cannot decrypt anything.
    block=text.split('\n\n',1)[-1].split('-----END PGP MESSAGE-----')[0]
    encoded=''.join(line.strip() for line in block.splitlines() if line.strip() and not line.startswith('='))
    raw=base64.b64decode(encoded,validate=True)
    if len(raw)<80 or not raw[0]&128:raise ValueError('Invalid encrypted packet.')
    if raw[0]&64:
        tag=raw[0]&63;length=raw[1]
        if length<192:offset=2
        elif length<224:offset=3
        elif length==255:offset=6
        else:raise ValueError('Unsupported recipient packet.')
    else:
        tag=(raw[0]>>2)&15;size=raw[0]&3
        if size==3:raise ValueError('Invalid recipient packet.')
        offset=1+(1<<size)
    if tag!=1 or raw[offset]!=3 or raw[offset+1:offset+9].hex().upper()!=(key_id or recipient()['keyId']):
        raise ValueError('This archive is not addressed to your recovery key.')
    filename=result.get('filename','')
    if not re.fullmatch(r'QYNX-general-[A-Za-z0-9_-]{1,90}\.asc',filename):raise ValueError('Invalid backup filename.')
    return text.encode('ascii'),filename

class Blob(ctypes.Structure):
    _fields_=[('cbData',wintypes.DWORD),('pbData',ctypes.POINTER(ctypes.c_ubyte))]

def protect(data, decrypt=False):
    if os.name!='nt':raise RuntimeError('Credential protection requires your Windows user account.')
    buffer=ctypes.create_string_buffer(data);source=Blob(len(data),ctypes.cast(buffer,ctypes.POINTER(ctypes.c_ubyte)));output=Blob()
    api=ctypes.windll.crypt32.CryptUnprotectData if decrypt else ctypes.windll.crypt32.CryptProtectData
    if decrypt:ok=api(ctypes.byref(source),None,None,None,None,1,ctypes.byref(output))
    else:ok=api(ctypes.byref(source),'QYNX encrypted backup capability',None,None,None,1,ctypes.byref(output))
    if not ok:raise RuntimeError('Windows could not protect the helper configuration.')
    try:return ctypes.string_at(output.pbData,output.cbData)
    finally:ctypes.windll.kernel32.LocalFree(output.pbData)

def home():
    path=Path(os.environ['LOCALAPPDATA'])/'QYNXBackup';path.mkdir(parents=True,exist_ok=True);return path

def save_config(config):
    data=protect(json.dumps(config).encode());path=home()/'settings.dpapi';tmp=path.with_suffix('.tmp')
    tmp.write_bytes(data);os.replace(tmp,path)

def load_config():return json.loads(protect((home()/'settings.dpapi').read_bytes(),True))

def request(path,body,token=None):
    headers={'Content-Type':'application/json','User-Agent':'QYNX-Encrypted-Backup/0.7.7'}
    if token:headers['X-Qynx-Backup-Token']=token
    req=urllib.request.Request(API+path,data=json.dumps(body).encode(),headers=headers,method='POST')
    try:
        with urllib.request.urlopen(req,timeout=120) as response:
            data=response.read(MAX_RESPONSE+1)
            if len(data)>MAX_RESPONSE:raise ValueError('Backup response exceeded the size limit.')
            return json.loads(data)
    except urllib.error.HTTPError as error:
        if error.code==401:raise RuntimeError('Pair the helper again from your owner panel. The old computer access may have been revoked.') from None
        if error.code==429:raise RuntimeError('Please retry later. Computer exports are limited to one per hour.') from None
        raise RuntimeError('The backup service could not respond. Your existing files are kept.') from None

def write_encrypted(result,folder,expected):
    data,name=validate_archive(result,expected);folder=Path(folder);folder.mkdir(parents=True,exist_ok=True)
    target=folder/name
    if target.exists():raise RuntimeError('Refusing to overwrite an existing backup.')
    with target.open('xb') as output:
        output.write(data);output.flush();os.fsync(output.fileno())
    return target,hashlib.sha256(data).hexdigest()

def due(config,now=None):
    now=now or dt.datetime.now(dt.timezone.utc)
    previous=dt.datetime.fromisoformat(config['lastSuccess']) if config.get('lastSuccess') else None
    return previous is None or (now-previous).total_seconds()>=WEEK

def run_backup(force=False):
    config=load_config()
    if not force and not due(config):return 'Weekly backup is not due yet. Your existing files are kept.'
    expected=recipient()['fingerprint']
    if config.get('fingerprint')!=expected:raise RuntimeError('Recovery identity mismatch. Use the helper supplied with your recovery key.')
    result=request('/v1/backups/collect',{},config['token'])
    target,digest=write_encrypted(result,config['folder'],expected)
    config['lastSuccess']=dt.datetime.now(dt.timezone.utc).isoformat();config['lastFilename']=target.name;config['lastSha256']=digest
    save_config(config)
    (home()/'last-status.txt').write_text('Saved encrypted backup: '+target.name+'\n'+config['lastSuccess'])
    return 'Encrypted backup saved in '+str(target.parent)

def install_schedule():
    if not getattr(sys,'frozen',False):raise RuntimeError('Use the packaged Windows helper to install automatic backups.')
    installed=home()/'QYNXBackup.exe'
    if Path(sys.executable).resolve()!=installed.resolve():shutil.copy2(sys.executable,installed)
    exe=str(installed).replace("'","''")
    script=f"""$ErrorActionPreference='Stop';
    $a=New-ScheduledTaskAction -Execute '{exe}' -Argument '--run-due';
    $t=New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(2) -RepetitionInterval (New-TimeSpan -Hours 1);
    $l=New-ScheduledTaskTrigger -AtLogOn;
    $p=New-ScheduledTaskPrincipal -UserId ([System.Security.Principal.WindowsIdentity]::GetCurrent().Name) -LogonType Interactive -RunLevel Limited;
    $s=New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -MultipleInstances IgnoreNew;
    Register-ScheduledTask -TaskName 'QYNXEncryptedWeeklyBackup' -Action $a -Trigger @($t,$l) -Principal $p -Settings $s -Force | Out-Null;"""
    subprocess.run(['powershell.exe','-NoProfile','-NonInteractive','-Command',script],check=True,capture_output=True,creationflags=0x08000000)

def pair(code,folder):
    code=code.strip()
    if not re.fullmatch('[a-f0-9]{64}',code):raise ValueError('Paste the full one-time code from your owner panel.')
    info=request('/v1/backups/pair',{'code':code});expected=recipient()['fingerprint']
    if info.get('fingerprint')!=expected or not re.fullmatch('[a-f0-9]{64}',info.get('token','')):raise ValueError('The paired recipient does not match your recovery identity.')
    config={'token':info['token'],'fingerprint':expected,'folder':str(Path(folder).resolve()),'lastSuccess':None}
    save_config(config)
    source=resources()/'project-source.zip'
    if source.exists():
        manifest=json.loads((resources()/'source-manifest.json').read_text())
        if hashlib.sha256(source.read_bytes()).hexdigest()!=manifest['sha256']:raise ValueError('The source recovery package was modified.')
        out=Path(folder)/('QYNX-source-'+manifest['commit'][:12]+'.zip');out.parent.mkdir(parents=True,exist_ok=True)
        if not out.exists():shutil.copy2(source,out)
    install_schedule()
    return run_backup(True)

def gui():
    import tkinter as tk
    from tkinter import ttk,filedialog,messagebox
    import threading
    root=tk.Tk();root.title('QYNX Encrypted Backup');root.geometry('640x530')
    panel=ttk.Frame(root,padding=24);panel.pack(fill='both',expand=True)
    ttk.Label(panel,text='QYNX · Private weekly backup',font=('Segoe UI',17,'bold')).pack(anchor='w')
    ttk.Label(panel,text='The helper saves encrypted copies only. Your recovery key stays separate.\nYour Windows session must be signed in and online.',wraplength=580).pack(anchor='w',pady=12)
    code=tk.StringVar();folder=tk.StringVar(value=str(Path.home()/'Documents'/'QYNX-Backups'));message=tk.StringVar(value='In Android: Owner workspace → Encrypted general backup → Get one-time computer code.')
    ttk.Label(panel,text='One-time pairing code').pack(anchor='w');ttk.Entry(panel,textvariable=code,width=70).pack(fill='x',pady=6)
    ttk.Label(panel,text='Backup folder').pack(anchor='w');ttk.Entry(panel,textvariable=folder).pack(fill='x',pady=6)
    ttk.Button(panel,text='Choose folder',command=lambda:folder.set(filedialog.askdirectory() or folder.get())).pack(anchor='w')
    def work(action):
        for button in buttons:button.configure(state='disabled')
        message.set('Working… Keep this window open.')
        def run():
            try:result=action()
            except Exception as error:result=str(error) if isinstance(error,(RuntimeError,ValueError)) else 'Could not complete the operation. Existing backups were kept.'
            root.after(0,lambda:finish(result))
        threading.Thread(target=run,daemon=True).start()
    def finish(result):
        code.set('');message.set(result)
        for button in buttons:button.configure(state='normal')
    buttons=[]
    for text,action in [('Pair & enable weekly backup',lambda:pair(code.get(),folder.get())),('Create encrypted copy now',lambda:run_backup(True))]:
        b=ttk.Button(panel,text=text,command=lambda a=action:work(a));b.pack(fill='x',pady=8);buttons.append(b)
    ttk.Label(panel,textvariable=message,wraplength=580).pack(anchor='w',pady=12)
    ttk.Label(panel,text='No existing backups are deleted or overwritten. Keep a second copy of your\nrecovery key and passphrase. No decryption key is stored by this helper.',wraplength=580).pack(anchor='w',pady=12)
    root.mainloop()

def main():
    parser=argparse.ArgumentParser();parser.add_argument('--run-due',action='store_true');args=parser.parse_args()
    if args.run_due:
        try:run_backup()
        except Exception:
            (home()/'last-status.txt').write_text('Backup not saved. Open QYNX Backup Helper to check pairing and connectivity. Existing files were kept.')
            raise SystemExit(1)
    else:gui()

if __name__=='__main__':main()
