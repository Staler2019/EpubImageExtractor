/// Whether the user agreed to what an engine sends about its use.
enum SegmentationConsent {
  /// The engine sends nothing, or there is none.
  notNeeded,

  /// Nothing may run before the user agreed.
  needed,

  given,
}

/// Whether a withdrawn consent was saved, and whether the engine has ended.
typedef ConsentWithdrawal = ({bool saved, bool ended});
