extends SceneTree

## Renders the main scene off a real (software-GL) display and saves a PNG, so
## we can verify the desktop build actually draws (all four tower types + a
## barracks blocker) without a vision model.
## Run under xvfb (non-headless): xvfb-run -a godot --path . --script res://tools/screenshot.gd

var frames := 0
var added := false
var shot_path := "/tmp/g29_shot.png"


func _process(_delta: float) -> bool:
	frames += 1
	if not added:
		added = true
		var scene: Node = load("res://scenes/main.tscn").instantiate()
		root.add_child(scene)
		scene.manual_step = true  # freeze simulation so the shot is deterministic
		scene.gold = 1000
		scene.place_tower(Vector2i(3, 2), "archer")
		scene.place_tower(Vector2i(9, 6), "mage")
		scene.place_tower(Vector2i(15, 2), "artillery")
		scene.place_tower(Vector2i(1, 4), "barracks")
		scene.upgrade_tower(scene.towers[0])
		scene.upgrade_tower(scene.towers[0])
		# Place a few enemies at fixed points along the path (placeholder red circles).
		var enemy_script: GDScript = preload("res://scripts/enemy.gd")
		var lengths: Array = [250.0, 800.0, 1500.0, 2300.0]
		for L in lengths:
			var e: Node2D = enemy_script.new()
			e.setup(scene.curve, 60.0, 50.0)
			e.travelled = L
			e.position = scene.curve.sample_baked(L)
			scene.add_child(e)
	if frames >= 20:
		var img: Image = root.get_texture().get_image()
		img.save_png(shot_path)
		print("SAVED " + shot_path + " size=" + str(img.get_size()))
		quit(0)
	return false
