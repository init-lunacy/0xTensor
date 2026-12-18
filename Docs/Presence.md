# Menu bar and activity indicator

[Documentation](README.md) · [Voice](Voice.md)

In **Settings → General**, turn on **Show Max Plus in the menu bar** or **Show activity at the top of the display**. Both are optional.

The bloom reproduces the original artwork's ten Bezier petals and palette in SwiftUI. Each petal has its own shallow 3D hinge and phase. Only active blooms schedule animation frames (at most 30 fps); idle, background and Reduce Motion use a still mark. The app icon artwork is unchanged.

The native menu bar label reports lock, thinking, voice, optimization and engine states. Its menu includes New Chat, Model Studio, engine status and stopping a response with standard keyboard shortcuts.

The top activity indicator is off by default. Enable **Show activity at the top of the display** in General preferences. It uses public AppKit APIs in a click-through, nonactivating NSPanel. It never becomes the key window or intercepts typing. Placement uses the main window's screen (or the system main screen), clamps to visible display bounds and stays below both the menu bar and camera safe area. Display changes trigger repositioning. It works on screens without a notch and in full-screen spaces.

Only fixed activity labels appear; no user text, transcripts, filenames or model paths enter the indicator. The panel is excluded from window sharing as defense in depth (this is not a guarantee against every screen-capture mechanism). Lock, idle, disabling the preference, session deactivation, sleep and observer removal hide it. Screen and session notification tokens are released with the presenter.
