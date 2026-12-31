# Przycisk "wstecz": zamyka popup, w którym się znajduje.
extends TextureButton

var _closing := false


func _pressed() -> void:
	if _closing or owner == null:
		return
	_closing = true
	owner.propagate_call("cancel_form")
	# Anulujemy trwające łączenie od razu, nie dopiero po animacji.
	if not Network.is_authenticated:
		Network.leave()
	var popup: Control = owner
	popup.pivot_offset = get_viewport_rect().size / 2.0
	var tween := popup.create_tween()
	tween.set_trans(Tween.TRANS_BACK)
	tween.set_ease(Tween.EASE_IN)
	tween.tween_property(popup, "scale", Vector2.ZERO, 0.3)
	tween.tween_callback(popup.queue_free)
