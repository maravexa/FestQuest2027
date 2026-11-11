extends RefCounted
## Season authority settles the match; the common Elements flow owns reels and presentation.
static func present(parent:Node,engine:RefCounted,session:RefCounted,collection:RefCounted)->Control:
 if session.document.get("status")!="settled" or session.document.get("match_id")!=engine.match_id:return null
 var rewards=preload("res://mods/iconic_elements/scripts/reward_flow.gd").new()
 rewards.configure_season(engine,session,collection)
 var screen:Control=rewards.present(parent)
 if screen!=null:screen.name="S25Results";screen.set_meta("iconic_elements_season_rewards",rewards)
 return screen
