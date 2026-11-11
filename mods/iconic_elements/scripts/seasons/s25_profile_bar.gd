extends "res://icons_tcg/scripts/profile_bar.gd"
## Optional season-owned display; an empty provider retains the normal shared bar policy.
var wallet_provider:Callable
func _wallet()->Dictionary:
 var value:Variant=wallet_provider.call() if wallet_provider.is_valid() else {}
 return value if value is Dictionary else {}
func _refresh_doubloon_display()->void:
 var wallet:=_wallet()
 if wallet.is_empty():super._refresh_doubloon_display();return
 if _doubloon_count_label==null:return
 _doubloon_count_label.text=str(int(wallet.get("amount",0)))
 _counter_coin.configure({"name":"S25 Electrum","symbol_overlay":"e"})
 _counter_panel.tooltip_text="S25 Electrum · season-owned balance and history"
 _queue_header_layout()
func _open_currency_tracker()->void:
 var wallet:=_wallet()
 if wallet.is_empty():super._open_currency_tracker();return
 if is_instance_valid(_currency_overlay):return
 var screen:Control=preload("res://shared/ui/currency_accounts.gd").new()
 screen.configure({"currency_id":preload("res://mods/iconic_elements/scripts/seasons/s25_collection.gd").CURRENCY_ID,"currency_label":"S25 Electrum","currency_icon":"","game_id":"iconic_elements"})
 _currency_overlay=screen;screen.z_index=130;add_child(screen)
 screen.closed.connect(func()->void:
  if is_instance_valid(_currency_overlay):_currency_overlay.queue_free()
  _currency_overlay=null)
