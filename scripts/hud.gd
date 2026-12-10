class_name Hud
extends Control

## G29 Beacon Defense — in-game HUD.
##
## A full-screen Control layer rendered above the Node2D world (main.gd drops it
## under a CanvasLayer so towers/enemies/projectiles never draw over it). It
## displays live gold / wave / core-life and drives the build / upgrade / sell
## actions through the game controller's own place_tower / upgrade_tower /
## sell_tower entry points — the HUD never mutates the economy directly, so the
## headless simulation path (tick + bots + balance harness) is untouched.
##
## Input is unified: InputEventMouseButton (left = build/select, right = sell)
## and InputEventScreenTouch (tap = build/select) both translate to the same
## grid actions, and build/upgrade/sell are also exposed as Button/Control nodes
## so desktop and Android behave identically. No OS-specific code.

signal build_type_selected(type_id: String)

const TowerDBScript := preload("res://scripts/tower_db.gd")

const TYPE_ORDER: Array = ["archer", "mage", "artillery", "barracks"]

# The game controller (main.gd) that owns the economy/simulation entry points.
var game: Node = null

# Set by main.gd in headless sim/tests; suppresses input handling so long
# balance batches do not try to interpret (non-existent) input events.
var headless: bool = false

var gold_label: Label
var wave_label: Label
var core_label: Label
var status_label: Label
var selection_label: Label
var upgrade_button: Button
var sell_button: Button
var build_buttons: Dictionary = {}
var selection_panel: PanelContainer

var selected_type: String = "archer"
var selected_tower: Node = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	set_process_unhandled_input(true)
	_build_ui()
	select_build_type(selected_type)


# ---------------------------------------------------------------------------
# UI construction
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	_build_top_bar()
	_build_build_bar()
	_build_selection_panel()


func _build_top_bar() -> void:
	var top := PanelContainer.new()
	top.name = "TopBar"
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_bottom = 36.0
	add_child(top)

	var row := HBoxContainer.new()
	row.name = "TopRow"
	row.add_theme_constant_override("separation", 18)
	top.add_child(row)

	gold_label = Label.new()
	gold_label.name = "GoldLabel"
	gold_label.add_theme_font_size_override("font_size", 16)
	row.add_child(gold_label)

	wave_label = Label.new()
	wave_label.name = "WaveLabel"
	wave_label.add_theme_font_size_override("font_size", 16)
	row.add_child(wave_label)

	core_label = Label.new()
	core_label.name = "CoreLabel"
	core_label.add_theme_font_size_override("font_size", 16)
	row.add_child(core_label)

	status_label = Label.new()
	status_label.name = "StatusLabel"
	status_label.add_theme_font_size_override("font_size", 16)
	row.add_child(status_label)


func _build_build_bar() -> void:
	var bar := PanelContainer.new()
	bar.name = "BuildBar"
	bar.anchor_top = 1.0
	bar.anchor_bottom = 1.0
	bar.anchor_right = 1.0
	bar.offset_top = -44.0
	bar.offset_bottom = 0.0
	add_child(bar)

	var row := HBoxContainer.new()
	row.name = "BuildRow"
	row.add_theme_constant_override("separation", 8)
	bar.add_child(row)

	var group := ButtonGroup.new()
	for tid in TYPE_ORDER:
		var b := Button.new()
		b.name = "BuildButton_" + tid
		b.toggle_mode = true
		b.button_group = group
		b.add_theme_font_size_override("font_size", 14)
		b.text = "%s %d" % [_short_name(tid), TowerDBScript.build_cost(tid)]
		b.pressed.connect(_on_build_button_pressed.bind(tid))
		build_buttons[tid] = b
		row.add_child(b)


func _build_selection_panel() -> void:
	selection_panel = PanelContainer.new()
	selection_panel.name = "SelectionPanel"
	selection_panel.anchor_left = 1.0
	selection_panel.anchor_right = 1.0
	selection_panel.offset_left = -200.0
	selection_panel.offset_top = 44.0
	selection_panel.offset_bottom = 150.0
	selection_panel.visible = false
	add_child(selection_panel)

	var col := VBoxContainer.new()
	col.name = "SelectionColumn"
	col.add_theme_constant_override("separation", 6)
	selection_panel.add_child(col)

	selection_label = Label.new()
	selection_label.name = "SelectionLabel"
	selection_label.add_theme_font_size_override("font_size", 15)
	col.add_child(selection_label)

	upgrade_button = Button.new()
	upgrade_button.name = "UpgradeButton"
	upgrade_button.add_theme_font_size_override("font_size", 14)
	upgrade_button.pressed.connect(_on_upgrade_pressed)
	col.add_child(upgrade_button)

	sell_button = Button.new()
	sell_button.name = "SellButton"
	sell_button.add_theme_font_size_override("font_size", 14)
	sell_button.pressed.connect(_on_sell_pressed)
	col.add_child(sell_button)


