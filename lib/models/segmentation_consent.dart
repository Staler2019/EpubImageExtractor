/// Whether the user agreed to what an engine sends about its use.
enum SegmentationConsent {
  /// The engine sends nothing, or there is none.
  notNeeded,

  /// Nothing may run before the user agreed.
  needed,

  given,

  /// Taken back, but still saved: nothing runs before the user agrees again,
  /// and the withdrawal has to be tried again to outlive the app.
  withdrawalUnsaved;

  /// Whether the user has to agree before the engine may run.
  bool get mustAsk => this == needed || this == withdrawalUnsaved;

  /// Whether there is a saved consent to take back.
  bool get canWithdraw => this == given || this == withdrawalUnsaved;
}

/// Whether a withdrawn consent was saved, and whether the engine has ended.
typedef ConsentWithdrawal = ({bool saved, bool ended});
