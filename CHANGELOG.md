# Changelog

## Unreleased

- The library streams from the iMac's media server (DLNA/minidlna) over the
  home network instead of the TV's USB drive. The channel finds the server by
  itself (SSDP), keeps to the largest library and remembers it across address
  changes, pages through folders of any size, and builds the catalog from the
  library's own folders, posters, fanart, episode thumbnails and subtitles.
- An unreachable server keeps the cached catalog and watch progress on
  screen, says "Can't reach the iMac's library", and retries by itself.
- Watch progress from the USB build carries over to the new path-free ids;
  the watch-state registry section is held to a byte budget.
- `tools/link-subtitles.sh` names `.en.srt` sidecars the way minidlna serves
  them. `tools/gate.sh` compiles and lints every BrightScript file and runs
  the catalog tests against real minidlna servers.
