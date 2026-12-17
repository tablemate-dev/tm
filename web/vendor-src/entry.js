// Entry point of the vendored CodeMirror bundle: only what the playground's editor uses.
export { EditorState, StateField, StateEffect, RangeSetBuilder } from "@codemirror/state";
export { EditorView, Decoration, ViewPlugin, WidgetType, keymap, lineNumbers, drawSelection, highlightActiveLine, placeholder } from "@codemirror/view";
export { StreamLanguage, syntaxHighlighting, bracketMatching } from "@codemirror/language";
export { classHighlighter } from "@lezer/highlight";
export { defaultKeymap, history, historyKeymap, indentWithTab, undo, redo, undoDepth, redoDepth } from "@codemirror/commands";
