import { Conflict } from './Conflict'
import { DocumentActions, ImportDialog, type Imported } from './Documents'
import { useEffect, useRef, useState } from 'react'
import { createRoot } from 'react-dom/client'
import './style.css'

type Project = { projectId:string, name:string }
type Idea = { ideaId:string, name:string, number:number }
type Job = { executionId:string, artifactId:string|null, status:string, reason:string|null, verdict:string|null }
type Brief = { actor?:string, action?:string, successMetric?:string, requiredCloud?:string, [key:string]:unknown }
export type Draft = { name:string, idea:string, answers:string, discovery:Brief }
export type Revision = Draft & { revisionId:string, number:number, executions:Job[], imports:Imported[] }
export type Api = <T>(path:string, body?:unknown, key?:string)=>Promise<T>
const blank:Draft = { name:'', idea:'', answers:'', discovery:{} }
const active = (j:Job) => ['QUEUED','RUNNING','VALIDATING','RETRY_PENDING'].includes(j.status)
const labels:Record<string,string> = { QUEUED:'En cola', RUNNING:'Analizando', VALIDATING:'Validando',
  RETRY_PENDING:'Corrección pendiente', COMPLETED:'Completado', FAILED:'Falló', CANCELLED:'Cancelado', BLOCKED:'Bloqueado',
  NO_GO:'No viable', VALIDATE_FIRST:'Validar primero', GO_WITH_CONDITIONS:'Viable con condiciones',
  NOT_EVALUATED:'Sin evaluar' }
function apiFor(token:string):Api {
  return async <T,>(path:string, body?:unknown, key?:string) => {
    const response = await fetch('/api'+path, {
      method: body ? 'POST' : 'GET', body: body ? JSON.stringify(body) : undefined, cache:'no-store',
      headers:{ Authorization:'Bearer '+token, ...(body ? {'Content-Type':'application/json'} : {}),
        ...(key ? {'Idempotency-Key':key} : {}) }
    })
    if (!response.ok) throw new Error(response.status===409 ? 'conflict' :
      response.status===401 ? 'Clave local incorrecta.' : 'La solicitud falló (HTTP '+response.status+').')
    return (response.headers.get('content-type')?.includes('text/markdown') ?
      await response.text() : await response.json()) as T
  }
}

function useNavigation(){
  const [dirty,mark]=useState(false)
  const [busy,lock]=useState(false)
  useEffect(()=>{
    if(!dirty && !busy) return
    function protect(e:BeforeUnloadEvent){e.preventDefault();e.returnValue=true}
    window.addEventListener('beforeunload',protect)
    return ()=>window.removeEventListener('beforeunload',protect)
  },[dirty,busy])
  function confirmLeave(){
    return !busy && (!dirty || window.confirm('Hay cambios sin guardar. ¿Descartar el borrador y continuar?'))
  }
  return {dirty,mark,busy,lock,confirmLeave}
}
type Navigation=ReturnType<typeof useNavigation>

function App() {
  const nav=useNavigation()
  const [session, connect] = useState<{api:Api, projects:Project[]}>()
  const [error, fail] = useState('')
  return <>
    <header><b><i>F</i> ForgeMind</b><span>Simulación local</span>
      {session && <button className="link" disabled={nav.busy} onClick={()=>{if(nav.confirmLeave()){nav.mark(false);connect(undefined)}}}>Salir</button>}</header>
    {session ? <Workspace {...session} nav={nav}/> :
      <form className="login card" onSubmit={async e=>{
        e.preventDefault()
        const api = apiFor(String(new FormData(e.currentTarget).get('token')).trim())
        try { connect({api,projects:await api<Project[]>('/projects')}); fail('') }
        catch (err) { fail((err as Error).message) }
      }}>
        <small>ENTORNO PERSONAL</small><h1>Abre tu espacio</h1>
        <p>Usa la clave del propietario configurada en la API. Solo se conserva en memoria durante esta sesión.</p>
        <label>Clave local<input type="password" name="token" required autoComplete="off"/></label>
        {error && <p role="alert">{error}</p>}<button>Entrar</button>
      </form>}
  </>
}

