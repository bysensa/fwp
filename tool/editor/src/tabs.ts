import * as monaco from 'monaco-editor/esm/vs/editor/editor.api.js';

type DocumentData = {
  uri: string;
  version: number;
  content: string;
  saved: string;
  conflict: boolean;
  readOnly: boolean;
};
type Tab = Omit<DocumentData, 'content'> & {
  model: monaco.editor.ITextModel;
  state?: monaco.editor.ICodeEditorViewState;
  element: HTMLElement;
  close: HTMLButtonElement;
  label: HTMLElement;
};
export type Request = (method: string, params?: object) => Promise<any>;
const byId = (id: string) => document.getElementById(id)!;
const save = byId('save') as HTMLButtonElement;
const dialog = document.querySelector('dialog')!;
const fileName = (tab: Tab) => tab.model.uri.path.split('/').pop()!;
const dirty = (tab: Tab) => tab.model.getValue() !== tab.saved;

let timer: number;
export function notice(error: unknown) {
  const box = byId('notice');
  box.textContent = String(error);
  box.hidden = false;
  clearTimeout(timer);
  timer = window.setTimeout(() => (box.hidden = true), 4800);
}

function ask(text: string, button: string, discard = false): Promise<string> {
  const confirm = dialog.querySelector<HTMLButtonElement>('[value=confirm]')!;
  confirm.textContent = button;
  dialog.querySelector<HTMLButtonElement>('[value=discard]')!.hidden = !discard;
  byId('question').textContent = text;
  dialog.returnValue = 'cancel';
  dialog.showModal();
  return new Promise((resolve) =>
    dialog.addEventListener('close', () => resolve(dialog.returnValue), { once: true }),
  );
}

export class Tabs {
  readonly items = new Map<string, Tab>();
  active?: Tab;
  private syncing = false;

  constructor(
    readonly editor: monaco.editor.IStandaloneCodeEditor,
    readonly request: Request,
  ) {
    save.onclick = () => this.save().catch(notice);
    byId('reload').onclick = () => this.conflict('reload').catch(notice);
    byId('overwrite').onclick = () => this.conflict('overwrite').catch(notice);
    byId('issues').onclick = () => editor.trigger('fwp', 'editor.action.marker.next', {});
    editor.onDidChangeCursorPosition(() => this.cursor());
    monaco.editor.onDidChangeMarkers(() => this.issues());
    monaco.editor.registerEditorOpener({
      openCodeEditor: async (_, uri, target) => {
        await this.open(
          { uri: uri.toString() },
          target && ('startLineNumber' in target ? target.startLineNumber : target.lineNumber),
          target && ('startColumn' in target ? target.startColumn : target.column),
        );
        return true;
      },
    });
  }

  forModel(model: monaco.editor.ITextModel) {
    return this.items.get(model.uri.toString());
  }

  private cursor() {
    const pos = this.editor.getPosition();
    byId('cursor').textContent = pos ? 'Ln ' + pos.lineNumber + ', Col ' + pos.column : '';
  }

  private issues() {
    const markers = monaco.editor.getModelMarkers({ owner: 'dart', resource: this.active?.model.uri });
    const count = (level: number) => markers.filter((m) => m.severity === level).length;
    byId('issues').textContent = this.active ? '⊗ ' + count(8) + '  ⚠ ' + count(4) : '';
  }

  private refresh(tab: Tab) {
    const changed = dirty(tab);
    tab.close.classList.toggle('dirty', changed);
    tab.close.textContent = changed ? '●' : '×';
    if (this.active !== tab) return;
    save.disabled = tab.readOnly || !changed;
    byId('conflict').hidden = !tab.conflict;
    byId('access').textContent = tab.readOnly ? 'Read only' : changed ? 'Modified' : '';
  }

  private labels() {
    const files = [...this.items.values()];
    for (const tab of files) {
      const parts = tab.model.uri.path.split('/');
      let depth = 1;
      while (
        depth < parts.length &&
        files.some(
          (other) =>
            other !== tab &&
            other.model.uri.path.split('/').slice(-depth).join('/') === parts.slice(-depth).join('/'),
        )
      )
        depth++;
      tab.label.textContent = parts.slice(-depth).join('/');
    }
  }

