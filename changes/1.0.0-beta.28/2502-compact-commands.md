<!-- area: Core -->

- **A long program no longer crashes on `image delete`** (#2502): after ztk frees the memory of old evaluations, a delete of an image or a widget read the freed record of its command.