function Workspace({api,projects:initial,nav}:{api:Api,projects:Project[],nav:Navigation}) {
  const [projects,setProjects] = useState(initial)
  const [project,select] = useState(initial[0]?.projectId ?? '')
  const [ideas,list] = useState<Idea[]>([])
  const [id,open] = useState('')
  const [error,fail] = useState('')
  const [version,refresh] = useState(0)
  useEffect(()=>{
    if (!project) return
    let live=true
    api<Idea[]>('/projects/'+project+'/ideas').then(items=>{ if(live) list(items) })
      .catch(err=>{if(live) fail(err.message)})
    return ()=>{live=false}
  },[project,version])
  function go(value:string){
    if(value===id || !nav.confirmLeave()) return
    nav.mark(false);open(value)
  }
  function change(value:string){nav.mark(false);select(value);open('');list([]);fail('')}
  return <main>
    <aside><small>PROYECTOS</small>
      {projects.length>0 && <select aria-label="Proyecto" disabled={nav.busy} value={project} onChange={e=>{if(nav.confirmLeave()) change(e.target.value)}}>
        {projects.map(p=><option key={p.projectId} value={p.projectId}>{p.name}</option>)}</select>}
      <form onSubmit={async e=>{
        e.preventDefault()
        const form=e.currentTarget, name=String(new FormData(form).get('project')).trim()
        if (!name || !nav.confirmLeave()) return
        nav.lock(true)
        try {
          const {projectId}=await api<Project>('/projects',{name})
          setProjects(prev=>[...prev,{projectId,name}]);change(projectId);form.reset()
        } catch(err){fail((err as Error).message)} finally {nav.lock(false)}
      }}><input name="project" aria-label="Nombre del proyecto" placeholder="Nombre del proyecto" required/>
        <button disabled={nav.busy} className="secondary">Crear proyecto</button></form>
      {error && <p role="alert">{error}</p>}
      {project && <><div className="row"><small>IDEAS · {ideas.length}</small>
        <button className="link" disabled={nav.busy} onClick={()=>go('')}>+ Nueva</button></div>
        {ideas.map(i=><button className={'nav '+(id===i.ideaId?'chosen':'')} key={i.ideaId}
          disabled={nav.busy} onClick={()=>go(i.ideaId)}>{i.name} <span>v{i.number}</span></button>)}</>}
    </aside>
    {project ? <Editor nav={nav} api={api} project={project} id={id} key={project+id}
      saved={value=>{open(value);refresh(n=>n+1)}}/> :
      <section><small>PRIMEROS PASOS</small><h1>Crea tu primer proyecto</h1>
        <p>Agrupa las ideas y sus revisiones por proyecto. Empieza con un nombre en el panel lateral.</p></section>}
  </main>
}