# ---------------------------------------------------------------------------
# State reflection (read-only — the HUD never mutates the economy directly)
# ---------------------------------------------------------------------------

## Refresh every label from a live game controller.
func refresh_from_game(g: Node) -> void:
	if g == null:
		return
	game = g
	set_state(g.gold, g.wave, g.total_waves, g.core_node.hp, g.core_node.max_hp,
		g.total_kills, g.total_leaks, g.towers.size())


## Set every label from explicit values (also used by tests without a game).
func set_state(gold: int, wave: int, total_waves: int, core_hp: int, core_max_hp: int,
		kills: int, leaks: int, towers: int) -> void:
	gold_label.text = "Gold %d" % gold
	wave_label.text = "Wave %d/%d" % [wave, total_waves]
	core_label.text = "Core %d/%d" % [core_hp, core_max_hp]
	status_label.text = "Kills %d  Leaks %d  Towers %d" % [kills, leaks, towers]
	_update_selection_panel()


# ---------------------------------------------------------------------------
# Tower selection / controls
# ---------------------------------------------------------------------------

func select_build_type(type_id: String) -> void:
	selected_type = type_id
	selected_tower = null
	for tid in build_buttons:
		var b: Button = build_buttons[tid]
		b.button_pressed = (tid == type_id)
	_update_selection_panel()
	build_type_selected.emit(type_id)


func _on_build_button_pressed(type_id: String) -> void:
	select_build_type(type_id)


func _update_selection_panel() -> void:
	if selection_panel == null:
		return
	var t = selected_tower
	if t == null or not is_instance_valid(t):
		selection_panel.visible = false
		return
	selection_panel.visible = true
	selection_label.text = "%s Lv%d" % [_short_name(t.type_id), t.level]
	if t.level >= TowerDBScript.max_level(t.type_id):
		upgrade_button.text = "Upgrade (MAX)"
		upgrade_button.disabled = true
	else:
		upgrade_button.text = "Upgrade %d" % TowerDBScript.upgrade_cost(t.type_id, t.level)
		upgrade_button.disabled = false
	sell_button.text = "Sell %d" % t.sell_refund()
	sell_button.disabled = false


func _on_upgrade_pressed() -> void:
	if game == null:
		return
	if selected_tower != null and is_instance_valid(selected_tower):
		game.upgrade_tower(selected_tower)
		_update_selection_panel()


func _on_sell_pressed() -> void:
	if game == null:
		return
	if selected_tower != null and is_instance_valid(selected_tower):
		var t = selected_tower
		selected_tower = null
		game.sell_tower(t)
		_update_selection_panel()


# ---------------------------------------------------------------------------
# Unified input (mouse + touch)
# ---------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if headless or game == null:
		return
	if event is InputEventKey and event.pressed:
		var idx := _key_to_type_index(event)
		if idx >= 0:
			select_build_type(TYPE_ORDER[idx])
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			_handle_primary(event.position)
		return
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_handle_primary(event.position)
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			_handle_secondary(event.position)


## Primary action (left click / tap): build on an empty cell, select a tower
## otherwise (opening the upgrade/sell panel).
func _handle_primary(pos: Vector2) -> void:
	if game == null:
		return
	var cell: Vector2i = game.cell_at(pos)
	if game.grid_occupied.has(cell):
		selected_tower = game.grid_occupied[cell]
	else:
		var t = game.place_tower(cell, selected_type)
		if t != null:
			selected_tower = t
	_update_selection_panel()


## Secondary action (right click): sell the tower under the cursor directly.
func _handle_secondary(pos: Vector2) -> void:
	if game == null:
		return
	var cell: Vector2i = game.cell_at(pos)
	if game.grid_occupied.has(cell):
		var t = game.grid_occupied[cell]
		if selected_tower == t:
			selected_tower = null
		game.sell_tower(t)
		_update_selection_panel()


func _key_to_type_index(event: InputEventKey) -> int:
	var keys: Array = [KEY_1, KEY_2, KEY_3, KEY_4]
	for i in range(keys.size()):
		if event.keycode == keys[i]:
			return i
	return -1


func _short_name(type_id: String) -> String:
	return String(TowerDBScript.DATA[type_id]["name"]).replace(" Tower", "")