  update(doc: DocumentData) {
    const key = monaco.Uri.parse(doc.uri);
    const existing = this.items.get(key.toString());
    if (existing) {
      if (doc.version < existing.version) return existing;
      existing.saved = doc.saved;
      existing.conflict = doc.conflict;
      existing.version = doc.version;
      const model = existing.model;
      if (doc.content !== model.getValue()) {
        this.syncing = true;
        try {
          model.pushStackElement();
          model.pushEditOperations(
            [],
            [{ range: model.getFullModelRange(), text: doc.content }],
            () => null,
          );
          model.pushStackElement();
        } finally {
          this.syncing = false;
        }
      }
      this.refresh(existing);
      return existing;
    }
    const model = monaco.editor.createModel(doc.content, 'dart', key);
    const element = document.createElement('div');
    element.className = 'tab';
    element.setAttribute('role', 'tab');
    element.tabIndex = 0;
    element.title = key.path;
    element.innerHTML = doc.readOnly
      ? '<svg width="14" height="14" viewBox="0 0 16 16" stroke="currentColor" fill="none" stroke-width="1.5"><rect x="3" y="7" width="10" height="8" rx="2"/><path d="M5 7V5a3 3 0 0 1 6 0v2"/></svg>'
      : '<svg width="14" height="14" viewBox="0 0 16 16" stroke="currentColor" fill="none" stroke-width="1.6"><path d="m6 4-4 4 4 4m4-8 4 4-4 4"/></svg>';
    const label = document.createElement('span');
    const close = document.createElement('button');
    const { content, ...data } = doc;
    const tab: Tab = { ...data, model, element, close, label };
    close.title = 'Close ' + fileName(tab);
    close.setAttribute('aria-label', close.title);
    element.append(label, close);
    close.onclick = (e) => {
      e.stopPropagation();
      this.close(tab).catch(notice);
    };
    element.onclick = () => this.select(tab);
    element.onkeydown = (e) => {
      if (e.key === 'Enter' && e.target === element) this.select(tab);
    };
    byId('tabs').append(element);
    this.items.set(key.toString(), tab);
    this.labels();
    this.refresh(tab);
    model.onDidChangeContent(() => {
      if (this.syncing || tab.readOnly) return;
      this.refresh(tab);
      this.request('change', { uri: tab.uri, version: ++tab.version, content: model.getValue() }).catch(
        notice,
      );
    });
    return tab;
  }

  status(data: Pick<DocumentData, 'uri' | 'saved' | 'conflict'>) {
    const tab = this.items.get(monaco.Uri.parse(data.uri).toString());
    if (!tab) return;
    tab.saved = data.saved;
    tab.conflict = data.conflict;
    this.refresh(tab);
  }

  select(tab?: Tab) {
    if (tab && tab === this.active) {
      this.editor.focus();
      return;
    }
    if (this.active && this.active !== tab) {
      this.active.state = this.editor.saveViewState() ?? undefined;
      this.active.element.setAttribute('aria-selected', 'false');
    }
    this.active = tab;
    // Monaco initializes Code Actions when the model changes, using the current read-only option.
    const readOnly = !tab || tab.readOnly || !byId('offline').hidden;
    this.editor.updateOptions({ readOnly, domReadOnly: readOnly });
    this.editor.setModel(tab?.model ?? null);
    byId('empty').hidden = !!tab;
    byId('empty').textContent = 'Select a preview to open its source';
    byId('path').textContent = tab?.model.uri.path.replace(/^.*\/lib\//, 'lib/') ?? '';
    byId('path').title = tab?.model.uri.path ?? '';
    byId('access').textContent = '';
    byId('conflict').hidden = true;
    save.disabled = true;
    if (tab) {
      tab.element.setAttribute('aria-selected', 'true');
      tab.element.scrollIntoView({ block: 'nearest', inline: 'nearest' });
      if (tab.state) this.editor.restoreViewState(tab.state);
      this.refresh(tab);
      this.request('activate', { uri: tab.uri }).catch(notice);
      this.editor.focus();
    }
    this.issues();
    this.cursor();
  }

  async open(file: { source?: string; uri?: string }, line?: number, column = 1) {
    const doc = await this.request('open', file);
    this.select(this.update(doc));
    if (line) {
      this.editor.setPosition({ lineNumber: line, column });
      this.editor.revealLineInCenter(line);
    }
  }

  async save(all = false) {
    const tab = this.active;
    if (all) await this.request('saveAll');
    else if (tab && !tab.readOnly && dirty(tab)) {
      if (tab.conflict) return this.conflict('overwrite');
      await this.request('save', { uri: tab.uri, version: tab.version });
    }
    this.editor.focus();
  }

  private async conflict(method: 'overwrite' | 'reload') {
    const tab = this.active!;
    const overwrite = method === 'overwrite';
    const prompt = overwrite ? 'Overwrite the changes on disk?' : 'Discard the draft and reload from disk?';
    if ((await ask(prompt, overwrite ? 'Overwrite' : 'Reload')) !== 'confirm') return;
    await this.request(method, { uri: tab.uri, version: tab.version });
  }

  private async close(tab: Tab) {
    if (dirty(tab)) {
      const action = await ask('Save changes to ' + fileName(tab) + '?', 'Save', true);
      if (action === 'cancel') return;
      if (action === 'confirm') {
        await this.request('save', { uri: tab.uri, version: tab.version });
        if (dirty(tab)) return;
      }
    }
    const order = [...this.items.values()];
    const index = order.indexOf(tab);
    await this.request('close', { uri: tab.uri, version: tab.version });
    this.items.delete(tab.model.uri.toString());
    if (this.active === tab) this.select(order[index + 1] ?? order[index - 1]);
    tab.element.remove();
    tab.model.dispose();
    this.labels();
  }
}
