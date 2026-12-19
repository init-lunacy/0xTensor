# 0xTensor in pictures

[Overview](../../README.md) · [Guides](../README.md)

These screenshots show the 3.5 interface. In the current app, **Model Studio** is the tuning workspace, **Max Plus** is the tuned profile, and **Adaptive** names the 3.2 search strategy.

Open any image at full resolution to read the controls. The conversation examples use fictional data in the native SwiftUI views. The comparison panel shows the actual output of a local simulation. The research proposal is an inactive example.

## Chat

[Light appearance](studio.jpg) · [Dark appearance](studio-dark.jpg) · [Interactive answers](../Widgets.md)

![An interactive running chart in the light appearance](studio.jpg)

![A sample Swift code answer in the dark appearance](code.jpg)

## Model Studio

[Model selection](../Studio.md) · [Autopilot](../Auto/Autopilot.md) · [Calibration](../Calibration.md)

<p align="center">
  <a href="model.jpg"><img src="model.jpg" width="375" alt="Model and engine preferences"></a>
  <a href="weights.jpg"><img src="weights.jpg" width="375" alt="Weight editor for separate calibrated copies"></a>
</p>
<p align="center">
  <a href="priorities.jpg"><img src="priorities.jpg" width="375" alt="Scoring goals and limits"></a>
  <a href="autopilot.jpg"><img src="autopilot.jpg" width="375" alt="Autopilot on an Apple M4"></a>
</p>

## Research

![The seven-strategy simulation in Optimizer Bench](bench.jpg)

![The inbox for local proposals](research.jpg)

## Search and speech

<p align="center">
  <a href="search.jpg"><img src="search.jpg" width="375" alt="Web provider selection"></a>
  <a href="voice.jpg"><img src="voice.jpg" width="375" alt="Voice playback and on-device dictation"></a>
</p>

## Artwork

These layouts use the [app icon artwork](../../Build/Artwork.swift) and native captures from the [debug preview flow](../../Sources/MaxPlus/Application/PreviewDriver.swift). The chat scenes used a separate set of sample conversations. The backgrounds, headings and window shadows are presentation artwork. The [1280 × 640 social preview](social.jpg) is available for repository settings.

The [five-second loop](bloom.gif) renders the ten petals from [Bloom.swift](../../Sources/MaxPlus/Presence/Bloom.swift) at 20 frames per second. The README provides a [still image](../../Resources/Bloom.png) for viewers who prefer reduced motion.
