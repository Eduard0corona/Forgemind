import { chromium } from 'playwright-core'
import { createServer } from 'vite'
import { spawn } from 'node:child_process'
import { randomUUID } from 'node:crypto'
import { tmpdir } from 'node:os'
import { join, resolve } from 'node:path'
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
  const a=await enter()
  await a.getByLabel('Nombre del proyecto').fill('Ventas')
  await button(a,'Crear proyecto').click()
  await a.getByLabel('Nombre',{exact:true}).fill('Pedidos')
  await a.getByLabel('Idea',{exact:true}).fill('Registrar pedidos')
  await button(a,'Guardar idea').click()
  await button(a,'Analizar versión guardada').click()
  await a.getByText(/En cola/).waitFor()
  const b=await enter()
  await button(b,'Pedidos v1').click()
  const text=b.getByLabel('Respuestas y aclaraciones')
  await text.fill('Borrador de soporte')
  await a.getByLabel('Respuestas y aclaraciones').fill('Piloto con ventas')
  await button(a,'Guardar nueva versión').click()
  await button(a,'v2').waitFor()
  await button(b,'Guardar nueva versión').click()
  await b.getByRole('alert').waitFor()
  assert.match(await b.getByRole('alert').innerText(),/Otra pestaña/)
  assert.equal(await text.inputValue(),'Borrador de soporte')
  console.log('AC-023 OK')
  start('Worker')
  await button(a,'v1').click()
  await button(a,'Abrir documento').click()
  const original=await a.locator('pre').innerText()
  assert.ok(!original.includes('Piloto con ventas'))
  await button(a,'v2').click()
  await a.getByText('SIN ANÁLISIS').waitFor()
  assert.equal(await a.locator('pre').count(),0)
  console.log('AC-018 OK')
  await button(a,'Analizar versión guardada').click()
  await button(a,'Abrir documento').click()
  assert.match(await a.locator('pre').innerText(),/Piloto con ventas/)
  await a.close()
  const c=await enter()
  await button(c,'Pedidos v2').click()
  await button(c,'v1').click()
  await button(c,'Abrir documento').click()
  assert.equal(await c.locator('pre').innerText(),original)
  console.log('AC-012 OK')
} finally {
  await browser?.close()
  await server?.close()
  for(const child of children) child.kill()
}
