// Types of ztk.js: Tk widgets in a browser, drawn by ztk.wasm.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause

/** A renderer. "auto" selects the first one that the browser has, in the order of {@link renderers}. */
export type Renderer = "auto" | "webgpu" | "webgl2" | "cpu";

/** The color scheme of the app. "auto" follows `prefers-color-scheme` of the page. */
export type Theme = "auto" | "light" | "dark";

/**
 * The size of the window of the script, in logical pixels.
 *
 * - "auto": the size of the element at the start. Then the window gets
 *   the size of its widgets, as a Tk toplevel does.
 * - "fill": the window follows the size of the element. Give the element a size.
 * - `[width, height]` or `{ width, height }`: a fixed logical size. The
 *   canvas shows the window at the CSS size that the page gives it.
 */
export type Size = "auto" | "fill" | [number, number] | { width: number; height: number };

/** The result of one `eval`. */
export interface EvalResult {
  /** True when the script ended with no error. */
  ok: boolean;
  /** The value of the script, or the error message when `ok` is false. */
  result: string;
}

/** The options of {@link mount}. */
export interface MountOptions {
  /** Tcl text with Tk commands. It runs after `files` are added. */
  script?: string;
  /** Files by name for `ztk::style load`, for example `{ "app.css": text }`. */
  files?: Record<string, string>;
  /** The color scheme. The default is "auto". */
  theme?: Theme;
  /** The size of the window. The default is "auto". */
  size?: Size;
  /** The renderer. The default is "auto": WebGPU, else WebGL 2, else the CPU renderer. */
  renderer?: Renderer;
  /** The device pixels in one logical pixel. The default is `devicePixelRatio`. */
  scale?: number;
  /** A module from {@link compileModule}, so that many apps compile `ztk.wasm` one time. */
  module?: WebAssembly.Module;
  /** The URL of `ztk.wasm`. The default is {@link wasmURL}. */
  wasm?: string | URL;
  /** The folder of the font files ({@link FONT_FILES}). The default is `fonts/` next to `ztk.wasm`. */
  fonts?: string | URL;
  /** Gets the text of `puts` and the error messages. The default is `console.log`. */
  log?: (text: string) => void;
}

/** The options of {@link start}. */
export interface StartOptions {
  module?: WebAssembly.Module;
  wasm?: string | URL;
  fonts?: string | URL;
  renderer?: Renderer;
  /** True for dark, false for light, undefined for the color scheme of the page. */
  dark?: boolean;
  /** A fixed logical width. Give it with `height`. */
  width?: number;
  /** A fixed logical height. Give it with `width`. */
  height?: number;
  scale?: number;
  log?: (text: string) => void;
}

/**
 * An argument of a call: a string, a number, a bigint, or a boolean is
 * one word, an array is a Tcl list, and a function is a callback. A
 * callback gets its arguments as strings.
 */
export type Word = string | number | bigint | boolean | ((...args: string[]) => unknown) | Word[];

type WaitName =
  | "tkwait" | "vwait" | "tk_messageBox" | "tk_dialog" | "tk_chooseColor"
  | "tk_getOpenFile" | "tk_getSaveFile" | "tk_chooseDirectory";

/** The commands that wait for an event or for an answer. A call of one gives a promise. */
export type WaitCommand = WaitName | `::${WaitName}`;

/** Commands of Tcl as methods, and their subcommands as properties. */
export interface Commands<R> {
  (...args: Word[]): R;
  readonly [name: string]: Commands<R>;
}

/** The type of {@link App.tcl}. */
export type AppCommands = { readonly [name in WaitCommand]: Commands<Promise<string>> } & { readonly [name: string]: Commands<string> };

/** The error of a call: the message, the `-errorcode`, and the `-errorinfo`. */
export class TclError extends Error {
  constructor(message: string, code?: string, info?: string);
  readonly code: string;
  readonly info: string;
}

