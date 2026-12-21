@tool
class_name ModelOverrideNotifier
extends RefCounted
## Carries ModelOverride's "changed" signal (a static class can't have one). Get it with
## ModelOverride.notifier() and connect to changed to hear when the settings or the map
## change, e.g. to refresh a dock or swap models in an open scene.

## Sent after "use my models", the folder or the map changed.
signal changed()
