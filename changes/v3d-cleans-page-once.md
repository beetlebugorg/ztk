<!-- area: Speed -->
- **The V3D of a Raspberry Pi sends an image page to memory one time for
  a job**: each image of a frame made the driver write the whole image
  page from the caches to memory, 4 MB for a page of 1,024 rows and up
  to 16 MB since the page can grow. A chart of 35 tiles did that 35
  times in each frame. Now it is one time for each job.
