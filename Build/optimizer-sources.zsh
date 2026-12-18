# Source from the package root. Keep the standalone tools free of app and engine effects.
optimizer_sources=(
  Sources/MaxPlus/Conversations/Models.swift
  Sources/MaxPlus/Engine/Profile.swift
  Sources/MaxPlus/Lab/{Experiment,AutoSelection,AdaptiveScreen,Discovery,DiscoveryRecipe,FeedbackSearch,PilotDeadline,SearchReview}.swift
  Sources/MaxPlus/Optimizer/*.swift
)
