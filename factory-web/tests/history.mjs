import { chromium } from 'playwright-core'
import { createServer } from 'vite'
import { spawn } from 'node:child_process'
import { randomUUID } from 'node:crypto'
import { tmpdir } from 'node:os'
import { join, resolve } from 'node:path'
import { readFile } from 'node:fs/promises'
import { setTimeout as wait } from 'node:timers/promises'
import assert from 'node:assert/strict'

const token=randomUUID()
const db=join(tmpdir(), 'forgemind-test-'+randomUUID()+'.db')
const children=[]
function start(name,extra={}){
  const dll=resolve('../src/ForgeMind.'+name+'/bin/Release/net10.0/ForgeMind.'+name+'.dll')
  const env={ ...process.env, Storage:'Sqlite', ConnectionStrings__Factory:'Data Source='+db,
    Logging__LogLevel__Default:'Warning', ...extra }
  const child=spawn('dotnet',[dll],{env,windowsHide:true,stdio:'inherit'})
  children.push(child)
  return child
}
let browser,server
const api='http://127.0.0.1:15168'
const button=(page,name)=>page.getByRole('button',{name,exact:true})
async function download(page,origin){
  const ready=page.waitForEvent('download')
  await button(page,'Descargar Markdown').click()
  const file=await ready
  assert.ok(file.suggestedFilename().startsWith(origin+'-'))
  assert.ok(file.suggestedFilename().endsWith('.md'))
  if(process.env.FORGEMIND_EVIDENCE_DIR)
    await file.saveAs(join(process.env.FORGEMIND_EVIDENCE_DIR,file.suggestedFilename()))
  return readFile(await file.path(),'utf8')
}
async function enter(){
  const p=await browser.newPage()
  p.setDefaultTimeout(12000)
  p.on('pageerror',e=>console.error(e.message))
  await p.goto(server.resolvedUrls.local[0])
  await p.getByLabel('Clave local').fill(token)
  await button(p,'Entrar').click()
  await p.getByText('PROYECTOS',{exact:true}).waitFor()
  return p
}
try {
  const host=start('Api',{ASPNETCORE_URLS:api,['LocalUsers__'+randomUUID()]:token})
  for(let i=0;i<100;i++){
    if(host.exitCode!==null) throw Error('API exited')
    if(await fetch(api+'/api/projects',{headers:{Authorization:'Bearer '+token}}).then(r=>r.ok).catch(()=>false)) break
    await wait(100)
  }
  server=await createServer({configFile:false,server:{host:'127.0.0.1',port:15173,strictPort:true,proxy:{'/api':api}}})
  await server.listen()
  browser=await chromium.launch({channel:process.env.BROWSER_CHANNEL||'chrome',headless:true})
  let a=await enter()
  await a.getByLabel('Nombre del proyecto').fill('Ventas')
  await button(a,'Crear proyecto').click()
  await a.getByLabel('Nombre',{exact:true}).fill('Pedidos')
  await a.getByLabel('Idea',{exact:true}).fill('Registrar pedidos')
  await button(a,'Guardar idea').click()
  const queued=a.waitForResponse(r=>r.url().endsWith('/analyses') && r.status()===202)
  await button(a,'Analizar versión guardada').click()
  const {revisionId}=await (await queued).json()
  await a.getByText(/En cola/).waitFor()
  await browser.close()
  browser=await chromium.launch({channel:process.env.BROWSER_CHANNEL||'chrome',headless:true})
  a=await enter()
  await button(a,'Pedidos v1').click()
  await a.getByText(/En cola/).waitFor()
  const b=await enter()
  await button(b,'Pedidos v1').click()
  const text=b.getByLabel('Respuestas y aclaraciones')
  await text.fill('Borrador de soporte')
  await a.locator('summary').click()
  await a.getByLabel('Nube aprobada').fill('Azure')
  await a.getByLabel('Respuestas y aclaraciones').fill('Piloto con ventas')
  await button(a,'Guardar nueva versión').click()
  await button(a,'v2').waitFor()
  await button(b,'Guardar nueva versión').click()
  await b.getByRole('alert').waitFor()
  assert.match(await b.getByRole('alert').innerText(),/Otra pestaña/)
  assert.equal(await text.inputValue(),'Borrador de soporte')
  console.log('AC-023 OK')
  const issues=[]
  function check(ok,msg){if(!ok) issues.push(msg)}
  await b.setViewportSize({width:390,height:844})
  check(await b.locator('header span').isVisible(),'Móvil sin indicador de simulación')
  check(await b.evaluate(()=>document.body.scrollWidth<=innerWidth),'Desbordamiento móvil')
  check((await b.getByRole('alert').innerText()).includes('Azure'),'CR-015 falta la diferencia de nube')
  start('Worker')
  await button(a,'v1').click()
  await button(a,'Abrir documento').click()
  const original=await a.locator('pre').innerText()
  const first=await download(a,'SIMULATED')
  assert.equal(first.match(/^## /gm)?.length,11)
  assert.ok(first.includes(revisionId))
  assert.ok(first.startsWith('# SIMULATED · DRAFT'))
  console.log('AC-021 OK')
  assert.ok(!original.includes('Piloto con ventas'))
  await button(a,'v2').click()
  await a.getByText('SIN ANÁLISIS').waitFor()
  assert.equal(await a.locator('pre').count(),0)
  console.log('AC-018 OK')
  await button(a,'Analizar versión guardada').click()
  await button(a,'Abrir documento').click()
  assert.match(await a.locator('pre').innerText(),/Piloto con ventas/)
  const second=await download(a,'SIMULATED')
  assert.ok(second.includes('Piloto con ventas') && !second.includes(revisionId))
  check((await a.locator('.job h3').innerText()).includes('Borrador'),'Dictamen sin traducir')
  await a.close()
  const c=await enter()
  await button(c,'Pedidos v2').click()
  await button(c,'v1').click()
  await button(c,'Abrir documento').click()
  assert.equal(await c.locator('pre').innerText(),original)
  console.log('AC-012 OK')

  const pasted='## Propuesta\n\n[[Catálogos]] y revisión de costos.\n<script>window.injected=true</script>'
  await button(c,'Importar Markdown').click()
  await c.getByLabel('Motor declarado').selectOption('Claude Code')
  await c.getByLabel('Texto Markdown').fill(pasted)
  // Unsaved Markdown survives Cancelar, Escape and leaving the page until the person confirms.
  const importDialog=c.getByRole('dialog',{name:'Importar Markdown'})
  // Escape twice in a row: Chrome lets a dialog block only one cancel per user activation, then closes it anyway.
  const escape=()=>c.keyboard.press('Escape')
  for(const leave of [()=>button(c,'Cancelar').click(),escape,escape,escape]){
    let asked=false
    c.once('dialog',d=>{asked=true;return d.dismiss()})
    await leave()
    assert.ok(asked)
    await importDialog.waitFor({timeout:2000})
    assert.equal(await c.getByLabel('Texto Markdown').inputValue(),pasted)
  }
  assert.ok(await c.evaluate(()=>!dispatchEvent(new Event('beforeunload',{cancelable:true}))))
  c.once('dialog',d=>d.accept())
  await button(c,'Cancelar').click()
  await importDialog.waitFor({state:'hidden'})
  assert.ok(await c.evaluate(()=>dispatchEvent(new Event('beforeunload',{cancelable:true}))))
  await button(c,'Importar Markdown').click()
  assert.equal(await c.getByLabel('Texto Markdown').inputValue(),'')
  await c.getByLabel('Motor declarado').selectOption('Claude Code')
  await c.getByLabel('Texto Markdown').fill(pasted)
  const save=button(c,'Guardar importación')
  const upload=c.locator('input[type=file]')
  const alert=c.locator('dialog [role=alert]')
  await upload.setInputFiles({name:'notas.txt',mimeType:'text/plain',buffer:Buffer.from('otro')})
  await alert.waitFor()
  assert.match(await alert.innerText(),/\.md/)
  assert.ok(await save.isDisabled())
  await button(c,'Conservar texto anterior').click()
  await c.getByLabel('Motor declarado').selectOption('Codex')
  c.once('dialog',d=>d.accept())
  await upload.setInputFiles({name:'mal.md',mimeType:'text/markdown',buffer:Buffer.from([0xff,0xfe,0xff])})
  await alert.waitFor()
  assert.match(await alert.innerText(),/UTF-8/)
  assert.equal(await c.getByLabel('Texto Markdown').inputValue(),pasted)
  assert.ok(await save.isDisabled())
  await button(c,'Conservar texto anterior').click()
  assert.equal(await c.getByLabel('Motor declarado').inputValue(),'Desconocido')
  await c.getByLabel('Motor declarado').selectOption('Claude Code')
  await alert.waitFor({state:'hidden'})
  let saved,key
  await c.route('**/imports',async route=>{
    key=route.request().headers()['idempotency-key']
    const response=await route.fetch()
    saved=await response.json()
    await route.abort()
  },{times:1})
  await save.click()
  await alert.waitFor()
  assert.ok(key && saved.artifactId)
  const retried=c.waitForResponse(r=>r.url().endsWith('/imports') && r.request().method()==='POST')
  await save.click()
  const replay=await retried
  assert.equal(replay.status(),201)
  assert.equal(replay.request().headers()['idempotency-key'],key)
  assert.deepEqual(await replay.json(),saved)
  const imported=c.locator('.imported')
  await imported.waitFor()
  // Closing the modal returns keyboard focus to the button that opened it.
  await c.waitForFunction(()=>!document.querySelector('dialog[open]'))
  assert.equal(await c.evaluate(()=>document.activeElement?.textContent?.trim()),'Importar Markdown')
  assert.match(await imported.innerText(),/Claude Code .*sin verificar/)
  await button(imported,'Abrir documento').click()
  const preview=imported.locator('pre')
  await preview.waitFor()
  assert.ok((await preview.textContent()).endsWith(pasted))
  assert.equal(await preview.locator('*').count(),0)
  const pendingDownload=c.waitForEvent('download')
  await button(imported,'Descargar Markdown').click()
  const file=await pendingDownload
  assert.match(file.suggestedFilename(),/^IMPORTED-.*\.md$/)
  const manual=await readFile(await file.path(),'utf8')
  assert.ok(manual.startsWith('# IMPORTED · DRAFT') && manual.includes(revisionId))
  assert.ok(manual.includes('Claude Code') && manual.includes('sin verificar') && manual.endsWith(pasted))
  await button(c,'v2').click()
  assert.equal(await imported.count(),0)
  await button(c,'Importar Markdown').click()
  await c.getByLabel('Motor declarado').selectOption('Codex')
  await upload.setInputFiles({name:'vacío.txt',mimeType:'text/plain',buffer:Buffer.from('')})
  await alert.waitFor()
  assert.ok(await save.isDisabled())
  await upload.setInputFiles({
    name:'notas.md',mimeType:'text/markdown',buffer:Buffer.from('## Café\n\n[[Prueba]]')
  })
  await button(c,'Guardar importación').click()
  await imported.waitFor()
  assert.match(await imported.innerText(),/Codex .*sin verificar/)
  await button(imported,'Abrir documento').click()
  assert.ok((await imported.locator('pre').innerText()).endsWith('[[Prueba]]'))
  await c.reload()
  await c.getByLabel('Clave local').fill(token)
  await button(c,'Entrar').click()
  await button(c,'Pedidos v2').click()
  await button(c,'v1').click()
  await imported.waitFor()
  assert.match(await imported.innerText(),/Claude Code .*sin verificar/)
  // After a lost 201, each change within the SAME dialog starts a distinct import.
  await button(c,'Importar Markdown').click()
  await c.getByLabel('Texto Markdown').fill('Primera propuesta')
  const keys=new Set([key])
  const ids=new Set([saved.artifactId])
  async function submitChanged(loseResponse){
    let requestKey,response
    if(loseResponse){
      await c.route('**/imports',async route=>{
        requestKey=route.request().headers()['idempotency-key']
        response=await route.fetch()
        await route.abort()
      },{times:1})
      const failed=c.waitForEvent('requestfailed',r=>r.url().endsWith('/imports') && r.method()==='POST')
      await save.click()
      await failed
      await alert.waitFor()
    }else{
      const sent=c.waitForResponse(r=>r.url().endsWith('/imports') && r.request().method()==='POST')
      await save.click()
      response=await sent
      requestKey=response.request().headers()['idempotency-key']
    }
    assert.equal(response.status(),201)
    const {artifactId}=await response.json()
    assert.ok(requestKey && !keys.has(requestKey))
    assert.ok(artifactId && !ids.has(artifactId))
    keys.add(requestKey)
    ids.add(artifactId)
  }
  await submitChanged(true)
  await c.getByLabel('Texto Markdown').fill('Segunda propuesta')
  await submitChanged(true)
  await c.getByLabel('Motor declarado').selectOption('Otro')
  await submitChanged(false)
  await imported.nth(3).waitFor()
  assert.equal(await imported.count(),4)
  console.log('AC-024 OK')

  // Resolve only the conflicting answer. The cloud changed only in the other tab.
  const keep=button(b,'Aplicar selección sobre v2')
  check(await keep.isDisabled(),'Se permite guardar una colisión sin decidir')
  await b.getByLabel('Mi respuesta').check()
  await keep.click()
  await button(b,'Guardar nueva versión').click()
  await button(b,'v3').waitFor()
  await b.locator('summary').click()
  check(await b.getByLabel('Nube aprobada').inputValue()==='Azure','CR-015 se perdió Azure')
  assert.equal(await text.inputValue(),'Borrador de soporte')

  const requests=[]
  await b.route('**/api/ideas/*/analyses',async route=>{
    const r=route.request()
    requests.push({...r.postDataJSON(),key:r.headers()['idempotency-key'],url:r.url()})
    if(requests.length<3) return route.abort()
    await route.continue()
  })
  const analyze=button(b,'Analizar versión guardada')
  for(let i=0;i<2;i++){
    await analyze.click()
    await b.getByRole('alert').waitFor()
    await b.locator('article > fieldset:not([disabled])').waitFor()
  }
  assert.equal(requests[0].key,requests[1].key)
  await text.fill('Cuarta versión')
  await button(b,'Guardar nueva versión').click()
  await button(b,'v4').waitFor()
  await b.getByLabel('Equipo virtual').uncheck()
  const refreshed=b.waitForResponse(r=>r.url().endsWith('/revisions') && r.request().method()==='GET')
  await analyze.click()
  await refreshed
  const rows=await (await fetch(requests[0].url.replace(/analyses$/,'revisions'),
    {headers:{Authorization:'Bearer '+token}})).json()
  check(requests[2]?.revisionId===rows[3].revisionId && requests[2]?.teamEnabled===false &&
    requests[2]?.key!==requests[0].key,'CR-013 se reenvió la solicitud anterior')
  check(rows[2].discovery.requiredCloud==='Azure','CR-015 la revisión guardada perdió la nube')
  check(await b.evaluate(()=>document.body.scrollWidth<=innerWidth),'Historial desbordado')

  // The API accepts the analysis (202) but the refresh that follows fails: a second click must reuse the key.
  const v4=rows[3].revisionId
  const executionsOf=async()=>(await (await fetch(requests[0].url.replace(/analyses$/,'revisions'),
    {headers:{Authorization:'Bearer '+token}})).json()).find(r=>r.revisionId===v4).executions
  for(let i=0;i<100 && (await executionsOf()).some(j=>!['COMPLETED','FAILED','CANCELLED','BLOCKED'].includes(j.status));i++)
    await wait(200)
  await b.getByLabel('Equipo virtual').check()
  await b.locator('article > fieldset:not([disabled])').waitFor()
  await wait(2000)
  const before=(await executionsOf()).length
  let dropRefresh=false
  await b.route('**/api/ideas/*/revisions',route=>{
    if(dropRefresh && route.request().method()==='GET'){dropRefresh=false;return route.abort()}
    return route.continue()
  })
  const accepted=r=>{if(r.url().endsWith('/analyses') && r.status()===202) dropRefresh=true}
  b.on('response',accepted)
  await analyze.click()
  await b.getByRole('alert').waitFor()
  await b.locator('article > fieldset:not([disabled])').waitFor()
  b.off('response',accepted)
  await analyze.click()
  await b.locator('article > fieldset:not([disabled])').waitFor()
  await b.unroute('**/api/ideas/*/revisions')
  check(requests[4]?.key===requests[3]?.key,'Recarga fallida: el reintento usó otra clave')
  check((await executionsOf()).length===before+1,'Recarga fallida: se creó un análisis duplicado')
  // Once a refresh shows the accepted execution, the key is released: a new click is a new analysis.
  await b.locator('.row').getByRole('button',{name:'Actualizar'}).click()
  await b.locator('article > fieldset:not([disabled])').waitFor()
  await analyze.click()
  await b.locator('article > fieldset:not([disabled])').waitFor()
  check(requests[5]?.key!==requests[3]?.key,'La clave no se liberó tras mostrar la ejecución')
  check((await executionsOf()).length===before+2,'No se pudo lanzar un análisis nuevo tras la recarga')

  // Delay the 201 while trying to navigate away.
  const d=await enter()
  await d.getByLabel('Nombre',{exact:true}).fill('Entrega')
  await d.getByLabel('Idea',{exact:true}).fill('Planificar envíos')
  let release,received
  const gate=new Promise(r=>release=r)
  const arrived=new Promise(r=>received=r)
  await d.route('**/api/projects/*/ideas',async route=>{
    if(route.request().method()!=='POST') return route.continue()
    const response=await route.fetch()
    received()
    await gate
    await route.fulfill({response})
  })
  await button(d,'Guardar idea').click()
  await arrived
  check(await button(d,'Crear proyecto').isDisabled() && await d.getByLabel('Proyecto',{exact:true}).isDisabled()
    && await button(d,'Salir').isDisabled() && await button(d,'Pedidos v4').isDisabled(),
    'CR-014 navegación habilitada durante el guardado')
  release()
  await button(d,'v1').waitFor()
  await d.getByLabel('Respuestas y aclaraciones').fill('Pendiente')
  let warned=false
  d.once('dialog',async dialog=>{warned=true;await dialog.dismiss()})
  await button(d,'+ Nueva').click()
  check(warned && await d.getByLabel('Respuestas y aclaraciones').inputValue()==='Pendiente','Se descartó el borrador')
  assert.deepEqual(issues,[])
  console.log('CR-013, CR-014, CR-015, navegación, idioma y móvil OK')
} finally {
  await browser?.close()
  await server?.close()
  for(const child of children) child.kill()
}
