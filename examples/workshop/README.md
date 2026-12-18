# The Workshop

The Workshop is the first program of TclOS: a person asks a model for a program, grants its services, and runs it. It runs on a desktop with ztk too. The plan is in `docs/dev/tclos-ai.md` of ztcl, and the services are in [services.md](services.md), a copy of `src/uk/services.md` of ztcl.

## Parts

| File | What it does |
|---|---|
| `lib/proto.tcl` | The system prompt, and the parse of an answer: one `json` block with the manifest, and one `tcl` block with `main.tcl`. |
| `lib/store.tcl` | The settings and the programs: in a folder of the host on a desktop, in `tclos::store` on TclOS. Each version of a program is a folder `vN`. |
| `lib/ai.tcl` | A stub of `ztcl::ai::send` and `ztcl::ai::stream`, until that package is in ztcl. |
| `lib/runner.tcl` | The run of a version in a safe child with only the granted services, and the keep of a version that runs 10 seconds with no error. |
| `main.tcl` | The window: the setup, the conversation, the grant of services, the list of programs (run, pin to home, start at boot, code, delete), the code, and the run of a program in a frame. Its look is in `workshop.css`. |
| `lib/session.tcl` | The conversation: an error of a parse or of a run goes back to the model with its stack, at most 3 times. |

## Rules

- A child interpreter is safe. `display` gives it Tk in a frame of the Workshop. `store` gives it `open`, `glob`, and `file` inside the folder of the program. A service that the user did not grant fails with `SVC DENIED`; a service that the device does not have fails with `SVC UNAVAILABLE`.
- The key of the API is in the settings file, with the mode 0600. It goes to the client of the model only, never to the screen, a log, or a message to the model.
- The settings have no default model: the user gives the name of the model at the first run.

## Run

```sh
ztk --allow interp,file,channels,event,package,clock,env examples/workshop/main.tcl ?-dir FOLDER?
```

The data is in FOLDER, else in `~/.local/share/tclos-workshop`.

## Tests

```sh
ztk --headless --allow interp,file,channels,event,package,clock tests/workshop.tcl
```

```sh
ztk --headless --allow interp,file,channels,event,package,clock,env tests/workshop-ui.tcl
```

Each test uses a fake model, and prints `all passed`.
