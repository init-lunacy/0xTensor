# 0xTensor in pictures

[Overview](../../README.md) · [Guides](../README.md)

## iPhone companion in development

[Scan instructions](pair-start.png) · [Mac comparison](pair-mac.png) · [iPhone comparison](pair-phone.png) · [Pairing guide](../Continuity.md#pair)

These native captures use disposable fixtures. No live invitation, pairing secret or personal chat appears in them.

## Installation and chat in 4.0

[Disk image layout](install-4.png) · [First launch](setup-4.png) · [Model browser](models-4.png) · [Building a chart](building-4.png) · [Finished chart](chart-4.png) · [Menu bar](menu-4.png)

<p align="center">
  <a href="install-4.png"><img src="install-4.png" width="400" alt="Drag 0xTensor into Applications"></a>
  <a href="setup-4.png"><img src="setup-4.png" width="400" alt="Choose a starter model, browse the Hub or explore offline"></a>
</p>

![Hugging Face browser comparing GGUF variants with local memory estimates](models-4.png)

<p align="center">
  <a href="building-4.png"><img src="building-4.png" width="400" alt="Placeholder while the chart streams"></a>
  <a href="chart-4.png"><img src="chart-4.png" width="400" alt="Completed interactive distance chart"></a>
</p>

The installer layout comes from the disk image builder. Discover shows public listings at capture time. The [menu bar preview](menu-4.png) shows the stopped engine.

## Workspace gallery

These screenshots show the older 4.0 release. The working tree retains **Max Plus** and retires **Model Studio**.

Open any image at full resolution to read the controls. The conversation examples use fictional data in the native SwiftUI views. The comparison panel shows the actual output of a local simulation. The research proposal is an inactive example.

## Chat

[Light appearance](studio.jpg) · [Dark appearance](studio-dark.jpg) · [Interactive answers](../Widgets.md)

![An interactive running chart in the light appearance](studio.jpg)

![A sample Swift code answer in the dark appearance](code.jpg)

## Model Studio

[Model selection](../../Archive/Research/Docs/Studio.md) · [Autopilot](../../Archive/Research/Docs/Auto/Autopilot.md) · [Calibration](../../Archive/Research/Docs/Calibration.md)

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

These layouts use the [app icon artwork](../../Build/Artwork.swift) and native captures from the [workspace preview](../../Sources/MaxPlus/Application/PreviewDriver.swift) and [setup preview](../../Sources/MaxPlus/Application/ExperiencePreview.swift). The chat scenes used a separate set of sample conversations. The backgrounds, headings and window shadows are presentation artwork. The [1280 × 640 social preview](social.jpg) is available for repository settings.

The [three-second loop](bloom.gif) shares the silhouette and hinge transform in [BloomPlate](../../Sources/MaxPlus/Components/BloomPlate.swift) with the native UI. The icon compiler renders one turn at 20 frames per second and holds the final pose. To regenerate it, run the commands in [Interface](../Interface.md#precision-bloom). The README provides a [still image](../../Resources/Bloom.png) for viewers who prefer reduced motion.
