extends "res://shared/ui/score_history_overlay.gd"
## Only recorded S25 outcomes enter the shared score chart.
func configure(collection:RefCounted)->void:
 var state:Dictionary=collection.state();var entries:Array=[];var score:int=int(state.get("score",0))
 var before:int=score
 for receipt:Dictionary in state.get("history",[]):before-=int(receipt.score_delta)
 var offset:int=state.get("receipts",{}).size()-state.get("history",[]).size()
 for receipt:Dictionary in state.get("history",[]):
  var row:Dictionary=receipt.duplicate(true);row["kind"]="detail";row["score_before"]=before;before+=int(row.score_delta);row["score_after"]=before;row["match_index"]=offset+entries.size()+1;entries.append(row)
 var normalized:Dictionary=HistoryModel.from_legacy(entries,score,"S25 score")
 set_series(normalized,{"title":"S25 SCORE TRACKER","value_label":"S25 score","detail_title":"CHALLENGE RESULTS","theme_context":&"tcg_menu","accent":Color("e8c77c"),"empty_chart_text":"No S25 challenges recorded yet."},_detail)
func _detail(sample:Dictionary,_index:int)->Dictionary:
 var row:Dictionary=HistoryModel.legacy_details(sample)
 return {"heading":str(row.get("label","CHALLENGE")).to_upper(),"body":"[b]%s[/b]\n\nS25 Electrum credit: %d\nScore change: %+d\nFinal HP: %d/%d\nMatch: %s"%["VICTORY" if row.get("won",false) else "DEFEAT",int(row.get("electrum",0)),int(row.get("score_delta",0)),int(row.get("hp",0)),int(row.get("max_hp",100)),str(row.get("match_id",""))]}
