<!-- area: Platforms -->

- **A child interpreter with Tk takes about 0.4 MB less memory** (ztk#2449): the scripts of the dialogs load at the first call of one of their commands, and only the main app keeps the samples of its frame times.
