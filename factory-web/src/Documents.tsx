import { useEffect, useRef, useState } from 'react'
import type { Api } from './main'

export type Imported = {
  artifactId:string, declaredProvider:string, origin:'IMPORTED', approval:'DRAFT', createdUtc:string
}

export function DocumentActions({api,id,origin}:{api:Api,id:string,origin:'IMPORTED'|'SIMULATED'}){
  const [text,show]=useState('')
  const [error,fail]=useState('')
  const [busy,wait]=useState(false)
  async function open(download:boolean){
    wait(true);fail('')
    try{
      const markdown=text || await api<string>('/artifacts/'+id)
      if(!download){show(markdown);return}
      const link=document.createElement('a')
      link.href=URL.createObjectURL(new Blob([markdown],{type:'text/markdown;charset=utf-8'}))
      link.download=origin+'-'+id+'.md'
      link.click()
      setTimeout(()=>URL.revokeObjectURL(link.href),1000)
    }catch(err){fail((err as Error).message)}finally{wait(false)}
  }
  return <>
    <div className="actions">
      <button disabled={busy} className="secondary" onClick={()=>text?show(''):open(false)}>
        {text?'Cerrar documento':'Abrir documento'}</button>
      <button disabled={busy} className="secondary" onClick={()=>open(true)}>Descargar Markdown</button>
    </div>
    {error && <p role="alert">{error}</p>}
    {text && <pre>{text}</pre>}
  </>
}

type Props = { api:Api, url:string, revisionId:string, number:number, disabled:boolean, refresh:()=>Promise<void> }
export function ImportDialog({api,url,revisionId,number,disabled,refresh}:Props){
  const dialog=useRef<HTMLDialogElement>(null)
  // Set by close(): any other close comes from the browser, which ends a dialog after one blocked cancel per user
  // activation (repeated Escape), even if the person rejected the discard.
  const closing=useRef(false)
  const [markdown,edit]=useState('')
  const [fileError,rejectFile]=useState('')
  const pending=useRef<{markdown:string,provider:string,key:string}|null>(null)
  const [provider,select]=useState('Desconocido')
  const [busy,wait]=useState(false)
  const [error,fail]=useState('')
  useEffect(()=>{
    if(!markdown && !busy) return
    const guard=(e:BeforeUnloadEvent)=>{e.preventDefault();e.returnValue=true}
    window.addEventListener('beforeunload',guard)
    return ()=>window.removeEventListener('beforeunload',guard)
  },[markdown,busy])
  function close(){
    closing.current=!!dialog.current?.open
    dialog.current?.close()
    dialog.current?.querySelector('form')?.reset()
    pending.current=null
    edit('');fail('');rejectFile('');select('Desconocido')
  }
  function cancel(){
    if(!busy && (!markdown || window.confirm('¿Descartar el texto sin importar?'))) close()
  }
  async function readFile(file?:File){
    if(!file) return
    fail('')
    if(!file.name.toLowerCase().endsWith('.md')){rejectFile('Selecciona un archivo .md.');return}
    if(markdown && !window.confirm('¿Reemplazar el texto por el archivo?')) return
    wait(true)
    try{
      edit(new TextDecoder('utf-8',{fatal:true}).decode(await file.arrayBuffer()))
      rejectFile('')
    }
    catch{rejectFile('No se pudo leer el archivo. Usa Markdown en UTF-8.')}
    finally{wait(false)}
  }
  async function submit(){
    if(fileError || !markdown.trim() || busy) return
    wait(true);fail('')
    try{
      if(pending.current?.markdown!==markdown || pending.current.provider!==provider)
        pending.current={markdown,provider,key:crypto.randomUUID()}
      await api(url+'/imports',{revisionId,markdown,declaredProvider:provider},pending.current.key)
      close()
      try{await refresh()}catch{fail('Se guardó la importación. Actualiza el historial para verla.')}
    }catch(err){
      const message=(err as Error).message
      fail(message==='conflict' ? 'La clave ya corresponde a otra importación. Revisa el historial.' : message)
    }
    finally{wait(false)}
  }
  return <>
    {/* The modal already blocks a second opening; disabling this button while saving would keep the browser from
        returning focus to it when the dialog closes. */}
    <button className="secondary" disabled={disabled} onClick={()=>{fail('');dialog.current?.showModal()}}>
      Importar Markdown</button>
    {error && !dialog.current?.open && <p role="alert">{error}</p>}
    <dialog ref={dialog} aria-label="Importar Markdown" onCancel={e=>{e.preventDefault();cancel()}}
      onClose={()=>{
        if(closing.current){closing.current=false;return}
        if(markdown || busy) dialog.current?.showModal()
        else close()
      }}>
      <form onSubmit={e=>{e.preventDefault();submit()}}>
        <small>IMPORTACIÓN MANUAL · v{number}</small>
        <h2>Importar Markdown</h2>
        <p>Se guardará como borrador de la versión seleccionada. El motor es un dato declarado. No se ejecutará ni se verificará su autoría.</p>
        <fieldset disabled={busy}>
          <label>Motor declarado<select value={provider} onChange={e=>select(e.target.value)}>
            {['Desconocido','Claude Code','Codex','Otro'].map(p=><option key={p}>{p}</option>)}
          </select></label>
          <label>Archivo .md opcional<input type="file" accept=".md" onChange={e=>{
            const file=e.target.files?.[0];e.target.value='';readFile(file)
          }}/></label>
          <label>Texto Markdown<textarea placeholder="Pega el texto o selecciona un archivo" rows={7}
            readOnly={!!fileError} value={markdown} onChange={e=>edit(e.target.value)}/></label>
          {fileError && <>
            <p role="alert">{fileError} Selecciona otro archivo o confirma para continuar.</p>
            <button type="button" onClick={()=>{rejectFile('');select('Desconocido')}}>
              {markdown ? 'Conservar texto anterior' : 'Volver a pegar texto'}
            </button>
          </>}
          {error && <p role="alert">{error}</p>}
          <div className="actions">
            <button type="button" className="secondary" onClick={cancel}>Cancelar</button>
            <button disabled={!!fileError || !markdown.trim()}>Guardar importación</button>
          </div>
        </fieldset>
      </form>
    </dialog>
  </>
}
