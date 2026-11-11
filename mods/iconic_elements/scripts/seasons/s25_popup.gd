extends RefCounted
## Keep the shared scrolling dialog and its native input/audio, with the shared red close treatment.
const Shared=preload("res://mods/iconic_elements/scripts/popup.gd")
static func open_content(parent:Node,title:String,content:Control,extent:Vector2=Vector2(800,620))->StyledConfirmDialog:
 var popup:StyledConfirmDialog=Shared.open_content(parent,title,content,extent)
 popup.set_confirm_destructive(true)
 return popup
static func information(parent:Node,title:String,message:String)->StyledConfirmDialog:
 var popup:StyledConfirmDialog=Shared.information(parent,title,message)
 popup.set_confirm_destructive(true)
 return popup
