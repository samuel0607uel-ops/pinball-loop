@tool
extends StaticBody2D
## Placeholder wall art: draws every ConcavePolygonShape2D child as lines, so the collider is
## the single source of truth (edit the shape, the art follows; also in the editor).

@export var color: Color = Color(0.55, 0.6, 0.75)


func _ready() -> void:
	for cs: CollisionShape2D in find_children("*", "CollisionShape2D", false):
		cs.shape.changed.connect(queue_redraw)


func _draw() -> void:
	for cs: CollisionShape2D in find_children("*", "CollisionShape2D", false):
		draw_set_transform_matrix(cs.transform)
		draw_multiline((cs.shape as ConcavePolygonShape2D).segments, color, 2.0)
