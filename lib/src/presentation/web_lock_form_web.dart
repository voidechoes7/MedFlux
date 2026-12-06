import 'dart:js_interop';
import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

/// A real browser form avoids Safari's hidden Flutter text-editor focus path.
/// Passwords remain in this input only until submit, backgrounding or disposal.
class WebLockForm extends StatefulWidget {
  const WebLockForm({super.key,required this.email,required this.busy,required this.onUnlock});
  final String email;
  final bool busy;
  final Future<void> Function(String) onUnlock;
  @override State<WebLockForm> createState()=>_WebLockFormState();
}
class _WebLockFormState extends State<WebLockForm> {
  web.HTMLInputElement? _password;
  web.HTMLButtonElement? _button;
  web.HTMLFormElement? _form;
  JSFunction? _submit,_visibility;
  void _create(Object element){
    final form=element as web.HTMLFormElement;
    _form=form;
    form.setAttribute('aria-label','Unlock MedFlux');
    form.autocomplete='on';
    form.style.cssText='margin:0;display:flex;flex-direction:column;gap:12px;font:16px system-ui;color:inherit;';
    final username=web.HTMLInputElement()..type='email'..name='username'..autocomplete='username'..value=widget.email..readOnly=true;
    username.setAttribute('aria-label','MedFlux account email');
    username.style.cssText='width:100%;box-sizing:border-box;border:0;background:transparent;color:inherit;font:16px system-ui;padding:4px 2px;';
    final label=web.HTMLLabelElement()..htmlFor='qynx-unlock-password'..textContent='MedFlux account password';
    label.style.cssText='font:16px system-ui;';
    final input=web.HTMLInputElement()..type='password'..name='password'..id='qynx-unlock-password'..autocomplete='current-password'..required=true;
    input.setAttribute('autocapitalize','none');input.setAttribute('autocorrect','off');input.spellcheck=false;
    input.style.cssText='box-sizing:border-box;width:100%;min-height:52px;font:18px system-ui;padding:12px 16px;border:1px solid #7c9caa;border-radius:14px;background:#e7f0f4;color:#172e39;';
    final button=web.HTMLButtonElement()..type='submit'..textContent='Unlock with password';
    button.style.cssText='width:100%;min-height:48px;font:16px system-ui;border:1px solid #6a8a98;border-radius:14px;color:#005f67;background:#eef6f8;cursor:pointer;';
    form.append(username);form.append(label);form.append(input);form.append(button);
    _password=input;_button=button;
    _submit=((web.Event event){
      event.preventDefault();
      if(widget.busy||input.value.isEmpty)return;
      final password=input.value;input.value='';
      widget.onUnlock(password);
    }).toJS;
    _visibility=((web.Event event){if(pageHidden())input.value='';}).toJS;
    form.addEventListener('submit',_submit);
    web.document.addEventListener('visibilitychange',_visibility);
    _update();
  }
  void _update(){_form?.style.color=Theme.of(context).brightness==Brightness.dark?'#eaf5ff':'#172e39';_password?.disabled=widget.busy;_button?.disabled=widget.busy;_button?.textContent=widget.busy?'Checking…':'Unlock with password';}
  @override void didUpdateWidget(covariant WebLockForm oldWidget){super.didUpdateWidget(oldWidget);if(oldWidget.email!=widget.email)_password?.value='';_update();}
  @override void dispose(){
    _password?.value='';
    if(_submit!=null)_form?.removeEventListener('submit',_submit);
    if(_visibility!=null)web.document.removeEventListener('visibilitychange',_visibility);
    super.dispose();
  }
  @override Widget build(BuildContext context)=>SizedBox(height:220,child:HtmlElementView.fromTagName(tagName:'form',onElementCreated:_create));
}
bool pageHidden()=>web.document.visibilityState=='hidden';
