- **An animation with `-delay`, or one that changes nothing, now runs when nothing else draws** (ztk#2451, ztk#2452): a frame with nothing to draw still asks for the next frame while an animation waits or runs, so the animation starts at the end of its delay and ends with its `-command`.
<!-- area: Animation -->
