import { useState } from 'react'
import type { Draft, Revision } from './main'

const names:Record<string,string> = {
  name:'Nombre', idea:'Idea', answers:'Respuestas', actor:'Usuario', action:'Tarea',
  successMetric:'Indicador de éxito', requiredCloud:'Nube aprobada', proposedCloud:'Nube propuesta',
  monthlyBudgetMxn:'Presupuesto mensual (MXN)', minimumMonthlyCostMxn:'Costo mínimo mensual (MXN)',
  unverifiedClaim:'Afirmación sin verificar'
}

function fields(d:Draft):Record<string,unknown>{
  return { ...d.discovery, name:d.name, idea:d.idea, answers:d.answers??'' }
}

export function Conflict({original,current,draft,resolve,discard}:{
  original:Revision, current:Revision, draft:Draft, resolve:(value:Draft)=>void, discard:()=>void
}){
  const [choice,choose]=useState<Record<string,'local'|'remote'>>({})
  const base=fields(original), remote=fields(current), local=fields(draft)
  const merged:Draft={...draft,discovery:{...draft.discovery}}
  const keys=new Set([...Object.keys(base),...Object.keys(remote),...Object.keys(local)])
  const changes=[]
  let unresolved=false
  for(const key of keys){
    const old=base[key]??'', saved=remote[key]??'', mine=local[key]??''
    if(saved===old || saved===mine) continue
    const collision=mine!==old
    if(collision && !choice[key]) unresolved=true
    if(!collision || choice[key]==='remote'){
      if(key==='name'||key==='idea'||key==='answers') merged[key]=String(saved)
      else merged.discovery[key]=remote[key]
    }
    changes.push(<div className="difference" key={key}>
      <strong>{names[key]??key}</strong>
      <p>Base · {String(old) || 'Sin dato'}</p>
      <p>v{current.number} · {String(saved) || 'Sin dato'}</p>
      {collision ? <>
        <p>Tu borrador · {String(mine) || 'Sin dato'}</p>
        <label className="check"><input type="radio" name={key} checked={choice[key]==='local'}
          onChange={()=>choose({...choice,[key]:'local'})}/>{key==='answers'?'Mi respuesta':'Mi cambio'}</label>
        <label className="check"><input type="radio" name={key} checked={choice[key]==='remote'}
          onChange={()=>choose({...choice,[key]:'remote'})}/>Versión guardada</label>
      </> : <p>Se incorporará el cambio de v{current.number}.</p>}
    </div>)
  }
  return <div role="alert">
    Otra pestaña guardó la v{current.number}. Tu borrador sigue aquí.
    {changes}
    {unresolved && <p>Elige qué conservar en cada campo en conflicto.</p>}
    <button className="secondary" disabled={unresolved} onClick={()=>resolve(merged)}>
      Usar v{current.number} como base y conservar mi texto</button>
    <button className="link" onClick={discard}>Descartar mi borrador</button>
  </div>
}
