# Issues

- Subtitles on the iMac need `sh tools/link-subtitles.sh <Tape-Machine folder>`
  run there (Ops): minidlna serves only `<video>.srt`, and the drive's sidecars
  are `<video>.en.srt`. Until then only titles that already have a plain
  `.srt` get subtitles.
- Marquee's own media server (`marquee-server`) does not report a title's
  library folders the way Tape Machine does (`identity`), so the channel
  rebuilds them from its title and year (`Title (Year)`). A movie whose file
  name differs from its folder, or whose name carries a bracket group
  (`Tom & Jerry's [Cut] (1999)`), gets another id than on the home DLNA
  server, and its watch progress does not carry between the two. Fix on the
  server side: `marquee-server` adding `identity` to `/api/v1/catalog` (the
  channel already reads it).
- Not yet seen on a TV (the gate's simulator stands in): pictures from
  `tmp:` in Poster nodes, `.srt` subtitles from `tmp:`, and a stream
  ticket's HLS on a real `marquee-server`/`tape-machined`. A first look on
  the living-room TV with a server over Tailscale should check them. HLS
  first: the player opens it at the start and then seeks to the resume
  point, which may not land on a playlist the server is still converting
  (Stereo, or a container the TV cannot open), and the length it reports may
  be the converted part only. Marquee's server takes `?start=` on the
  playlist for this; Tape Machine's would need the same.
- Watch sync pairs a TV profile with the server profile of the same name and
  sends only titles the TV profile may see. If the server's profile of that
  name is stricter than the TV's (a TV "Sam" at Teen against a server "Sam"
  at Family), Tape Machine refuses the batch, and the TV
  sends it again at every save without it ever landing. Fix: read the
  server profile's maturity from `/api/v1/profiles` and send by the stricter.
- Story state of an interactive film stays on the TV (per profile); Tape
  Machine's watch entries can carry it (`story`), and Marquee's server keeps
  it per profile too. Syncing it needs one format both servers and the
  channels agree on.
