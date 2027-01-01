# Picture in Picture on by default, and where iOS's own switch is

2026-12-31. Branch `pip-on-by-default` from Saffsanity/sill main (68619031). Requested by Matthew:
our version should have Picture in Picture on by default where the person never chose it, and the
person's choice should survive updates. The Settings text should say where iOS's own switch is.

## Cause on Matthew's phone

The "Picture in Picture" switch (`Sill.pictureInPicture`, per device) and iOS's own **Settings ›
General › Picture in Picture › Start PiP Automatically** were off. Matthew turned them on and PiP
now works ("That was it. Pip works now."). No code fault was found in the floating window; the
review of Picture Smoothing, Full Screen, the display layer, audio session and BackgroundStay did
not turn up a defect, and Picture in Picture is not something the simulator can show.

## What changed

- `PictureInPicturePolicy.defaultOn` is now `true` where the person never chose. A stored choice,
  on or off, still wins: `PictureInPicturePolicy.switchOn(stored:)` is the one reader
  `StreamClient.pictureInPictureOn` uses (a stored Bool or a launch argument's string as
  UserDefaults reads it, else the default), so an existing "off" stays off through updates.
- The Settings footnote now says where iOS's own switch lives: "If iOS doesn’t start it by itself,
  turn on Start PiP Automatically in Settings › General › Picture in Picture" (on an iPad, Settings ›
  Multitasking & Gestures › Picture in Picture).
- Checks updated: `Tests/checks/picture-in-picture` covers the new default, stored choices kept,
  launch argument strings, and both footnote paths; its mutants updated.
- String Catalog synced for the changed words.
};