function Editor({api,project,id,saved,nav}:{nav:Navigation,api:Api,project:string,id:string,saved:(id:string)=>void}) {
  const [draft,edit]=useState<Draft>(blank)
  const [base,setBase]=useState('')
  const [history,setHistory]=useState<Revision[]>([])
  const [selected,view]=useState('')
  const {busy,lock,dirty,mark}=nav
  const [team,toggle]=useState(true)
  const [error,fail]=useState('')
  const [conflict,warn]=useState(false)
  // Idempotency-Key por revisión y equipo. Se libera cuando el historial muestra la ejecución que aceptó la API:
  // si la recarga posterior al 202 falla, un nuevo clic recupera la misma ejecución en lugar de crear otra.
  const pending=useRef(new Map<string,{key:string,executionId?:string}>())
  const generation=useRef(0)
  const url='/ideas/'+id
  const current=history.at(-1)
  const original=history.find(r=>r.revisionId===base)
  const shown=history.find(r=>r.revisionId===selected)
  function load(r:Revision){
    edit({name:r.name,idea:r.idea,answers:r.answers??'',discovery:r.discovery??{}})
    setBase(r.revisionId);view(r.revisionId);mark(false);warn(false)
  }
  async function read(initial=false){
    const n=++generation.current
    const rows=await api<Revision[]>(url+'/revisions')
    if(n!==generation.current) return
    setHistory(rows)
    const shown=new Set(rows.flatMap(r=>r.executions.map(j=>j.executionId)))
    for(const [signature,{executionId}] of pending.current)
      if(executionId && shown.has(executionId)) pending.current.delete(signature)
    if(initial) load(rows.at(-1)!)
  }
  useEffect(()=>{
    if (!id) return
    read(true).catch(e=>fail(e.message))
    return ()=>{generation.current++}
  },[])
  const polling=history.some(r=>r.executions.some(active))
  useEffect(()=>{
    if(!polling || busy) return
    const timer=setTimeout(()=>read().catch(e=>fail(e.message)),1500)
    return ()=>clearTimeout(timer)
  },[history,busy,polling])
  async function run(action:()=>Promise<void>){
    lock(true);fail('')
    try {await action()} catch(err){fail((err as Error).message)} finally {lock(false)}
  }
  async function save(){
    if(!id){
      const r=await api<Idea>('/projects/'+project+'/ideas',draft)
      mark(false);saved(r.ideaId);return
    }
    try {
      const next=await api<Revision>(url+'/revisions',{...draft,baseRevisionId:base})
      setBase(next.revisionId);view(next.revisionId);mark(false);saved(id)
      await read()
    } catch(e){
      if((e as Error).message!=='conflict') throw e
      warn(true);await read()
    }
  }
  async function analyze(){
    const signature=base+':'+team
    const entry=pending.current.get(signature)??{key:crypto.randomUUID()}
    pending.current.set(signature,entry)
    const accepted=await api<{executionId:string}>(url+'/analyses',
      {revisionId:base,teamEnabled:team,provider:'Mock'},entry.key)
    entry.executionId=accepted.executionId
    await read()
  }
  function update(change:Partial<Draft>){edit({...draft,...change});mark(true)}
  return <section>
    <small>{id?'REFINAMIENTO · v'+(history.find(r=>r.revisionId===base)?.number??'…'):'CAPTURA'}</small>
    <h1>{id?'Refinar idea':'Nueva idea'}</h1>
    {error && <p role="alert">{error} {id && <button onClick={()=>run(()=>read(!base))}>Actualizar</button>}</p>}
    <div className="grid"><article className="card">
      <fieldset disabled={busy || (!!id&&!base)}>
        <label>Nombre<input value={draft.name} onChange={e=>update({name:e.target.value})}/></label>
        <label>Idea<textarea rows={5} placeholder="¿Qué problema quieres resolver y para quién?"
          value={draft.idea} onChange={e=>update({idea:e.target.value})}/></label>
        <details><summary>Contexto y decisiones</summary>
          {Object.entries({actor:'Usuario',action:'Tarea',successMetric:'Indicador de éxito',requiredCloud:'Nube aprobada'}).map(([k,label])=>
            <label key={k}>{label}<input value={String(draft.discovery[k]??'')}
              onChange={e=>update({discovery:{...draft.discovery,[k]:e.target.value}})}/></label>)}
        </details>
        {id && <label>Respuestas y aclaraciones<textarea rows={4} value={draft.answers}
          onChange={e=>update({answers:e.target.value})}/></label>}
        {conflict && original && current && current.revisionId!==base &&
          <Conflict key={current.revisionId} original={original} current={current} draft={draft}
            resolve={merged=>{update(merged);setBase(current.revisionId);view(current.revisionId);warn(false)}}
            discard={()=>{if(nav.confirmLeave()) load(current)}}/>}
        <button disabled={conflict || !dirty || !draft.name.trim() || !draft.idea.trim()} onClick={()=>run(save)}>
          {id?'Guardar nueva versión':'Guardar idea'}</button>
        {id && <><label className="check"><input type="checkbox" checked={team}
          onChange={()=>toggle(!team)}/> Equipo virtual</label>
          <button className="secondary" disabled={dirty||conflict||current?.revisionId!==base||current?.executions.some(active)}
            onClick={()=>run(analyze)}>Analizar versión guardada</button></>}
      </fieldset>
    </article>
    <article className="card"><div className="row"><h2>Historial</h2>
      {id && <button className="link" disabled={busy} onClick={()=>run(()=>read(!base))}>Actualizar</button>}</div>
      {!id && <p>Guarda la idea para iniciar el primer análisis simulado. Cada versión conserva sus propios resultados.</p>}
      <div className="versions">{history.map(r=><button className={r===shown?'':'secondary'}
        key={r.revisionId} onClick={()=>view(r.revisionId)}>v{r.number}</button>)}</div>
      {shown && <><h3>{shown.name}</h3><p>{shown.idea}</p><p>{shown.answers}</p>
        <ImportDialog key={shown.revisionId} api={api} url={url} revisionId={shown.revisionId}
          number={shown.number} disabled={busy} refresh={()=>read()}/>
        {shown.executions.length===0 && <p><small>SIN ANÁLISIS</small></p>}
        {shown.executions.map(j=><Result key={j.executionId} job={j} api={api}/>)}
        {shown.imports.map(doc=><div className="job imported" key={doc.artifactId}>
          <small>IMPORTED · Borrador · v{shown.number}</small>
          <h3>{doc.declaredProvider} · sin verificar</h3>
          <p>{new Date(doc.createdUtc).toLocaleString('es-MX')}</p>
          <DocumentActions api={api} id={doc.artifactId} origin={doc.origin}/>
        </div>)}</>}
    </article></div>
  </section>
}

function Result({job,api}:{job:Job,api:Api}){
  return <div className="job"><small>{labels[job.status]??'Estado desconocido'} · SIMULATED</small>
    {job.reason && <p>{job.reason}</p>}
    {job.artifactId && <><h3>{labels[job.verdict??'']??'Sin evaluar'} · Borrador</h3>
      <DocumentActions api={api} id={job.artifactId} origin="SIMULATED"/></>}
  </div>
}

createRoot(document.getElementById('root')!).render(<App/>)
