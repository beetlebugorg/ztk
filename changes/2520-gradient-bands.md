<!-- area: Performance -->
- **A `linear-gradient` of more than two stops fills each pixel about once on a GPU** (#2520). It filled the whole box one time for each pair of stops: three times with 4 stops.
