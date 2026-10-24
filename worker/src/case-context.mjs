// Load clinical ancestors only; never include preceding answers or solutions.
export class CaseContextError extends Error {}
export async function withCaseContext(content,load){
 const seen=new Set([content.id]); const ancestors=[]; let child=content;
 while(child.parentQuestionId){
  // The source uses a self-parent as the first-item marker in 26 cases.
  // It terminates the chain; a cycle involving different items is invalid.
  if(child.parentQuestionId===child.id) break;
  const id=child.parentQuestionId;
  if(!/^[0-9a-f-]{36}$/i.test(id)||seen.has(id)||ancestors.length>=8) throw new CaseContextError('Invalid case chain');
  seen.add(id); const parent=await load(id);
  if(!parent||parent.id!==id) throw new CaseContextError('Clinical context unavailable');
  ancestors.unshift(parent); child=parent;
 }
 if(!ancestors.length)return content;
 const stems=ancestors.map((q,i)=>`<section><h3>Case context · Part ${i+1}</h3>${q.stemHtml??''}</section>`).join('');
 const ids=ancestors.filter(q=>q.mediaRoleVersion===2).flatMap(q=>q.attachedMediaIds??[]);
 const media=new Map([...ancestors.flatMap(q=>q.media??[]),...(content.media??[])].map(m=>[m.id,m]));
 return {...content,stemHtml:stems+'<h3>Current case question</h3>'+content.stemHtml,
  mediaRoleVersion:2,attachedMediaIds:[...new Set([...ids,...(content.mediaRoleVersion===2?content.attachedMediaIds??[]:[])])],media:[...media.values()]};
}
