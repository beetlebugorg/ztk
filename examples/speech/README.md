# Dictation

Speech to text with `ztcl::speech` in a ztk window. The model runs on
this computer, and what you say does not leave it.

![The main screen in the light scheme during a dictation](../../docs/site/shots/example-speech-light.png)

Run it from this folder:

```sh
ztk --allow audio,mic,socket --net 'allow=huggingface.co:443,*.hf.co:443' main.tcl
```

`audio` and `mic` open the microphone. `socket` and the network policy
let the first run download a model from Hugging Face. After that the
model loads from the cache, and the app needs no network.

## The first run

![The model step: cards with the size, the speed, and the accuracy](../../docs/site/shots/example-speech-setup.png)

1. **Model.** A card for each model of `ztcl::speech models`, with its
   size, its speed, its accuracy, and its languages. The search field
   and the chips All, Downloaded, and Small filter the list. Whisper
   Base is a good first choice. Cohere Transcribe 2 nano gives
   punctuation and capitals, and is the best for live text.
2. **Download.** `ztcl::speech fetch` puts the model in the cache, with
   a bar, the speed, and the time left. Cancel keeps the part that came
   in, and the next download goes on from there. A model in the cache
   skips this step.
3. **Microphone.** The bars move with the sound of the input, and the
   check turns green when a voice comes in. When the input gives only
   silence, the app says where to allow the microphone in the settings
   of the system.

The row at the top shows the state of each step. The settings are in
`settings.txt` in the folder `ztk-speech` of the data folder of the user.
`-setup` runs the first run again.

## Dictation

The Dictate button, or Cmd-D on macOS and Ctrl+D elsewhere, starts and
stops. Escape stops too. While you speak, the text that can still change
shows in the muted color, and it turns into final text when the model is
sure of it. New words take the accent for a moment. Copy puts the text
on the clipboard, and Clear empties it.

The model menu switches to another model of the cache, or opens the
first run at its model step to download one more. The language is
Detect language by default; the list comes from the model.

## The bars

`wave.tcl` draws a row of bars on a canvas at 60 frames a second. Each
bar is a line with round caps, 3 px wide and on whole pixels, so the
edges stay crisp. A new bar comes in at the right every 40 ms, and the
row slides between two bars, so the motion is smooth. The heights ease
toward the level of the voice. The bars are in the accent of Ember while
the app listens, and go down to dots when it stops. Then the timer
stops, and an idle window draws nothing.

## Files

| File | What it does |
|---|---|
| `main.tcl` | The settings, the model in use, and the switch between the two screens. |
| `setup.tcl` | The first run. |
| `dictate.tcl` | The main screen. |
| `wave.tcl` | The bars. |
| `audio.tcl` | The microphone, or a WAV file in its place (`-wav FILE`). |
| `models.tcl` | The catalog of `ztcl::speech`, as the app shows it. |
| `speech.css` | The look, on the tokens of Ember, with no color of its own. |

## Test

`tests/speech-example.sh` runs the first run and a dictation in
`ztk --headless`, with a WAV file in place of the microphone and
`whisper-tiny` in a cache folder of its own:

```sh
tests/speech-example.sh [ztk] [CACHE] [WAV] [OUT]
```

With no WAV file it makes one with `say` on macOS. Use a ReleaseFast
`ztk`: a Debug build takes about a minute for the text.
