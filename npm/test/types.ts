// Checks the types of the package with tsc. run.mjs puts the name of
// the package in place of the name below.
import * as ztk from "{{name}}";
import type { App, EvalResult, MountOptions } from "{{name}}";

const options: MountOptions = { script: "button .b -text Hi; pack .b", theme: "dark", size: "fill", renderer: "auto" };
const el = document.createElement("div");
const app: App = await ztk.mount(el, options);
const r: EvalResult = app.eval("winfo children .");
const label: string = app.tcl.label(".foo", "-text", "Hello World");
const version: string = app.tcl.package.require("Tk");
const waited: Promise<string> = app.tcl.tkwait("window", ".foo");
const global: Promise<string> = app.tcl["::tkwait"]("window", ".foo");
const asked: Promise<string> = app.call("tk_messageBox", "-message", "Hello");
const called: string = app.call("bind", ".foo", "<1>", [(x: string) => x.length, "%x"]);
const later: Promise<string> = app.callAsync("ask", 1, true, [2, "three"]);
const failure: ztk.TclError = new ztk.TclError("message");
app.resize(400, 300);
app.setTheme("light");
const name: "webgl2" | "cpu" = app.renderer;
app.destroy();
const fixed: App = await ztk.mount(el, { size: [320, 200], files: { "a.css": "" }, module: await ztk.compileModule(ztk.wasmURL()) });
const low: App = await ztk.start(document.createElement("canvas"), { dark: true, width: 100, height: 100 });
export { r, name, fixed, low, label, version, waited, global, asked, called, later, failure };
