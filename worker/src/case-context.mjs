// Load clinical ancestors only; never include preceding answers or solutions.
export class CaseContextError extends Error {}

// Source case roots combine the shared vignette with an unrelated first-item
// prompt. Keep clinical background, never display a second unanswered prompt.
export function clinicalHistory(markup='') {
 const marker=/(?:Item(?:\s|&nbsp;|<[^>]*>)+\d+(?:\s|&nbsp;|<[^>]*>)+of(?:\s|&nbsp;|<[^>]*>)+\d+)/i.exec(markup);
 let history=markup;
 if(marker) {
  const prefix=markup.slice(0,marker.index);
  const blocks=[...prefix.matchAll(/<(?:p|h[1-6]|div)\b[^>]*>\s*(?:<(?:span|b|strong)\b[^>]*>\s*)*$/gi)];
  history=markup.slice(0,blocks.length?blocks.at(-1).index:marker.index);
 } else {
  // Later case parts may put their update and prompt in the same paragraph.
  const prompt=/\b(?:Which of the following|What is the most|What is the next|Which is the most)[\s\S]*?\?/i.exec(history);
  if(prompt) history=history.slice(0,prompt.index);
 }
 return history.replace(/The following vignette applies to the next(?:\s|&nbsp;|<[^>]*>)+\d+(?:(?:\s|&nbsp;)+items?)?\.?/gi,'');
}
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
 const stems=ancestors.map(q=>clinicalHistory(q.stemHtml??'')).join('<hr>');
 const ids=ancestors.filter(q=>q.mediaRoleVersion===2).flatMap(q=>q.attachedMediaIds??[]);
 const media=new Map([...ancestors.flatMap(q=>q.media??[]),...(content.media??[])].map(m=>[m.id,m]));
 return {...content,stemHtml:'<section class="case-history"><h3>Shared clinical history</h3>'+stems+'</section><h3>Current question · answer below</h3>'+content.stemHtml,
  mediaRoleVersion:2,attachedMediaIds:[...new Set([...ids,...(content.mediaRoleVersion===2?content.attachedMediaIds??[]:[])])],media:[...media.values()]};
}
