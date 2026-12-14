import {parseSession, nextPending, terminalsToFlag, seenIn} from '../extension/nebula-shell@nebula-os/claude-sessions.js';
const eq = (a, b, m) => { if (JSON.stringify(a) !== JSON.stringify(b)) throw new Error(`${m}: ${JSON.stringify(a)} != ${JSON.stringify(b)}`); };
const file = o => JSON.stringify({kind: 'interactive', entrypoint: 'cli', sessionId: 's', name: 'N', status: 'busy', ...o});

eq(parseSession(file({})), {id: 's', name: 'N', busy: true}, 'trabajando');
eq(parseSession(file({status: 'shell'})).busy, false, 'libre con un comando de fondo');
eq(parseSession(file({entrypoint: 'sdk'})), null, 'no es una terminal');
eq(parseSession('{"kind":'), null, 'a medio escribir');

const m = (...l) => new Map(l.map(([id, busy]) => [id, {id, name: `n-${id}`, busy}]));
const ids = p => [...p.keys()];
eq(ids(nextPending(new Map(), m(['a', true], ['b', false]), m(['a', false], ['b', false]))), ['a'], 'termino a');
eq(ids(nextPending(new Map(), m(), m(['a', false]))), [], 'sesion que arranca libre');
const p = new Map([['a', 'n-a']]);
eq(ids(nextPending(p, m(['a', false]), m(['a', false]))), ['a'], 'sigue esperando');
eq(ids(nextPending(p, m(['a', false]), m(['a', true]))), [], 'volvio a trabajar');
eq(ids(nextPending(p, m(['a', false]), m())), [], 'se cerro');

eq([...terminalsToFlag(['x', '✳ n-a'], p)], [1], 'la que lo muestra');
eq([...terminalsToFlag(['x', 'y'], p)], [0, 1], 'pestaña de atras: todas');
eq([...terminalsToFlag(['x'], new Map())], [], 'nada pendiente');
eq(seenIn('✳ n-a', p), ['a'], 'a la vista');
eq(seenIn('✳ otra', p), [], 'no a la vista');
print('CLAUDE_SESSIONS_OK');
