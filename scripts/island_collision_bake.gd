extends Resource

## Baked coarse triangle surfaces used only for island collision.
## Keys are imported MeshInstance3D names; values are PackedVector3Array
## triangle soups in each mesh's local space.
@export var meshes: Dictionary = {}
