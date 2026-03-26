## EncryptedShard — a sealed loot container holding one LoreShard.
## Owned by DataShardInventory; opened via DataShardManager decryption queue.
## Decryptability is computed live from SaveManager.get_cybergirl_decrypt_level()
## — never cache this as a flag on the resource.
class_name EncryptedShard
extends Resource

@export_group("Identity")
@export var shard_id: String = ""
@export var display_name: String = ""

@export_group("Classification")
@export var rarity: Constants.Rarity = Constants.Rarity.COMMON
## Where this shard originated: "vendor" | "tournament" | "overworld" | "drop"
@export var origin: String = "drop"

@export_group("Lore Link")
@export var set_id: String = ""
## The LoreShard.shard_id this EncryptedShard decrypts into.
@export var lore_shard_id: String = ""
