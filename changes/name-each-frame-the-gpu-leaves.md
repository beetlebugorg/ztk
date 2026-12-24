<!-- area: Platforms -->
- **`tclos::stats` names each reason for a frame that the GPU did not
  draw**: the new entry `gpu_miss` is a dict of the reasons and their
  counts, as `primitives 12 transform 340`. Three reasons had no count
  before, so such a frame looked like one that nobody refused: a
  transform in the scene, a device that another thread uses, and a job
  that started and failed. `split_miss` stays as it is.
