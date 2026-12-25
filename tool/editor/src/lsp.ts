import * as m from 'monaco-editor/esm/vs/editor/editor.api.js';
import { Tabs, notice } from './tabs';

type Model = m.editor.ITextModel;
const point = (p: m.IPosition) => ({ line: p.lineNumber - 1, character: p.column - 1 });
const range = (r: any) =>
  new m.Range(r.start.line + 1, r.start.character + 1, r.end.line + 1, r.end.character + 1);
const location = (r: m.Range) => ({ start: point(r.getStartPosition()), end: point(r.getEndPosition()) });
const edit = (e: any) => ({ range: range(e.range), text: e.newText });
const markdown = (v: any) => ({ value: typeof v === 'string' ? v : (v?.value ?? ''), isTrusted: false });

export function diagnostics(tabs: Tabs, data: any) {
  const tab = tabs.items.get(m.Uri.parse(data.uri).toString());
  if (!tab || (data.version != null && data.version !== tab.version)) return;
  m.editor.setModelMarkers(
    tab.model,
    'dart',
    data.diagnostics.map((d: any) => ({
      ...range(d.range),
      message: d.message,
      source: d.source,
      code: String(d.code ?? ''),
      severity: [0, 8, 4, 2, 1][d.severity] ?? 2,
    })),
  );
}

const K = m.languages.CompletionItemKind;
const kinds = [
  K.Text,
  K.Text,
  K.Method,
  K.Function,
  K.Constructor,
  K.Field,
  K.Variable,
  K.Class,
  K.Interface,
  K.Module,
  K.Property,
  K.Unit,
  K.Value,
  K.Enum,
  K.Keyword,
  K.Snippet,
  K.Color,
  K.File,
  K.Reference,
  K.Folder,
  K.EnumMember,
  K.Constant,
  K.Struct,
  K.Event,
  K.Operator,
  K.TypeParameter,
];

function suggestion(item: any, fallback: m.IRange) {
  const e = item.textEdit;
  return {
    label: item.label,
    kind: kinds[item.kind] ?? K.Text,
    detail: item.detail,
    documentation: markdown(item.documentation),
    sortText: item.sortText,
    filterText: item.filterText,
    insertText: e?.newText ?? item.insertText ?? item.label,
    insertTextRules:
      item.insertTextFormat === 2 ? m.languages.CompletionItemInsertTextRule.InsertAsSnippet : 0,
    range: e?.range
      ? range(e.range)
      : e?.insert
        ? { insert: range(e.insert), replace: range(e.replace) }
        : fallback,
    additionalTextEdits: item.additionalTextEdits?.map(edit),
  };
}

export function providers(tabs: Tabs, legend: m.languages.SemanticTokensLegend) {
  async function query(model: Model, method: string, params: object = {}) {
    const tab = tabs.forModel(model);
    if (!tab) return;
    const version = tab.version;
    try {
      const result = await tabs.request(method, { ...params, uri: tab.uri, version });
      if (!model.isDisposed() && tab.version === version) return result;
    } catch (e) {
      if (!model.isDisposed() && tab.version === version && !String(e).includes('modified')) notice(e);
    }
  }

  m.languages.registerHoverProvider('dart', {
    async provideHover(model, pos) {
      const result = await query(model, 'textDocument/hover', { position: point(pos) });
      if (!result) return null;
      return {
        contents: [result.contents].flat().map(markdown),
        range: result.range && range(result.range),
      };
    },
  });
  m.languages.registerDefinitionProvider('dart', {
    async provideDefinition(model, pos) {
      const result = await query(model, 'textDocument/definition', { position: point(pos) });
      if (!result) return [];
      return [result].flat().map((l) => ({
        uri: m.Uri.parse(l.uri ?? l.targetUri),
        range: range(l.range ?? l.targetSelectionRange),
      }));
    },
  });
  if (legend)
    m.languages.registerDocumentSemanticTokensProvider('dart', {
      getLegend: () => legend,
      async provideDocumentSemanticTokens(model) {
        const tokens = await query(model, 'textDocument/semanticTokens/full');
        return tokens ? { data: Uint32Array.from(tokens.data) } : null;
      },
      releaseDocumentSemanticTokens() {},
    });
  m.languages.registerCompletionItemProvider('dart', {
    triggerCharacters: ['.', ':', "'", '/', '@', '{', '('],
    async provideCompletionItems(model, pos, context) {
      if (tabs.forModel(model)?.readOnly) return;
      const word = model.getWordUntilPosition(pos);
      const fallback = new m.Range(pos.lineNumber, word.startColumn, pos.lineNumber, word.endColumn);
      const result = await query(model, 'textDocument/completion', {
        position: point(pos),
        context: { triggerKind: context.triggerKind + 1, triggerCharacter: context.triggerCharacter },
      });
      if (!result) return;
      return {
        incomplete: !!result.isIncomplete,
        suggestions: (result.items ?? result).map((item: any) => ({
          ...suggestion(item, fallback),
          item,
          model,
          fallback,
          version: model.getVersionId(),
        })),
      };
    },
    async resolveCompletionItem(entry: any) {
      const { item, model, fallback, version } = entry;
      if (item.data == null || model.getVersionId() !== version) return entry;
      const result = await query(model, 'completionItem/resolve', { item });
      return result ? Object.assign(entry, suggestion({ ...item, ...result }, fallback)) : entry;
    },
  });
  m.languages.registerDocumentFormattingEditProvider('dart', {
    async provideDocumentFormattingEdits(model, options) {
      if (tabs.forModel(model)?.readOnly) return;
      const edits = await query(model, 'textDocument/formatting', { options });
      return edits?.map(edit);
    },
  });
  m.editor.registerCommand('fwp.applyAction', async (_, params) => {
    try {
      await tabs.request('applyAction', params);
    } catch (e) {
      notice(e);
    }
  });
  m.languages.registerCodeActionProvider('dart', {
    async provideCodeActions(model, r, context) {
      const tab = tabs.forModel(model);
      if (!tab || tab.readOnly) return;
      const result = await query(model, 'textDocument/codeAction', {
        range: location(m.Range.lift(r)),
        only: context.only,
      });
      if (!result) return;
      return {
        actions: result.map((a: any) => ({
          title: a.title,
          kind: a.kind,
          isPreferred: a.isPreferred,
          command: {
            id: 'fwp.applyAction',
            title: a.title,
            arguments: [{ uri: tab.uri, version: tab.version, id: a.id }],
          },
        })),
        dispose() {
          if (result.length)
            tabs
              .request('releaseActions', { uri: tab.uri, ids: result.map((a: any) => a.id) })
              .catch(() => {});
        },
      };
    },
  });
}
