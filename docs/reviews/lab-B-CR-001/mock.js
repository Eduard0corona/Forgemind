// Servidor simulado de la Messages API + proxy "muerto" que registra destinos externos.
const http = require('http'); const fs = require('fs');
const [,, port, proxyPort, scenario, logFile] = process.argv;
const log = (o) => fs.appendFileSync(logFile, JSON.stringify({t: Date.now(), ...o}) + '\n');
function sse(res, model) {
  res.writeHead(200, {'content-type': 'text/event-stream', 'request-id': 'req_lab'});
  const ev = (e, d) => res.write(`event: ${e}\ndata: ${JSON.stringify(d)}\n\n`);
  ev('message_start', {type:'message_start', message:{id:'msg_lab', type:'message', role:'assistant', model, content:[], stop_reason:null, usage:{input_tokens:10, output_tokens:1}}});
  return ev;
}
process.on('uncaughtException', e => log({kind:'server-error', msg: String(e)}));
http.createServer((req, res) => {
  let body = ''; req.on('data', c => body += c); req.on('end', () => {
    let model = null, stream = null; try { const j = JSON.parse(body); model = j.model; stream = j.stream; } catch {}
    if (process.env.DUMP) fs.writeFileSync(logFile + '.body.json', body); log({kind:'request', canary: body.includes('CANARIO-7319'), method:req.method, path:req.url, model, stream, auth: req.headers.authorization ? 'bearer' : (req.headers['x-api-key'] ? 'x-api-key' : 'none')});
    if (!req.url.startsWith('/v1/messages') || req.url.includes('count_tokens')) { res.writeHead(404, {'content-type':'application/json'}); return res.end('{"type":"error","error":{"type":"not_found_error","message":"lab"}}'); }
    switch (scenario) {
      case 'reset': return req.socket.destroy();
      case 'e500': res.writeHead(500, {'content-type':'application/json'}); return res.end('{"type":"error","error":{"type":"api_error","message":"lab 500"}}');
      case 'e529': res.writeHead(529, {'content-type':'application/json'}); return res.end('{"type":"error","error":{"type":"overloaded_error","message":"lab overloaded"}}');
      case 'e429': res.writeHead(429, {'content-type':'application/json','retry-after':'1'}); return res.end('{"type":"error","error":{"type":"rate_limit_error","message":"lab 429"}}');
      case 'midstream': { const ev = sse(res, model); ev('content_block_start', {type:'content_block_start', index:0, content_block:{type:'text', text:''}}); ev('content_block_delta', {type:'content_block_delta', index:0, delta:{type:'text_delta', text:'O'}}); return setTimeout(() => req.socket.destroy(), 50); }
      case 'overload_stream': { const ev = sse(res, model); return ev('error', {type:'error', error:{type:'overloaded_error', message:'lab overloaded mid-stream'}}), res.end(); }
      case 'refusal': { const ev = sse(res, model); ev('message_delta', {type:'message_delta', delta:{stop_reason:'refusal', stop_sequence:null}, usage:{output_tokens:1}}); ev('message_stop', {type:'message_stop'}); return res.end(); }
      case 'ok': default: {
        if (stream === false) { res.writeHead(200, {'content-type':'application/json'}); return res.end(JSON.stringify({id:'msg_lab', type:'message', role:'assistant', model, content:[{type:'text', text:'OK'}], stop_reason:'end_turn', usage:{input_tokens:10, output_tokens:1}})); }
        const ev = sse(res, model);
        ev('content_block_start', {type:'content_block_start', index:0, content_block:{type:'text', text:''}});
        ev('content_block_delta', {type:'content_block_delta', index:0, delta:{type:'text_delta', text:'OK'}});
        ev('content_block_stop', {type:'content_block_stop', index:0});
        ev('message_delta', {type:'message_delta', delta:{stop_reason:'end_turn', stop_sequence:null}, usage:{output_tokens:1}});
        ev('message_stop', {type:'message_stop'}); return res.end();
      }
    }
  });
}).listen(+port, '127.0.0.1');
// Proxy muerto: registra a dónde intentó salir el CLI y rechaza.
const proxy = http.createServer((req, res) => { log({kind:'proxy-http', target:req.url}); res.writeHead(403); res.end(); });
proxy.on('connect', (req, sock) => { sock.on('error', () => {}); log({kind:'proxy-connect', target:req.url}); sock.end('HTTP/1.1 403 Forbidden\r\n\r\n'); });
proxy.listen(+proxyPort, '127.0.0.1');
