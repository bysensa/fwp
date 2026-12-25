import 'monaco-editor/esm/vs/editor/edcore.main.js';
import * as monaco from 'monaco-editor/esm/vs/editor/editor.api.js';
import 'monaco-editor/esm/vs/basic-languages/dart/dart.contribution.js';
import './editor.css';
import { Tabs, notice } from './tabs';
import { diagnostics, providers } from './lsp';

self.MonacoEnvironment = { getWorker: () => new Worker('/editor.worker.js', { type: 'module' }) };
for (const dark of [true, false]) {
  monaco.editor.defineTheme(dark ? 'fwp-dark' : 'fwp-light', {
    base: dark ? 'vs-dark' : 'vs',
    inherit: true,
    rules: [
      { token: 'class', foreground: dark ? '67e8cc' : '007665' },
      { token: 'type', foreground: dark ? '67e8cc' : '007665' },
      { token: 'keyword', foreground: dark ? 'ceacff' : '8247a7' },
      { token: 'string', foreground: dark ? 'ebbb8c' : 'a34d12' },
      { token: 'function', foreground: dark ? '91caff' : '005da7' },
      { token: 'method', foreground: dark ? '91caff' : '005da7' },
    ],
    colors: {
      'editor.background': dark ? '#191e24' : '#ffffff',
      'editor.foreground': dark ? '#e9eef2' : '#18252e',
      'editorLineNumber.foreground': dark ? '#85939e' : '#758794',
      'editorCursor.foreground': dark ? '#67e8cc' : '#007665',
      'editor.lineHighlightBackground': dark ? '#232c34' : '#f3f8f8',
      'editor.selectionBackground': dark ? '#275349' : '#cdf0e9',
    },
  });
}
const editor = monaco.editor.create(document.querySelector('#editor')!, {
  model: null,
  automaticLayout: true,
  tabSize: 2,
  insertSpaces: true,
  minimap: { enabled: false },
  lineNumbersMinChars: 3,
  fontSize: 14,
  lineHeight: 22,
  fontFamily: 'Menlo, Consolas, monospace',
  padding: { top: 12, bottom: 12 },
  scrollBeyondLastLine: false,
  // Monaco 0.55 cancels a pending occurrence timer when switching files.
  // Dart colors still come from the tokenizer and semantic tokens.
  occurrencesHighlight: 'off',
  wordBasedSuggestions: 'off',
  fixedOverflowWidgets: true,
  stickyScroll: { enabled: false },
  'semanticHighlighting.enabled': true,
  gotoLocation: { multipleDefinitions: 'goto' },
  ariaLabel: 'Dart source',
});

let socket: WebSocket;
let nextId = 0;
const pending = new Map<number, { resolve: (v: any) => void; reject: (err: unknown) => void }>();
const tabs = new Tabs(
  editor,
  (method, params = {}) =>
    new Promise((resolve, reject) => {
      if (socket.readyState !== WebSocket.OPEN)
        return reject(new Error('Editor disconnected. Reopen the editor to reconnect.'));
      const id = ++nextId;
      pending.set(id, { resolve, reject });
      socket.send(JSON.stringify({ id, method, params }));
    }),
);

let ready = false;
let lastRequest = 0;
type FrameState = {
  visible: boolean;
  dark: boolean;
  token: string;
  request: number;
  source?: string;
  line?: number;
};
let state: FrameState;
const offline = document.getElementById('offline')!;
offline.querySelector('button')!.onclick = () => location.reload();
async function sync() {
  if (!ready || !state.visible) return;
  editor.layout();
  if (state.request !== lastRequest) {
    lastRequest = state.request;
    if (state.source) await tabs.open({ source: state.source }, state.line);
    else tabs.select(tabs.active);
  }
  editor.focus();
}

async function restore() {
  const snapshot = await tabs.request('restore');
  providers(tabs, snapshot.legend);
  for (const doc of snapshot.documents) tabs.update(doc);
  const active = snapshot.active && tabs.items.get(monaco.Uri.parse(snapshot.active).toString());
  tabs.select(active ?? tabs.items.values().next().value);
  if (tabs.active && state.request === 1) lastRequest = 1;
  for (const [uri, items] of Object.entries(snapshot.diagnostics))
    diagnostics(tabs, { uri, diagnostics: items });
  ready = true;
  await sync();
}

window.addEventListener('message', (e) => {
  if (e.source !== window.parent || e.origin !== document.documentElement.dataset.origin || !e.data?.token)
    return;
  const previous = state;
  state = e.data;
  if (previous?.dark !== state.dark) {
    document.documentElement.classList.toggle('dark', state.dark);
    monaco.editor.setTheme(state.dark ? 'fwp-dark' : 'fwp-light');
  }
  if (socket) {
    if (!state.visible) (document.activeElement as HTMLElement)?.blur();
    else if (!previous.visible || previous.request !== state.request) sync().catch(notice);
    return;
  }
  socket = new WebSocket('ws://' + location.host + '/ws');
  socket.onopen = () => {
    socket.send(state.token);
    restore().catch((error) => {
      notice(error);
      if (!ready) offline.hidden = false;
    });
  };
  socket.onmessage = (event) => {
    const msg = JSON.parse(event.data);
    if (msg.event === 'actionError') notice(msg.data);
    else if (msg.event === 'document') tabs.update(msg.data);
    else if (msg.event === 'status') tabs.status(msg.data);
    else if (msg.event === 'diagnostics') diagnostics(tabs, msg.data);
    else {
      const callback = pending.get(msg.id);
      if (!callback) return;
      pending.delete(msg.id);
      if (msg.error) callback.reject(new Error(msg.error));
      else callback.resolve(msg.result);
    }
  };
  socket.onclose = () => {
    ready = false;
    for (const entry of pending.values()) entry.reject(new Error('Editor disconnected.'));
    pending.clear();
    editor.updateOptions({ readOnly: true });
    offline.hidden = false;
  };
});

window.addEventListener(
  'keydown',
  (e) => {
    if (document.querySelector('dialog')!.open || !state?.visible) return;
    const mod = e.ctrlKey || e.metaKey;
    if (mod && e.code === 'KeyS') {
      e.preventDefault();
      e.stopPropagation();
      tabs.save(e.shiftKey).catch(notice);
    } else if (
      (mod && e.code === 'Period') ||
      e.code === 'F12' ||
      (mod && e.code === 'Space') ||
      (e.shiftKey && e.altKey && e.code === 'KeyF')
    ) {
      e.preventDefault();
      e.stopPropagation();
      const id =
        e.code === 'Period'
          ? 'quickFix'
          : e.code === 'F12'
            ? 'revealDefinition'
            : e.code === 'Space'
              ? 'triggerSuggest'
              : 'formatDocument';
      editor.trigger('fwp', 'editor.action.' + id, {});
    }
  },
  true,
);
