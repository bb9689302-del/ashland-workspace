class_name Entity
extends CharacterBody2D
## S0 统一实体接口（WP0 / D1）：所有实体（玩家 / 搭子 / 资源 / 威胁 / 掉落物）共用
##   id          唯一实体 ID（字符串）
##   pos         世界坐标（像素；1 米 = EntityAPI.PX_PER_M 像素）
##   state       状态字典（S0 只认 4 项数值：hp / hunger / stamina / temp）
##   action_slot 当前动作槽 {verb, target, arg, started_tick}

@export var entity_kind: String = "entity"

var id: String = ""
var state: Dictionary = {}
var action_slot: Dictionary = {}

var pos: Vector2:
	get:
		return global_position if is_inside_tree() else position
	set(value):
		if is_inside_tree():
			global_position = value
		else:
			position = value

func setup_entity(p_id: String, p_kind: String, p_pos: Vector2) -> void:
	id = p_id
	entity_kind = p_kind
	pos = p_pos
	clear_action()
	_entity_ready_extra()

func _entity_ready_extra() -> void:
	pass

func set_action(verb: String, target: String = "", arg: Dictionary = {}) -> void:
	action_slot = {
		"verb": verb,
		"target": target,
		"arg": arg.duplicate(true),
		"started_tick": Engine.get_process_frames(),
	}
	queue_redraw()

func clear_action() -> void:
	action_slot = {"verb": "", "target": "", "arg": {}, "started_tick": -1}
	queue_redraw()

func get_action_verb() -> String:
	return String(action_slot.get("verb", ""))

func get_action_target() -> String:
	return String(action_slot.get("target", ""))

func is_alive() -> bool:
	return float(state.get("hp", 1.0)) > 0.0

func display_name() -> String:
	return id