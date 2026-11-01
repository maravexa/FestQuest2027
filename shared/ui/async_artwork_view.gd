extends TextureRect
## A cancellable scene-owned subscriber; a missing image keeps the host's placeholder.
signal artwork_ready
const Artwork=preload("res://shared/ui/artwork_service.gd")
var reference:Dictionary={}
var _token:=0
var _pending:=true
func _ready()->void:
	set_process(true)
func _process(_delta:float)->void:
	if not _pending or not is_visible_in_tree():return
	var target:WeakRef=weakref(self)
	_token=Artwork.shared().subscribe(reference,self,func(image:Texture2D)->void:
		var current:TextureRect=target.get_ref()
		if current!=null and current.is_inside_tree():current.texture=image;current.artwork_ready.emit(),10)
	_pending=_token<0
	set_process(_pending)
func _exit_tree()->void:
	Artwork.shared().cancel(_token)
