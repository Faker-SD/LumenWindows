/// Channels that do not show games, removed from game feeds on every
/// computer. Each is a channel's name as Vesper reads it, `#`, and the
/// provider's own number for it, so the same channel is found in anyone's
/// copy of the same list, and a channel of the same name elsewhere is not.
/// Filled from a cleanup exported with "Copy cleanup" under a game's feeds.
const builtInRemoved = <String>{};