/** A running ztk app on a canvas. */
export interface App {
  /** Runs Tcl text in the interpreter of the app. The next frame shows the change. */
  eval(script: string): EvalResult;
  /**
   * Runs Tcl text in a call that can suspend: a `vwait` or a dialog of the
   * script waits for its answer, and the promise resolves when the script
   * ends. It needs the JavaScript Promise Integration of the browser, and
   * else it is `eval`.
   */
  evalAsync(script: string): Promise<EvalResult>;
  /**
   * Runs one command with each argument as one word, and gives its result.
   * No argument is script text. An error throws a {@link TclError}. A
   * command that waits ({@link WaitCommand}) gives a promise.
   * @example app.call("label", ".foo", "-text", "Hello World");
   */
  call(name: WaitCommand, ...args: Word[]): Promise<string>;
  call(name: string, ...args: Word[]): string;
  /**
   * `call` in a call that can suspend, for a command that waits, such as
   * a proc that opens a dialog. It needs the JavaScript Promise
   * Integration of the browser, and else it rejects.
   */
  callAsync(name: string, ...args: Word[]): Promise<string>;
  /**
   * The commands as methods: `tcl.NAME(...args)` calls `NAME`, and
   * `tcl.NAME.SUB(...args)` calls `NAME SUB`.
   * @example app.tcl.button(".b", "-text", "Close", "-command", () => app.destroy());
   */
  readonly tcl: AppCommands;
  /** Adds a file by name for `ztk::style load`. */
  addFile(name: string, text: string): boolean;
  /** Gives the window of the script a new logical size. */
  resize(width: number, height: number): void;
  /** Sets the color scheme. */
  setTheme(theme: Theme): void;
  /**
   * Stops the frame loop, removes the event listeners and the elements
   * that the app added, and frees the renderer. Drop the object after this call.
   */
  destroy(): void;
  /** Runs the events and draws one frame now, at the time `ms`. Returns the count of quads, or -1 when no frame was drawn. */
  frame(ms: number): number;
  /**
   * `frame` in a call that can suspend, so a dialog of a binding waits
   * for its answer. It gives -1 at once while another call of the app waits.
   */
  frameAsync(ms: number): Promise<number>;
  /** True while a call of the app waits, for example for the answer of a dialog. */
  readonly waiting: boolean;
  /** The canvas of the app. */
  readonly canvas: HTMLCanvasElement;
  /** The renderer in use. */
  readonly renderer: "webgl2" | "cpu";
  /** The hidden elements with ARIA roles that follow the widgets. */
  readonly tree: HTMLDivElement;
  /** Aborts when the app is destroyed. */
  readonly signal: AbortSignal;
  /** The exports of the WebAssembly instance, for tests and tools. */
  readonly exports: WebAssembly.Exports;
}

/**
 * Mounts a ztk app on an element.
 * @param el A canvas, or an element that gets a new canvas.
 * @returns The app, after the script ran and the first frame is drawn.
 * A script error destroys the app and rejects with the error message,
 * and the error has the field `result`.
 *
 * @example
 * const app = await mount(document.getElementById("app"), {
 *   script: "button .b -text Hello; pack .b",
 * });
 * app.eval(".b configure -text Bye");
 * app.destroy();
 */
export function mount(el: HTMLElement, options?: MountOptions): Promise<App>;

/** Starts ztk.wasm on a canvas. {@link mount} is the API for a page. */
export function start(canvas: HTMLCanvasElement, options?: StartOptions): Promise<App>;

/** Compiles `ztk.wasm` one time for each URL. The default is {@link wasmURL}. */
export function compileModule(url?: string | URL): Promise<WebAssembly.Module>;

/** The URL of the `ztk.wasm` file next to `ztk.js`. */
export function wasmURL(): URL;

/** The font files that `ztk.wasm` needs, in the order of its slots. `ztk.wasm` has no font of its own. */
export const FONT_FILES: readonly string[];

/** The URLs of the font files next to `ztk.js`. */
export function fontURLs(): URL[];

/** The bytes of a font file, read one time for each URL. */
export function fontBytes(url: string | URL): Promise<Uint8Array>;

/** The renderers of this version, in the order of "auto". */
export const renderers: readonly ("webgl2" | "cpu")[];
