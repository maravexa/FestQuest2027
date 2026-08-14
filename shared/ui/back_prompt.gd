## BackPrompt — the shared "Esc backs out, but confirm it first" component.
##
## Esc (and the pad's B / ui_cancel) IS the Back button on every menu, but a single stray press
## should never drop the player out of a screen. So the first press opens this confirmation and the
## SECOND press confirms it: backing out of any menu is a deliberate double-tap. Clicking "Stay"
## (or the Cancel button) dismisses the prompt instead.
##
## A screen attaches one and drives it from its OWN _unhandled_input:
##
##     _back_prompt = BackPrompt.attach(self, "Leave the Shop?",
##         "Press Esc again to return to the menu.", func() -> void: back_requested.emit())
##
##     func _unhandled_input(event: InputEvent) -> void:
##         if event.is_action_pressed(&"ui_cancel"):
##             get_viewport().set_input_as_handled()   # consume BEFORE request() — see below
##             _back_prompt.request()
##
## The prompt deliberately does NOT answer ui_cancel itself, even though that would save each host
## four lines. Godot delivers _unhandled_input in reverse tree order, so a prompt sitting in a
## screen's child list fires BEFORE anything nested deeper — including the overlays the screen's own
## ProfileBar opens on top of it (the Player Profile, the deck builder). A self-handling prompt would
## answer Esc presses meant for those, popping "Leave the Bounty Board?" over an open profile. The
## host screen's root node is processed LAST in its subtree, so driving the prompt from there keeps
## the correct deepest-overlay-wins order that the per-screen handlers always had.
##
## The on-screen BACK button is intentionally not routed through here: a click on a button labelled
## BACK is already deliberate, while a keypress is the one that needs guarding.
##
## Inherits StyledConfirmDialog's chrome (gold-framed panel over a dimmed modal catcher) but
## REPLACES its Esc-cancels behaviour with Esc-confirms — that inversion is the whole point of this
## component, and it is why the confirm action wears the red exit styling while Cancel keeps the
## initial focus (so Enter/Space still cannot fire the exit by accident).
class_name BackPrompt
extends StyledConfirmDialog

## The host's own back action, run when the player confirms (second Esc, or the Back button).
var _on_confirm_cb: Callable = Callable()

## Builds a prompt, wires it to `on_confirm`, and parents it to `host`. Lifted above its siblings by
## z_index rather than by child order, so the host can add it at any point and its dimmed backdrop
## still covers the screen's own chrome (e.g. the ProfileBar overlay).
static func attach(host: Control, title: String, message: String, on_confirm: Callable) -> BackPrompt:
	var prompt := BackPrompt.new()
	prompt._on_confirm_cb = on_confirm
	prompt.setup(title, message, "Back", "Stay")
	prompt.z_index = 100
	# process_mode is left INHERITed on purpose: when GameLayerMgr pauses this screen to push a
	# child layer on top, the prompt must go inert with it — an ALWAYS prompt would answer Esc
	# presses meant for the mini-game running above it.
	host.add_child(prompt)
	return prompt


func _ready() -> void:
	confirmed.connect(_run_callback)


func _run_callback() -> void:
	if _on_confirm_cb.is_valid():
		_on_confirm_cb.call()


## One step of the double-tap: opens the prompt, or confirms it when it is already open.
##
## Callers MUST mark the input event handled BEFORE calling this. Confirming commonly frees the
## whole screen (GameLayerMgr.pop_layer, a host that queue_free()s its submenu, get_tree().quit()),
## and after that get_viewport() returns null — marking the event handled afterwards crashes, which
## is exactly what the old "act, then set_input_as_handled()" handlers did.
func request() -> void:
	if visible:
		_on_confirm()
	else:
		popup()


## Neutralizes StyledConfirmDialog's Esc-cancels handler: here Esc is the CONFIRM half of the
## double-tap, routed in through request() by the host. Without this override the inherited handler
## would cancel the prompt on the very press meant to confirm it.
func _unhandled_input(_event: InputEvent) -> void:
	pass
