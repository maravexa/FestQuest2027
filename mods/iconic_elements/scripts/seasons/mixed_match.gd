extends "res://mods/iconic_elements/scripts/seasons/s25_match.gd"
## Classic orchestration with the exact retained extension engine identity.
func restore_recovery(payload:Dictionary)->Dictionary:
 var converted:Dictionary=_portable(payload)
 if converted.is_empty():return {"ok":false,"error":"Invalid extended recovery chunks."}
 return _publish(super.restore_recovery(converted))
func restore_recovery_async(payload:Dictionary,guard:Callable=Callable())->Dictionary:
 var converted:Dictionary=_portable(payload)
 if converted.is_empty():return {"ok":false,"error":"Invalid extended recovery chunks."}
 return _publish(await super.restore_recovery_async(converted,guard))
func _portable(payload:Dictionary)->Dictionary:
 if payload.get("season")=="s25":return payload
 var digest:String=str(payload.get("journal",[])[-1].digest) if not payload.get("journal",[]).is_empty() else str(payload.get("initial_digest",""))
 var converted:Dictionary=portable_from_chunks(payload,digest)
 return converted
func _publish(result:Dictionary)->Dictionary:
 if not result.get("ok",false):return result
 var candidate:RefCounted=result.match
 for key:String in ["cards","players","turn","opening_side","winner","phase","log","log_offset","log_refs","revision","level_id","turn_number","match_id","started_at_ticks_msec","events","event_sequence","timer_seconds","timer_duration","state_hash","_backend","_frozen","_raw_state","_s25_setup","_s25_initial","_s25_journal","_s25_error"]:set(key,candidate.get(key))
 _damage_forecast_revision=-1;_damage_forecasts.clear();_event_unit_states.clear();_event_revision=-1
 return {"ok":true}
