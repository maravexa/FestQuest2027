extends Node
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const Particles = preload("res://mods/iconic_elements/scripts/particle_defaults.gd")
const CardView = preload("res://mods/iconic_elements/scripts/card_view.gd")
var failures := 0
func check(ok: bool, message: String) -> void:
 print("PASS: " if ok else "FAIL: ", message)
 if not ok: failures += 1
func _ready() -> void:
 var lobotomized := {"kind":"creature", "skills":{"Cast":""}, "abilities":[], "cast_cost":3, "cast_element":12, "can_activate":false}
 check(not Adapter.has_cast(lobotomized), "empty native Cast group has no activation")
 check(Adapter.ability_caption(lobotomized).is_empty(), "lobotomized caption has neither name nor old quanta cost")
 check(not "swarmhp" in CardView.COUNTED_STATES, "swarm HP does not duplicate stack pip")
 for skill: String in ["lobotomize", "parallel", "freeze", "v_rewind", "skyblitz", "poison", "destroy"]:
  check(Particles.effect_only({"type":"ability_target","skill_id":skill},{}), "effect ranged: " + skill)
 for skill: String in ["v_firebolt", "v_icebolt", "v_storm", "snipe", "lightning"]:
  check(not Particles.effect_only({"type":"ability_target","skill_id":skill,"damage":0},{}), "absorbed damage retains beam: " + skill)
 check(not Particles.effect_only({"type":"attack_target","damage":0},{}), "normal blocked attack is not effect-only")
 var view := CardView.new()
 view.configure({"name":"Pendulum", "element":6, "presentation_mark":7, "skills":{"OwnAttack":"pend"}, "flags":["pendstate"], "kind":"pillar"})
 view.custom_minimum_size = Vector2(100,100)
 add_child(view)
 await get_tree().process_frame
 check(not view._status_pips.has("pendstate"), "pendulum has no generic gray P")
 check(view._generation_orb.texture == Adapter.pip_texture(7), "mark phase shows mark quanta orb")
 view.data.flags = []
 view.refresh_presentation()
 check(view._generation_orb.texture == Adapter.pip_texture(6), "element phase shows own quanta orb")
 var catalog = preload("res://mods/iconic_elements/scripts/catalog.gd").new()
 catalog.rebuild(CardDatabase.get_all_cards())
 var data: Dictionary = catalog.cards.etg_v_1901.duplicate(true)
 data.flags = ["airborne", "psionic", "immaterial", "momentum", "ranged"]
 var detail = preload("res://mods/iconic_elements/scripts/detail_panel.gd").new()
 add_child(detail)
 detail.position = Vector2(120,10)
 detail.size = Vector2(420,600)
 detail.update_card(Adapter.make_instance(data))
 for width in [420,260]:
  detail.size.x = width
  for frame in 4: await get_tree().process_frame
  detail._fit_badges()
  await get_tree().process_frame
  check(detail._badge_row.get_line_count() == 1, "status badges stay in one row at " + str(width))
  check(detail._badge_row.get_content_width() <= detail._badge_row.size.x + 1, "badge row fits width " + str(width))
  check(detail._badge_row.position.y >= detail._atk_ability_text.position.y + detail._atk_ability_text.size.y, "badges below prose")
  if DisplayServer.get_name() != "headless":
   await RenderingServer.frame_post_draw
   get_viewport().get_texture().get_image().save_png(OS.get_environment("TCG_CONTRACT_USER_ROOT") + "/badges-" + str(width) + ".png")
 print("FIXES27 failures=", failures)
 get_tree().quit(1 if failures else 0)
