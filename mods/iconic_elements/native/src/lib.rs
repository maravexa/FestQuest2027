use godot::prelude::*;
pub mod backend;
struct IconicElementsLibrary;
#[gdextension]
unsafe impl ExtensionLibrary for IconicElementsLibrary {}
#[derive(GodotClass)]
#[class(base = RefCounted)]
pub struct IconicElementsNative {
    backend: backend::NativeEngine,
    base: Base<RefCounted>,
}
#[godot_api]
impl IRefCounted for IconicElementsNative {
    fn init(base: Base<RefCounted>) -> Self {
        Self {
            backend: backend::NativeEngine::default(),
            base,
        }
    }
}
#[godot_api]
impl IconicElementsNative {
    #[func]
    fn request(&mut self, json: GString) -> GString {
        let result = match serde_json::from_str(&json.to_string()) {
            Ok(value) => self.backend.request(value),
            Err(error) => serde_json::json!({"ok":false,"error":format!("Invalid JSON: {error}")}),
        };
        result.to_string().as_str().into()
    }
}
