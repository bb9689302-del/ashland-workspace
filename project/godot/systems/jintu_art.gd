class_name JintuArt
extends RefCounted
## WP9a：12-22 v2 白名单美术资源（res://assets/jintu/）读取 + 适配工具。
## 规范来源：handoff/art_wp9a_vertical_slice_map_20261222.md §3（尺度 / 帧格 / 锚点 / FEET_OFF）。
## 只读白名单文件；旧暖黄/瘦高方向目录不进任何路径（扫描断言见 tests/wp9a_art_test.gd）。

const BASE := "res://assets/jintu/"
const TERRAIN_CAMP := BASE + "terrain/ground_camp_trampled_512.png"            # 占位：可平铺 512（config 回退用）
const TERRAIN_CAMP_BAKED := BASE + "terrain/wp9a_camp_baked_1216x520.png"      # 烘焙总图 1×（=PLAY_RECT 1216×520；config mode=single）
const PROP_TREE: Array = [
	BASE + "props/tree_a_tall_96x144.png",
	BASE + "props/tree_b_wide_96x144.png",
	BASE + "props/tree_c_cluster_96x144.png",
]
const PROP_ROCK := BASE + "props/rock.png"
const PROP_GRASS := BASE + "props/grass.png"
const ICONS := {
	"wood": BASE + "icons/wood.png",
	"stone": BASE + "icons/stone.png",
	"grass": BASE + "icons/grass.png",
	"berry": BASE + "icons/berry.png",
	"flint": BASE + "icons/flint.png",
}
const SHADOW_SOFT := BASE + "fx/shadow_soft.png"
const SHADOW_TREE := BASE + "fx/shadow_tree.png"
const SHADOW_ROCK := BASE + "fx/shadow_rock.png"
const SHADOW_BUILDING := BASE + "fx/shadow_building.png"

## 角色 sheet：cell / 锚点 / 行序 与 character_pack 的 *_jobs.json 一致
const SHEET_PLAYER := {
	"tex": BASE + "sheets/player_sheet.png",
	"cell": Vector2(72, 88),
	"anchor": Vector2(36, 84),
	"rows": {"idle": [0, 4], "walk": [1, 6], "run": [2, 6], "gather": [3, 5], "attack": [4, 5]},
}
const SHEET_COMPANION := {
	"tex": BASE + "sheets/companion_sheet.png",
	"cell": Vector2(72, 88),
	"anchor": Vector2(36, 84),
	"rows": {"idle": [0, 4], "walk": [1, 6], "run": [2, 6], "gather": [3, 5], "attack": [4, 5]},
}
const SHEET_HOUND := {
	"tex": BASE + "sheets/monster_wasteland_dog_sheet.png",
	"cell": Vector2(64, 48),
	"anchor": Vector2(32, 42),
	"rows": {"idle": [0, 4], "move": [1, 6], "attack": [2, 6], "hit": [3, 2], "death": [4, 6]},
}

## 显示目标（像素；1280×720，1m=32px；art map §3）
const TARGET_H := {"tree": 104.0, "rock": 28.0, "grass": 20.0, "item": 15.0}
const TARGET_ACTOR_H := 48.0   # 玩家 / 搭子可见高
const TARGET_HOUND_W := 46.0   # 腐犬可见体长
## 脚底相对逻辑 pos 的 y 偏移（art map §3 FEET_OFF；只动渲染，不动 pos / hit_radius / LAYOUT）
const FEET_OFF := {"tree": 18.0, "rock": 15.0, "grass": 11.0, "item": 10.0, "threat": 15.0, "player": 15.0, "partner": 15.0}

static var _tex_cache: Dictionary = {}

static func tex(path: String) -> Texture2D:
	if path == "":
		return null
	if _tex_cache.has(path):
		return _tex_cache[path]
	var t: Texture2D = null
	if ResourceLoader.exists(path):
		t = load(path) as Texture2D
	_tex_cache[path] = t
	return t

## alpha 非透明 bbox（截内边距后可见区）；region 非空时只量该子区
static func used_rect(t: Texture2D, region: Rect2i = Rect2i()) -> Rect2i:
	if t == null:
		return Rect2i()
	var img: Image = t.get_image()
	if img == null:
		return Rect2i(Vector2i.ZERO, Vector2i(t.get_size()))
	if region.size.x > 0 and region.size.y > 0:
		img = img.get_region(region)
	return img.get_used_rect()

static func prop_path(subkind: String, variant: int = 0) -> String:
	match subkind:
		"tree":
			return String(PROP_TREE[posmod(variant, PROP_TREE.size())])
		"rock":
			return PROP_ROCK
		"grass":
			return PROP_GRASS
		_:
			return String(ICONS.get(subkind, ""))

static func shadow_path_for(kind: String) -> String:
	match kind:
		"tree":
			return SHADOW_TREE
		"rock":
			return SHADOW_ROCK
		_:
			return SHADOW_SOFT

## 单图道具：按 alpha bbox 的可见高定统一缩放；bbox 底边中（或 center_x）落在 (cx, feet_y)。返回缩放 s。
static func fit_prop(sprite: Sprite2D, t: Texture2D, target_h: float, feet_y: float, center_x: float = 0.0) -> float:
	if t == null:
		return 1.0
	sprite.texture = t
	sprite.centered = false
	var ur := used_rect(t)
	var s := target_h / maxf(1.0, float(ur.size.y))
	sprite.scale = Vector2(s, s)
	var cx := float(ur.position.x) + float(ur.size.x) * 0.5
	sprite.position = Vector2(center_x - cx * s, feet_y - float(ur.end.y) * s)
	return s

## 接地 AO：shadow_* 的 alpha bbox 宽缩到 target_w，bbox 中心压在 foot 上（y 下移 1px 贴地）
static func fit_shadow(sprite: Sprite2D, path: String, target_w: float, foot: Vector2) -> void:
	var t := tex(path)
	sprite.texture = t
	sprite.centered = false
	if t == null:
		return
	var ur := used_rect(t)
	if ur.size.x <= 0 or ur.size.y <= 0:
		return
	var s := target_w / float(ur.size.x)
	sprite.scale = Vector2(s, s)
	var cx := float(ur.position.x) + float(ur.size.x) * 0.5
	var cy := float(ur.position.y) + float(ur.size.y) * 0.5
	sprite.position = Vector2(foot.x - cx * s, foot.y + 1.0 - cy * s)