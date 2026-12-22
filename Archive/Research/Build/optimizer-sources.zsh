# Source from the package root. Keep the standalone tools free of app and engine effects.
optimizer_sources=(
  Sources/MaxPlus/Conversations/Models.swift
  Sources/MaxPlus/Engine/{Profile,Backends,DiscoveryRecipe,ProviderSettings}.swift
  Sources/MaxPlus/Models/{StudioFiles,ModelAsset,ModelInventory}.swift
  Sources/MaxPlus/Lab/{Experiment,AutoSelection,AdaptiveScreen,Discovery,FeedbackSearch,PilotDeadline,SearchReview}.swift
  Sources/MaxPlus/Optimizer/*.swift
)
