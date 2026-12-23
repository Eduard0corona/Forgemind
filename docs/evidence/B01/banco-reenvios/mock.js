// Banco de reenvíos de ForgeMind (PLAN-002 §11.2, ADR-001 paso 0).
// Imita /v1/messages, cuenta cada petición recibida y falla en el punto que indica el escenario.
// Incluye un proxy "muerto" que registra y rechaza cualquier intento de salir del equipo.
// Uso: node mock.js <puerto> <puertoProxy> <escenario> <archivoLog>
'use strict';
const http = require('http');
const fs = require('fs');
const [, , port, proxyPort, scenario, logFile] = process.argv;
const log = (o) => fs.appendFileSync(logFile, JSON.stringify({ t: Date.now(), ...o }) + '\n');
process.on('uncaughtException', (e) => log({ kind: 'server-error', msg: String(e) }));

function sse(res, model) {
  res.writeHead(200, { 'content-type': 'text/event-stream', 'request-id': 'req_banco' });
  const ev = (e, d) => res.write(`event: ${e}\ndata: ${JSON.stringify(d)}\n\n`);
  ev('message_start', { type: 'message_start', message: { id: 'msg_banco', type: 'message', role: 'assistant', model, content: [], stop_reason: null, usage: { input_tokens: 10, output_tokens: 1 } } });
  return ev;
}
const errorBody = (type, message) => JSON.stringify({ type: 'error', error: { type, message } });

http.createServer((req, res) => {
  let body = '';
  req.on('data', (c) => (body += c));
  req.on('end', () => {
    let model = null, stream = null;
    try { const j = JSON.parse(body); model = j.model; stream = j.stream; } catch { }
    log({ kind: 'request', method: req.method, path: req.url, model, stream });
    if (!req.url.startsWith('/v1/messages') || req.url.includes('count_tokens')) {
      res.writeHead(404, { 'content-type': 'application/json' });
      return res.end(errorBody('not_found_error', 'banco'));
    }
    switch (scenario) {
      case 'reset': return req.socket.destroy();                       // solicitud recibida, conexión cortada
      case 'e401': res.writeHead(401, { 'content-type': 'application/json' }); return res.end(errorBody('authentication_error', 'Invalid bearer token'));
      case 'e429': res.writeHead(429, { 'content-type': 'application/json', 'retry-after': '1' }); return res.end(errorBody('rate_limit_error', 'banco'));
      case 'e500': res.writeHead(500, { 'content-type': 'application/json' }); return res.end(errorBody('api_error', 'banco'));
      case 'e529': res.writeHead(529, { 'content-type': 'application/json' }); return res.end(errorBody('overloaded_error', 'banco'));
      case 'midstream': {                                               // 200 y stream cortado a mitad
        const ev = sse(res, model);
        ev('content_block_start', { type: 'content_block_start', index: 0, content_block: { type: 'text', text: '' } });
        ev('content_block_delta', { type: 'content_block_delta', index: 0, delta: { type: 'text_delta', text: 'O' } });
        return setTimeout(() => req.socket.destroy(), 50);
      }
      case 'overload_stream': { sse(res, model); res.write(`event: error\ndata: ${errorBody('overloaded_error', 'banco')}\n\n`); return res.end(); }
      case 'stall': { sse(res, model); return; }                        // 200 y silencio: lo corta el timeout duro
      case 'refusal': {
        const ev = sse(res, model);
        ev('message_delta', { type: 'message_delta', delta: { stop_reason: 'refusal', stop_sequence: null }, usage: { output_tokens: 1 } });
        ev('message_stop', { type: 'message_stop' });
        return res.end();
      }
      case 'ok': default: {
        if (stream === false) {
          res.writeHead(200, { 'content-type': 'application/json' });
          return res.end(JSON.stringify({ id: 'msg_banco', type: 'message', role: 'assistant', model, content: [{ type: 'text', text: 'OK' }], stop_reason: 'end_turn', usage: { input_tokens: 10, output_tokens: 1 } }));
        }
        const ev = sse(res, model);
        ev('content_block_start', { type: 'content_block_start', index: 0, content_block: { type: 'text', text: '' } });
        ev('content_block_delta', { type: 'content_block_delta', index: 0, delta: { type: 'text_delta', text: 'OK' } });
        ev('content_block_stop', { type: 'content_block_stop', index: 0 });
        ev('message_delta', { type: 'message_delta', delta: { stop_reason: 'end_turn', stop_sequence: null }, usage: { output_tokens: 1 } });
        ev('message_stop', { type: 'message_stop' });
        return res.end();
      }
    }
  });
}).listen(+port, '127.0.0.1');

const proxy = http.createServer((req, res) => { log({ kind: 'proxy-http', target: req.url }); res.writeHead(403); res.end(); });
proxy.on('connect', (req, sock) => { sock.on('error', () => { }); log({ kind: 'proxy-connect', target: req.url }); sock.end('HTTP/1.1 403 Forbidden\r\n\r\n'); });
proxy.listen(+proxyPort, '127.0.0.1');
