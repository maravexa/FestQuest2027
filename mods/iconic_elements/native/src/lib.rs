use godot::prelude::*;
pub mod backend;
struct IconicElementsLibrary;
#[gdextension]
unsafe impl ExtensionLibrary for IconicElementsLibrary {}
// The sealed season registers a separate class; Original's installed adapter is retained.
#[cfg(not(feature="iconic-s25-runtime"))]
#[derive(GodotClass)]
#[class(base=RefCounted)]
pub struct IconicElementsNative {backend:backend::NativeEngine,base:Base<RefCounted>}
#[cfg(not(feature="iconic-s25-runtime"))]
#[godot_api]
impl IRefCounted for IconicElementsNative {fn init(base:Base<RefCounted>)->Self{Self{backend:backend::NativeEngine::default(),base}}}
#[cfg(not(feature="iconic-s25-runtime"))]
#[godot_api]
impl IconicElementsNative {#[func] fn request(&mut self,json:GString)->GString{request_json(&mut self.backend,json)}}
#[cfg(feature="iconic-s25-runtime")]
#[derive(GodotClass)]
#[class(base=RefCounted)]
pub struct IconicElementsS25Native {backend:backend::NativeEngine,base:Base<RefCounted>}
#[cfg(feature="iconic-s25-runtime")]
#[godot_api]
impl IRefCounted for IconicElementsS25Native {fn init(base:Base<RefCounted>)->Self{Self{backend:backend::NativeEngine::default(),base}}}
#[cfg(feature="iconic-s25-runtime")]
#[godot_api]
impl IconicElementsS25Native {#[func] fn request(&mut self,json:GString)->GString{request_json(&mut self.backend,json)}}
fn request_json(backend:&mut backend::NativeEngine,json:GString)->GString{
 let result=match serde_json::from_str(&json.to_string()){Ok(value)=>backend.request(value),Err(error)=>serde_json::json!({"ok":false,"error":format!("Invalid JSON: {error}")})};result.to_string().as_str().into()
}
