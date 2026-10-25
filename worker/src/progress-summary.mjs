// Input is read server-side from rows scoped to the verified account.
export function summarizeProgress(base, entries, subjects, systems) {
  const unwrap=value=>Array.isArray(value)?value[0]:value;
  const responses=entries.map(entry=>{
    const block=unwrap(entry.qynx_blocks);
    const attempt=unwrap(entry.qynx_attempts);
    const question=unwrap(entry.qynx_catalog_questions);
    if(!block || !attempt || !question || !entry.question_id)
      throw new Error('Invalid progress metadata');
    return {id:entry.question_id,subjectId:question.subject_id,systemId:question.system_id,
      correct:block.mode==='exam' && block.status!=='finished'?null:attempt.is_correct};
  });
  const category=(rows,key)=>rows.map(row=>{
    const own=responses.filter(r=>r[key]===row.id);
    return {id:row.id,name:row.name,questionCount:row.question_count,
      answered:own.length,uniqueAnswered:new Set(own.map(r=>r.id)).size,
      correct:own.filter(r=>r.correct===true).length,
      scored:own.filter(r=>typeof r.correct==='boolean').length};
  });
  return {blocks:base.blocks,finishedBlocks:base.finishedBlocks,
    answered:responses.length,uniqueAnswered:new Set(responses.map(r=>r.id)).size,
    correct:responses.filter(r=>r.correct===true).length,
    incorrect:responses.filter(r=>r.correct===false).length,
    subjects:category(subjects,'subjectId'),systems:category(systems,'systemId')};
}
