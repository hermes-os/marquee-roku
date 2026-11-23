# Issues

- Subtitles on the iMac need `sh tools/link-subtitles.sh <Tape-Machine folder>`
  run there (Ops): minidlna serves only `<video>.srt`, and the drive's sidecars
  are `<video>.en.srt`. Until then only titles that already have a plain
  `.srt` get subtitles.
- Back from a detail opened from search results returns home, not to the
  results (`popView` never rebuilds the search view).
