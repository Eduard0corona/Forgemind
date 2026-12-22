// Simulador para las comprobaciones de B01b sin token (hooks heredados y 401).
// Basado en docs/evidence/B01/banco-reenvios/mock.js: imita /v1/messages, registra cada petición
// y tiene un proxy "muerto" que registra y rechaza cualquier intento de salir del equipo.
// Uso: node mock-b01b.js <puerto> <puertoProxy> <escenario: ok|e401> <archivoLog>
'use strict';
const http = require('http');
const fs = require('fs');
const [, , port, proxyPort, scenario, logFile] = process.argv;
const log = (o) => fs.appendFileSync(logFile, JSON.stringify({ t: Date.now(), ...o }) + '\n');
process.on('uncaughtException', (e) => log({ kind: 'server-error', msg: String(e) }));

http.createServer((req, res) => {
  let body = '';
  req.on('data', (c) => (body += c));
  req.on('end', () => {
    let model = null, stream = null;
    try { const j = JSON.parse(body); model = j.model; stream = j.stream; } catch { }
    log({ kind: 'request', method: req.method, path: req.url, model, stream });
    if (!req.url.startsWith('/v1/messages') || req.url.includes('count_tokens')) {
      res.writeHead(404, { 'content-type': 'application/json' });
      return res.end(JSON.stringify({ type: 'error', error: { type: 'not_found_error', message: 'banco' } }));
    }
    if (scenario === 'e401') {
      res.writeHead(401, { 'content-type': 'application/json', 'request-id': 'req_b01b' });
      return res.end(JSON.stringify({ type: 'error', error: { type: 'authentication_error', message: 'Invalid bearer token' } }));
    }
    res.writeHead(200, { 'content-type': 'text/event-stream', 'request-id': 'req_b01b' });
    const ev = (e, d) => res.write(`event: ${e}\ndata: ${JSON.stringify(d)}\n\n`);
    ev('message_start', { type: 'message_start', message: { id: 'msg_b01b', type: 'message', role: 'assistant', model, content: [], stop_reason: null, usage: { input_tokens: 10, output_tokens: 1 } } });
    ev('content_block_start', { type: 'content_block_start', index: 0, content_block: { type: 'text', text: '' } });
    ev('content_block_delta', { type: 'content_block_delta', index: 0, delta: { type: 'text_delta', text: 'OK' } });
    ev('content_block_stop', { type: 'content_block_stop', index: 0 });
    ev('message_delta', { type: 'message_delta', delta: { stop_reason: 'end_turn', stop_sequence: null }, usage: { output_tokens: 1 } });
    ev('message_stop', { type: 'message_stop' });
    res.end();
  });
}).listen(+port, '127.0.0.1');

const proxy = http.createServer((req, res) => { log({ kind: 'proxy-http', target: req.url }); res.writeHead(403); res.end(); });
proxy.on('connect', (req, sock) => { sock.on('error', () => { }); log({ kind: 'proxy-connect', target: req.url }); sock.end('HTTP/1.1 403 Forbidden\r\n\r\n'); });
proxy.listen(+proxyPort, '127.0.0.1');
